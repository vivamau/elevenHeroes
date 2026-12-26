import Foundation

/// The blocking work of a cold launch, kept free of store state so it can run
/// off the main actor while the window is already on screen (see `GameStore.bootstrap()`).
enum Startup {
    /// Everything a launch needs: the saved career (if any), the database clubs,
    /// and the first error encountered — matching the legacy synchronous init,
    /// where a database failure overwrites a save-read failure.
    struct Result: Sendable {
        var season: Season?
        var databaseClubs: [Club]
        var error: String?
    }

    /// Reads the saved career, installs or verifies the database, and backfills
    /// stadium data into a database-backed career. Pure value work — safe anywhere.
    nonisolated static func load(saveURL: URL) -> Result {
        var result = Result(season: nil, databaseClubs: [], error: nil)
        if FileManager.default.fileExists(atPath: saveURL.path) {
            do {
                var loaded = try JSONDecoder().decode(Season.self, from: Data(contentsOf: saveURL))
                loaded.prepareCalendar()
                loaded.migrateSchema()
                let neededGoalkeepers = loaded.clubs.contains { $0.players.filter { $0.role == "GK" }.count < 2 }
                let previousRetirements = loaded.retiredPlayers?.count ?? 0
                loaded.retireIneligiblePlayers()
                if (loaded.retiredPlayers?.count ?? 0) != previousRetirements || neededGoalkeepers {
                    try JSONEncoder().encode(loaded).write(to: saveURL, options: .atomic)
                }
                result.season = loaded
            } catch {
                result.error = "Your saved season could not be read. \(error.localizedDescription)"
            }
        }
        do {
            result.databaseClubs = try prepareDatabase(at: saveURL.deletingLastPathComponent().appending(path: "db.sqlite"))
        } catch {
            result.error = "Database setup failed. \(error.localizedDescription)"
        }
        // Backfill stadium data from the database into a database-backed career.
        if var season = result.season, season.demo == false {
            for index in season.clubs.indices where season.clubs[index].stadiumCapacity == nil {
                if let club = result.databaseClubs.first(where: { $0.id == season.clubs[index].id }) {
                    season.clubs[index].stadiumName = club.stadiumName
                    season.clubs[index].stadiumCapacity = club.stadiumCapacity
                }
            }
            result.season = season
        }
        return result
    }

    /// Installs the working database when missing (migrating a legacy copy if
    /// present), verifies read/write access, and loads every club.
    nonisolated static func prepareDatabase(at url: URL) throws -> [Club] {
        if !FileManager.default.fileExists(atPath: url.path) {
            let legacy = url.deletingLastPathComponent().appending(path: "football.sqlite")
            let source = FileManager.default.fileExists(atPath: legacy.path) ? legacy : try Database.seedURL()
            try FootballDatabase.install(from: source, to: url)
        }
        // Verify read/write access before allowing the editor to open.
        try FootballDatabase(url: url, writable: true).synchronizeCountries()
        return try Database.load(url)
    }
}