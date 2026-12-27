import Foundation
import Testing
@testable import ElevenHeroes

struct PlayerDevelopmentTests {
    struct Seeded: RandomNumberGenerator {
        var state: UInt64 = 42
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
    }

    private func makeSeason() -> Season {
        let clubs = Array(Database.demo.prefix(2))
        var s = Season(clubs: clubs, fixtures: Season.schedule(clubs), selectedClub: clubs[0].id, demo: true)
        s.seasonYear = 2026
        s.lineup = Array(clubs[0].players.prefix(11).map(\.id))
        s.prepareCalendar()
        return s
    }

    private func finish(_ s: inout Season, rng: inout Seeded) {
        while !s.finished { s.simulate(using: &rng) }
    }

    @Test func youngPlayersGrowTowardPotentialWithoutExceedingIt() throws {
        var s = makeSeason()
        let id = s.clubs[0].players[0].id
        s.clubs[0].players[0].careerAge = 18
        s.clubs[0].players[0].rating = 60
        s.clubs[0].players[0].potential = 72
        // Keep the prospect out of the XI so only the age curve applies.
        s.lineup = Array(s.clubs[0].players.dropFirst().prefix(11).map(\.id))
        var rng = Seeded()
        var ratings: [Int] = []
        for _ in 0..<6 {
            finish(&s, rng: &rng)
            try s.startNextSeason()
            let player = try #require(s.clubs[0].players.first { $0.id == id })
            ratings.append(player.rating)
            #expect(player.rating <= 72)
            #expect(player.potential == 72)
        }
        #expect(ratings == [66, 68, 70, 71, 72, 72])
        #expect(s.clubs[0].players.first { $0.id == id }?.careerAge == 24)
    }

    @Test func regularStartersDevelopFasterThanUnusedYoungsters() throws {
        var s = makeSeason()
        let starterID = s.clubs[0].players[0].id
        let benchID = s.clubs[0].players[1].id
        for id in [starterID, benchID] {
            let index = try #require(s.clubs[0].players.firstIndex { $0.id == id })
            s.clubs[0].players[index].careerAge = 18
            s.clubs[0].players[index].rating = 60
            s.clubs[0].players[index].potential = 76
        }
        s.lineup = [starterID] + s.clubs[0].players.dropFirst(2).prefix(10).map(\.id)
        var rng = Seeded()
        finish(&s, rng: &rng)
        try s.startNextSeason()
        let starter = try #require(s.clubs[0].players.first { $0.id == starterID })
        let bench = try #require(s.clubs[0].players.first { $0.id == benchID })
        #expect(starter.rating == 67)
        #expect(bench.rating == 66)
        #expect(starter.developmentDelta == 7)
        #expect(bench.developmentDelta == 6)
    }

    @Test func primePlayersHoldAndVeteransDeclineBeforeRetirement() throws {
        var s = makeSeason()
        let primeID = s.clubs[0].players[0].id
        let veteranID = s.clubs[0].players[1].id
        let olderVeteranID = s.clubs[0].players[2].id
        let retiringID = s.clubs[0].players[3].id
        s.clubs[0].players[0].careerAge = 28
        s.clubs[0].players[0].rating = 80
        s.clubs[0].players[0].potential = 90
        s.clubs[0].players[1].careerAge = 31
        s.clubs[0].players[1].rating = 80
        s.clubs[0].players[1].potential = 80
        s.clubs[0].players[2].careerAge = 33
        s.clubs[0].players[2].rating = 80
        s.clubs[0].players[2].potential = 80
        s.clubs[0].players[3].careerAge = 40
        s.clubs[0].players[3].rating = 70
        s.clubs[0].players[3].potential = 70
        var rng = Seeded()
        finish(&s, rng: &rng)
        try s.startNextSeason()
        #expect(s.clubs[0].players.first { $0.id == primeID }?.rating == 80)
        #expect(s.clubs[0].players.first { $0.id == primeID }?.developmentDelta == 0)
        #expect(s.clubs[0].players.first { $0.id == veteranID }?.rating == 79)
        #expect(s.clubs[0].players.first { $0.id == olderVeteranID }?.rating == 78)
        #expect(s.clubs[0].players.contains { $0.id == retiringID } == false)
        let retired = try #require(s.retiredPlayers?.first { $0.id == retiringID })
        #expect(retired.player.rating == 70)
        #expect(s.replacementsNeeded == 1)
        let report = try #require(s.developmentReport)
        #expect(report.changes.contains { $0.playerID == primeID } == false)
        #expect(report.changes.contains { $0.playerID == retiringID } == false)
        #expect(report.changes.first { $0.playerID == veteranID }?.change == -1)
        #expect(report.changes.first { $0.playerID == olderVeteranID }?.change == -2)
    }

    @Test func developmentCurveCoversYouthPeakDeclineAndCaps() {
        #expect(Footballer.developmentDelta(rating: 60, potential: 72, age: 18, regularStarter: false) == 6)
        #expect(Footballer.developmentDelta(rating: 60, potential: 72, age: 18, regularStarter: true) == 7)
        #expect(Footballer.developmentDelta(rating: 71, potential: 72, age: 22, regularStarter: false) == 1)
        #expect(Footballer.developmentDelta(rating: 60, potential: 60, age: 18, regularStarter: true) == 0)
        #expect(Footballer.developmentDelta(rating: 80, potential: 90, age: 28, regularStarter: true) == 0)
        #expect(Footballer.developmentDelta(rating: 80, potential: 80, age: 31, regularStarter: true) == -1)
        #expect(Footballer.developmentDelta(rating: 80, potential: 80, age: 33, regularStarter: true) == -2)
        #expect(Footballer.developmentDelta(rating: 80, potential: 80, age: 35, regularStarter: true) == -3)
        #expect(Footballer.developmentDelta(rating: 2, potential: 2, age: 38, regularStarter: false) == -1)
        for id in -5...50 {
            let potential = Footballer.derivedPotential(rating: 70, age: 18, id: id)
            #expect((70...99).contains(potential))
            #expect(Footballer.derivedPotential(rating: 70, age: 18, id: id) == potential)
            #expect(Footballer.derivedPotential(rating: 99, age: 18, id: id) == 99)
        }
    }

    @Test func developmentRevaluesPlayersAndLogsHistoryEvents() throws {
        let clubs = Array(Database.demo.prefix(2))
        var s = Season(clubs: clubs, fixtures: Season.schedule(clubs), selectedClub: clubs[0].id, demo: true)
        s.seasonYear = 2026
        s.lineup = Array(clubs[0].players.prefix(11).map(\.id))
        s.ticketPrice = 10
        s.prepareCalendar()
        var rng = Seeded()
        s.initializeEconomy(using: &rng)
        let id = s.clubs[0].players[0].id
        let index = try #require(s.clubs[0].players.firstIndex { $0.id == id })
        s.clubs[0].players[index].careerAge = 18
        s.clubs[0].players[index].rating = 60
        s.clubs[0].players[index].potential = 72
        s.clubs[0].players[index].marketValue = Footballer.marketValue(for: 60, stadiumIncome: s.economyStadiumIncome ?? 0)
        let salaryBefore = s.clubs[0].players[index].currentSalary
        let historyBefore = s.clubs[0].players[index].valueHistory?.count ?? 0
        finish(&s, rng: &rng)
        try s.startNextSeason()
        let developed = try #require(s.clubs[0].players.first { $0.id == id })
        let income = try #require(s.economyStadiumIncome)
        #expect(income == 200_000)
        #expect(developed.rating == 67)
        #expect(developed.marketValue == Footballer.marketValue(for: 67, stadiumIncome: income))
        #expect(developed.marketValue != Footballer.marketValue(for: 60, stadiumIncome: income))
        #expect(developed.valueHistory?.count == historyBefore + 1)
        #expect(developed.valueHistory?.last?.credits == developed.marketValue)
        #expect(developed.valueHistory?.last?.event?.contains("overall") == true)
        #expect(developed.valueHistory?.last?.event?.contains("→") == true)
        #expect(developed.valueHistory?.last?.seasonYear == 2027)
        #expect(developed.currentSalary == salaryBefore)
    }

    @Test func developmentReportTracksClubsAndOutsideMarketPlayers() throws {
        var s = makeSeason()
        let ownID = s.clubs[0].players[0].id
        s.clubs[0].players[0].careerAge = 18
        s.clubs[0].players[0].rating = 60
        s.clubs[0].players[0].potential = 72
        let academy = Footballer(id: 9999, name: "Academy Kid", role: "MID", rating: 50, careerAge: 18, potential: 70)
        s.marketPlayers = [MarketPlayer(player: s.clubs[0].players[0], clubID: s.selectedClub, clubName: s.clubs[0].name),
                           MarketPlayer(player: academy, clubID: -50, clubName: "Development FC")]
        var rng = Seeded()
        finish(&s, rng: &rng)
        try s.startNextSeason()
        let report = try #require(s.developmentReport)
        #expect(report.year == 2027)
        let ownChange = try #require(report.changes.first { $0.playerID == ownID })
        #expect(ownChange.change == 7)
        #expect(report.changes.filter { $0.playerID == ownID }.count == 1)
        #expect(report.changes(forClub: s.selectedClub).contains { $0.playerID == ownID })
        let academyChange = try #require(report.changes.first { $0.playerID == 9999 })
        #expect(academyChange.clubName == "Development FC")
        #expect(academyChange.change > 0)
        let marketCopy = try #require(s.marketPlayers?.first { $0.id == 9999 }?.player)
        #expect(marketCopy.rating == academyChange.newRating)
        #expect(marketCopy.developmentDelta == academyChange.change)
        let syncedCopy = try #require(s.marketPlayers?.first { $0.id == ownID }?.player)
        #expect(syncedCopy.rating == ownChange.newRating)
        let restored = try JSONDecoder().decode(Season.self, from: JSONEncoder().encode(s))
        #expect(restored.developmentReport == report)
        #expect(restored.clubs[0].players.first { $0.id == ownID }?.potential == 72)
        #expect(restored.clubs[0].players.first { $0.id == ownID }?.developmentDelta == ownChange.change)
    }

    @Test func potentialIsAssignedDeterministicallyToLegacyPlayers() throws {
        let json = #"{"id":7,"name":"Legacy","role":"MID","rating":60,"careerAge":20}"#
        var player = try JSONDecoder().decode(Footballer.self, from: Data(json.utf8))
        #expect(player.potential == nil)
        let expected = Footballer.derivedPotential(rating: 60, age: 20, id: 7)
        #expect(expected >= 60 && expected <= 99)
        #expect(Footballer.derivedPotential(rating: 60, age: 20, id: 7) == expected)
        var s = makeSeason()
        s.clubs[0].players[0] = player
        s.prepareCalendar()
        player = try #require(s.clubs[0].players.first { $0.id == 7 })
        #expect(player.potential == expected)
        let restored = try JSONDecoder().decode(Season.self, from: JSONEncoder().encode(s))
        #expect(restored.clubs[0].players.first { $0.id == 7 }?.potential == player.potential)
    }

    @Test @MainActor func legacyCareerWithoutPotentialGainsItOnLoad() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let s = makeSeason()
        // Strip the new fields to mimic a career saved before development existed.
        let encoded = try JSONEncoder().encode(s)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "developmentReport")
        var clubArray = try #require(object["clubs"] as? [[String: Any]])
        for clubIndex in clubArray.indices {
            var players = try #require(clubArray[clubIndex]["players"] as? [[String: Any]])
            for playerIndex in players.indices {
                players[playerIndex].removeValue(forKey: "potential")
                players[playerIndex].removeValue(forKey: "developmentDelta")
            }
            clubArray[clubIndex]["players"] = players
        }
        object["clubs"] = clubArray
        let legacyURL = folder.appending(path: "legacy.json")
        try JSONSerialization.data(withJSONObject: object).write(to: legacyURL)
        let store = GameStore(saveURL: folder.appending(path: "season.json"))
        #expect(store.loadCareer(legacyURL))
        let loaded = try #require(store.season)
        #expect(loaded.schemaVersion == Season.currentSchemaVersion)
        #expect(loaded.developmentReport == nil)
        let first = try #require(loaded.clubs[0].players.first)
        #expect(first.potential == Footballer.derivedPotential(rating: first.rating, age: 24, id: first.id))
    }
}
