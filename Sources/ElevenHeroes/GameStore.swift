import SwiftUI
import UniformTypeIdentifiers
import Foundation

/// The main screens of the game, in sidebar order.
enum Screen: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case squad = "Squad"
    case market = "Market"
    case matchCentre = "Match Centre"
    case leagueTable = "League Table"
    case stadium = "Stadium"
    case training = "Training"

    var id: String { rawValue }
    var title: String { rawValue }
    var icon: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .squad: "person.3"
        case .market: "arrow.left.arrow.right"
        case .matchCentre: "sportscourt"
        case .leagueTable: "list.number"
        case .stadium: "building.2"
        case .training: "figure.run"
        }
    }
}

@MainActor @Observable final class GameStore {
    var season: Season?
    var liveMatch: MatchPlayback?
    var error: String?
    var screen = Screen.overview
    var available: [Club] = []
    var databaseClubs: [Club] = []
    var isDemo = false
    var importing = false
    var loadingCareer = false
    var managingDatabase = false
    var databaseURL: URL { saveURL.deletingLastPathComponent().appending(path: "db.sqlite") }
    let saveURL: URL
    /// Designated initializer: takes startup results that may already have been
    /// computed off the main actor (see `bootstrap()`), so the window can appear
    /// immediately while the heavy work runs in the background.
    init(saveURL: URL, startup: Startup.Result) {
        self.saveURL = saveURL
        season = startup.season
        databaseClubs = startup.databaseClubs
        error = startup.error
    }
    /// Synchronous convenience initializer: performs all launch work right away
    /// on the calling thread. Used by tests and anything that needs a ready
    /// store without awaiting; the app uses `bootstrap()` instead.
    convenience init(saveURL: URL = URL.applicationSupportDirectory.appending(path: "ElevenHeroes/season.json")) {
        self.init(saveURL: saveURL, startup: Startup.load(saveURL: saveURL))
    }
    /// Cold-launch entry point for the app: runs the blocking startup work
    /// (save decode, database install and load) on a background thread, then
    /// hands the finished store to the main actor.
    @MainActor static func bootstrap(saveURL: URL = URL.applicationSupportDirectory.appending(path: "ElevenHeroes/season.json")) async -> GameStore {
        let result = await Task.detached(priority: .userInitiated) {
            Startup.load(saveURL: saveURL)
        }.value
        return GameStore(saveURL: saveURL, startup: result)
    }
    @discardableResult
    func prepareDatabase() -> Bool {
        do {
            databaseClubs = try Startup.prepareDatabase(at: databaseURL)
            return true
        } catch {
            self.error = "Database setup failed. \(error.localizedDescription)"
            return false
        }
    }
    func openDatabaseManager() {
        if prepareDatabase() { managingDatabase = true }
    }
    func returnToMainPage() {
        refreshDatabase()
        screen = .overview
        managingDatabase = false
        if !isDemo { available = [] }
    }
    @discardableResult
    func loadDatabase(_ url: URL) -> Bool {
        do {
            // Keep the previous working database recoverable after an import.
            if FileManager.default.fileExists(atPath: databaseURL.path), url.standardizedFileURL != databaseURL.standardizedFileURL {
                let backup = databaseURL.deletingLastPathComponent().appending(path: "football-backup-\(UUID().uuidString).sqlite")
                try FootballDatabase.copy(from: databaseURL, to: backup)
            }
            try FootballDatabase.install(from: url, to: databaseURL)
            try FootballDatabase(url: databaseURL, writable: true).synchronizeCountries()
            databaseClubs = try Database.load(databaseURL)
            prepareCareer()
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
    func refreshDatabase() {
        do { databaseClubs = try Database.load(databaseURL) }
        catch { self.error = error.localizedDescription }
    }
    var careerReadyClubs: [Club] { databaseClubs.filter { $0.players.count >= 11 } }
    var incompleteClubs: [Club] { databaseClubs.filter { $0.players.count < 11 } }
    func prepareCareer() {
        refreshDatabase()
        available = []
        isDemo = false
    }
    func generateCareerData() {
        var rng = SystemRandomNumberGenerator()
        do {
            available = try Database.generateFictionalLeague(using: &rng)
            isDemo = true
        } catch {
            self.error = error.localizedDescription
        }
    }
    func useDatabase() {
        available = []
        do { databaseClubs = try Database.load(databaseURL) }
        catch { self.error = error.localizedDescription; return }
        guard careerReadyClubs.count >= 2 else {
            error = "A career needs at least two teams with 11 assigned players each. Only \(careerReadyClubs.count) teams are ready. Add or assign players in Manage database before starting."
            return
        }
        error = nil
        available = careerReadyClubs
        isDemo = false
    }
    @discardableResult
    func start(_ id: Int, ticketPrice: Int = 10, matchParameters: MatchSimulationParameters? = nil) -> Bool {
        guard (1...100).contains(ticketPrice) else { error = "Ticket price must be between 1 and 100 credits."; return false }
        guard available.contains(where: { $0.id == id }) else { return false }
        var next = Season(clubs: available, fixtures: Season.schedule(available), selectedClub: id, demo: isDemo)
        if !isDemo {
            do { next.marketPlayers = try FootballDatabase(url: databaseURL).marketSnapshot() }
            catch { self.error = "Could not prepare the transfer market: \(error.localizedDescription)"; return false }
        }
        next.seasonYear = Calendar.current.component(.year, from: Date())
        next.prepareCalendar()
        next.ticketPrice = ticketPrice
        next.matchParameters = matchParameters
        // Give every player a contract end date when one is not already recorded.
        let currentYear = next.year
        for clubIndex in next.clubs.indices {
            for playerIndex in next.clubs[clubIndex].players.indices where next.clubs[clubIndex].players[playerIndex].contractEndDate == nil {
                next.clubs[clubIndex].players[playerIndex].contractEndDate = currentYear + (Bool.random() ? 2 : 3)
            }
        }
        var economyRNG = SystemRandomNumberGenerator()
        next.initializeEconomy(using: &economyRNG)
        next.retireIneligiblePlayers()
        next.creditBalance = 10_000
        for clubIndex in next.clubs.indices {
            let club = next.clubs[clubIndex]
            for playerIndex in club.players.indices where club.players[playerIndex].valueHistory?.isEmpty != false {
                next.clubs[clubIndex].players[playerIndex].recordValue(teamID: club.id, teamName: club.name, event: "Career started", matchweek: 1, seasonYear: next.year)
            }
        }
        season = next
        autoPick(); save(); screen = .overview
        return true
    }
    func autoPick() {
        guard let s = season, let club = s.clubs.first(where: { $0.id == s.selectedClub }) else { return }
        let picked = SquadSelection.starters(from: club)
        season?.lineup = picked
        season?.substitutes = SquadSelection.substitutes(from: club.players, excluding: picked)
        save()
    }
    func toggle(_ id: Int) {
        guard let s = season else { return }
        if s.lineup.contains(id) { season?.lineup.removeAll { $0 == id } }
        else if s.lineup.count < 11 {
            season?.lineup.append(id)
            season?.substitutes.removeAll { $0 == id } // A starter is never also a substitute.
        }
        save()
    }
    func startNextSeason(ticketPrice: Int? = nil, matchParameters: MatchSimulationParameters? = nil) {
        guard var updated = season else { return }
        do {
            try updated.startNextSeason(ticketPrice: ticketPrice, matchParameters: matchParameters)
        } catch {
            self.error = "Could not start next season: \(error.localizedDescription)"
            return
        }
        guard persist(updated, to: saveURL) else { return }
        season = updated
        screen = .overview
    }
    func play() {
        guard liveMatch == nil else { return }
        guard season?.lineup.count == 11 else { error = "Select exactly 11 players before playing."; return }
        if let clubs = season?.clubs {
            for index in clubs.indices {
                let colors = databaseClubs.first { $0.id == clubs[index].id }?.kitColors ?? clubs[index].kitColors
                if season?.clubs[index].teamColorPrimary == nil { season?.clubs[index].teamColorPrimary = colors.0 }
                if season?.clubs[index].teamColorSecondary == nil { season?.clubs[index].teamColorSecondary = colors.1 }
            }
        }
        let previousRound = season?.round
        var rng = SystemRandomNumberGenerator()
        let outcome = season?.simulate(using: &rng) ?? .blocked("There is no active season.")
        if case let .blocked(reason) = outcome { error = reason; return }
        if season?.round != previousRound { season?.generateIncomingOffers(using: &rng) }
        save(); screen = .matchCentre
        if let season, season.round != previousRound,
           let fixture = season.fixtures.first(where: {
               $0.round == previousRound && ($0.home == season.selectedClub || $0.away == season.selectedClub)
           }),
           let homeClub = season.clubs.first(where: { $0.id == fixture.home }),
           let awayClub = season.clubs.first(where: { $0.id == fixture.away }) {
            let kits = TeamKits.select(home: homeClub, away: awayClub)
            liveMatch = MatchPlayback(fixture: fixture, home: name(fixture.home), away: name(fixture.away),
                                      parameters: season.matchParameters ?? .default, tactic: season.tactic, homeKit: kits.0, awayKit: kits.1, managedClubID: season.selectedClub,
                                      squad: season.clubs.first { $0.id == season.selectedClub }?.players ?? [])
        }
    }
    @discardableResult
    func listPlayerForTransfer(_ id: Int) -> Bool { completeTransfer { try $0.listPlayerForTransfer(id) } }
    @discardableResult
    func acceptOffer(_ id: UUID) -> Bool { completeTransfer { try $0.acceptOffer(id) } }
    @discardableResult
    func rejectOffer(_ id: UUID) -> Bool { completeTransfer { try $0.rejectOffer(id) } }
    @discardableResult
    func buyPlayer(_ id: Int, offer: Int, salary: Int? = nil) -> Bool {
        completeTransfer { try $0.buyPlayer(id, offer: offer, salary: salary) }
    }
    @discardableResult
    func sellPlayer(_ id: Int) -> Bool {
        completeTransfer { try $0.sellPlayer(id) }
    }
    @discardableResult
    func renewContract(playerID: Int, wage: Int, years: Int) -> Bool {
        completeTransfer("Contract renewal") { season in
            guard let clubIndex = season.clubs.firstIndex(where: { $0.id == season.selectedClub }),
                  let playerIndex = season.clubs[clubIndex].players.firstIndex(where: { $0.id == playerID }) else {
                throw DatabaseIssue(message: "This player is no longer in your team.")
            }
            let player = season.clubs[clubIndex].players[playerIndex]
            season.clubs[clubIndex].players[playerIndex].contractEndDate = (player.contractEndDate ?? season.year) + years
            season.clubs[clubIndex].players[playerIndex].salary = wage
        }
    }
    @discardableResult
    private func completeTransfer(_ action: String = "Transfer", _ transfer: (inout Season) throws -> Void) -> Bool {
        guard var updated = season else { return false }
        do {
            try transfer(&updated)
        } catch {
            self.error = "\(action) failed: \(error.localizedDescription)"
            return false
        }
        guard persist(updated, to: saveURL) else { return false }
        season = updated
        error = nil
        return true
    }
    /// The single owner of save-path concerns: create the folder, encode, and
    /// write atomically. Every mutation path funnels through here.
    @discardableResult
    private func persist(_ seasonToSave: Season, to url: URL) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(seasonToSave).write(to: url, options: .atomic)
            return true
        } catch {
            self.error = "Could not save your season: \(error.localizedDescription)"
            return false
        }
    }
    func save() {
        save(to: saveURL)
    }
    @discardableResult
    func save(to url: URL) -> Bool {
        guard let season else { return false }
        return persist(season, to: url)
    }
    @discardableResult
    func loadCareer(_ url: URL) -> Bool {
        do {
            var loaded = try JSONDecoder().decode(Season.self, from: Data(contentsOf: url))
            loaded.prepareCalendar()
                loaded.migrateSchema()
            let clubIDs = Set(loaded.clubs.map(\.id))
            guard clubIDs.count == loaded.clubs.count,
                  let club = loaded.clubs.first(where: { $0.id == loaded.selectedClub }),
                  loaded.round > 0,
                  Set(loaded.lineup).count == loaded.lineup.count,
                  loaded.lineup.count <= 11,
                  loaded.lineup.allSatisfy({ id in club.players.contains { $0.id == id } }),
                  Set(loaded.fixtures.map(\.id)).count == loaded.fixtures.count,
                  loaded.fixtures.allSatisfy({ clubIDs.contains($0.home) && clubIDs.contains($0.away) && $0.home != $0.away }) else {
                throw DatabaseIssue(message: "This file contains invalid career data.")
            }
            loaded.retireIneligiblePlayers()
            // Preserve the current career before replacing its autosave.
            if season != nil {
                let backup = saveURL.deletingLastPathComponent()
                    .appending(path: "Careers/Career-\(UUID().uuidString).json")
                guard save(to: backup) else { return false }
            }
            guard persist(loaded, to: saveURL) else { return false }
            season = loaded
            available = []
            isDemo = loaded.demo
            screen = .overview
            managingDatabase = false
            error = nil
            return true
        } catch {
            self.error = "Could not load your career: \(error.localizedDescription)"
            return false
        }
    }
    func name(_ id: Int) -> String { season?.clubs.first { $0.id == id }?.name ?? "Unknown club" }
}
