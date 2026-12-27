import Foundation

struct Footballer: Identifiable, Codable, Hashable {
    let id: Int
    let name: String
    let role: String
    var rating: Int
    var careerAge: Int? = nil
    var profile: PlayerProfile? = nil
    var marketValue: Int? = nil
    var valueHistory: [PlayerValueRecord]? = nil
    var contractEndDate: Int? = nil
    var salary: Int? = nil
    /// Highest overall this player can grow toward; assigned once per career.
    var potential: Int? = nil
    /// Overall change applied at the most recent season rollover.
    var developmentDelta: Int? = nil
    static let minimumSalary = 10
    var currentSalary: Int { max(Self.minimumSalary, salary ?? valueHistory?.last?.salary ?? Self.minimumSalary) }
    var creditsValue: Int { max(1, marketValue ?? rating) }
}
struct Club: Identifiable, Codable, Hashable {
    let id: Int
    let name: String
    let city: String
    var players: [Footballer]
    var teamColorPrimary: String? = nil
    var teamColorSecondary: String? = nil
    var stadiumName: String? = nil
    var stadiumCapacity: Int? = nil
    var weeklyWages: Int { players.reduce(0) { $0 + max(0, $1.currentSalary) } }
    var strength: Double { Double(players.sorted { $0.rating > $1.rating }.prefix(11).map(\.rating).reduce(0,+)) / Double(max(1, min(11, players.count))) }
}
struct Fixture: Identifiable, Codable {
    var id: Int
    var round: Int
    var home: Int
    var away: Int
    var homeGoals: Int?
    var awayGoals: Int?
    var attendance: Int? = nil
    var ticketRevenue: Int? = nil
    var homeWages: Int? = nil
    var awayWages: Int? = nil
    var stadiumName: String? = nil
    var stadiumCapacity: Int? = nil
    var goalEvents: [GoalEvent]? = nil
    var kickoffEstimate: MatchEstimate? = nil
    var scoreCalculations: [ScoreCalculation]? = nil
    var substitutions: [MatchSubstitution]? = nil
    var homeLineup: [Int]? = nil
    var awayLineup: [Int]? = nil
    var homeSubstitutes: [Int]? = nil
    var awaySubstitutes: [Int]? = nil
    var homePasses: [Int: Int]? = nil
    var awayPasses: [Int: Int]? = nil
}
struct Standing: Identifiable {
    let club: Club
    var id: Int { club.id }
    var played = 0, won = 0, drawn = 0, lost = 0, scored = 0, conceded = 0
    var points: Int { won * 3 + drawn }
    var difference: Int { scored - conceded }
    var homePlayed = 0, homeWon = 0, homeDrawn = 0, homeLost = 0, homeScored = 0, homeConceded = 0
    var homePoints: Int { homeWon * 3 + homeDrawn }
    var homeDifference: Int { homeScored - homeConceded }
    var awayPlayed = 0, awayWon = 0, awayDrawn = 0, awayLost = 0, awayScored = 0, awayConceded = 0
    var awayPoints: Int { awayWon * 3 + awayDrawn }
    var awayDifference: Int { awayScored - awayConceded }
}
struct Season: Codable {
    /// Schema version for the serialized career. `nil` means a pre-versioning save.
    var schemaVersion: Int? = nil
    /// Optional override for match simulation parameters. `nil` uses defaults.
    var matchParameters: MatchSimulationParameters? = nil
    static let currentSchemaVersion = 2
    var clubs: [Club]
    var fixtures: [Fixture]
    var selectedClub: Int
    var round = 1
    var tactic = "Balanced"
    var lineup: [Int] = []
    var substitutes: [Int] = []
    var demo: Bool
    var commentary: [String] = []
    var creditBalance: Int? = nil
    var marketPlayers: [MarketPlayer]? = nil
    var incomingOffers: [TransferOffer]? = nil
    var offersGeneratedRound: Int? = nil
    var listedPlayerIDs: [Int]? = nil
    var retiredPlayers: [RetirementRecord]? = nil
    var retirementReplacementsNeeded: Int? = nil
    var replacementTransfers: [ReplacementTransfer]? = nil
    var youthMarketClubID: Int? = nil
    var economyStadiumIncome: Int? = nil
    var ticketPrice: Int? = nil
    var homeTicketPrice: Int { ticketPrice ?? 10 }
    var seasonYear: Int? = nil
    var completedSeasons: [CompletedSeason]? = nil
    var developmentReport: DevelopmentReport? = nil
    var credits: Int { creditBalance ?? 10_000 }
    var finished: Bool { fixtures.allSatisfy { $0.homeGoals != nil } }

    var standings: [Standing] {
        clubs.map { club in
            var row = Standing(club: club)
            for f in fixtures where f.homeGoals != nil && (f.home == club.id || f.away == club.id) {
                let isHome = f.home == club.id
                let own = isHome ? (f.homeGoals ?? 0) : (f.awayGoals ?? 0)
                let other = isHome ? (f.awayGoals ?? 0) : (f.homeGoals ?? 0)
                row.played += 1; row.scored += own; row.conceded += other
                if own > other { row.won += 1 } else if own == other { row.drawn += 1 } else { row.lost += 1 }
                if isHome {
                    row.homePlayed += 1; row.homeScored += own; row.homeConceded += other
                    if own > other { row.homeWon += 1 } else if own == other { row.homeDrawn += 1 } else { row.homeLost += 1 }
                } else {
                    row.awayPlayed += 1; row.awayScored += own; row.awayConceded += other
                    if own > other { row.awayWon += 1 } else if own == other { row.awayDrawn += 1 } else { row.awayLost += 1 }
                }
            }
            return row
        }.sorted { a,b in
            if a.points != b.points { return a.points > b.points }
            if a.difference != b.difference { return a.difference > b.difference }
            if a.scored != b.scored { return a.scored > b.scored }
            return a.club.name < b.club.name
        }
    }
    static func schedule(_ clubs: [Club]) -> [Fixture] {
        guard clubs.count > 1 else { return [] }
        var ids = clubs.map(\.id)
        if ids.count % 2 != 0 { ids.append(-1) }
        var first: [Fixture] = []
        for round in 1..<ids.count {
            for i in 0..<(ids.count / 2) {
                let a = ids[i], b = ids[ids.count - 1 - i]
                if a != -1 && b != -1 { first.append(Fixture(id: first.count, round: round, home: round % 2 == 0 ? b : a, away: round % 2 == 0 ? a : b)) }
            }
            ids.insert(ids.removeLast(), at: 1)
        }
        return first + first.enumerated().map { index, f in Fixture(id: first.count + index, round: f.round + ids.count - 1, home: f.away, away: f.home) }
    }
    /// Why a `simulate(using:)` call did not advance the season.
    enum SeasonSimulationOutcome: Equatable {
        /// Matches for the current round were simulated.
        case simulated
        /// Every fixture already has a result.
        case alreadyFinished
        /// A precondition blocks play; the message explains what the manager must do first.
        case blocked(String)
    }

    /// Simulates the fixtures for the current round. Preconditions that block play are
    /// reported through the result instead of silently doing nothing.
    @discardableResult
    mutating func simulate<R: RandomNumberGenerator>(using rng: inout R) -> SeasonSimulationOutcome {
        if finished { return .alreadyFinished }
        if goalkeepersNeeded > 0 { return .blocked("Buy enough goalkeepers to have at least two in your squad before playing.") }
        if replacementsNeeded > 0 { return .blocked("Buy replacements for your retired players in Market before playing.") }
        if clubs.flatMap(\.players).contains(where: { $0.age(in: year) >= 41 }) { return .blocked("This career contains players aged 41 or older. Start the next season to retire them.") }
        commentary = []
        for index in fixtures.indices where fixtures[index].round == round && fixtures[index].homeGoals == nil {
            let f = fixtures[index]
            guard let home = clubs.first(where: { $0.id == f.home }), let away = clubs.first(where: { $0.id == f.away }) else { continue }

            let context = MatchSimulationContext(home: home, away: away, selectedClub: selectedClub, lineup: lineup, tactic: tactic, round: round, fixtures: fixtures, year: year)
            let simulator = MatchSimulator(parameters: matchParameters ?? .default)
            let calculation = simulator.simulateRecorded(context: context, rng: &rng)
            fixtures[index].kickoffEstimate = simulator.kickoffEstimate(for: calculation, fixtureID: f.id, year: year)
            fixtures[index].scoreCalculations = [calculation]
            fixtures[index].homeGoals = calculation.homeGoals
            fixtures[index].awayGoals = calculation.awayGoals
            // Order matters for reproducibility: attendance, then goals, then lineups/passes.
            let revenue = recordAttendance(index: index, home: home, rng: &rng)
            let events = recordGoalEvents(index: index, home: home, away: away, homeGoals: calculation.homeGoals, awayGoals: calculation.awayGoals, simulator: simulator, rng: &rng)
            recordLineupsAndPasses(index: index, home: home, away: away, rng: &rng)
            fixtures[index].homeWages = home.weeklyWages
            fixtures[index].awayWages = away.weeklyWages
            if home.id == selectedClub || away.id == selectedClub {
                settleMatchEconomy(index: index, home: home, away: away, homeGoals: calculation.homeGoals, awayGoals: calculation.awayGoals, revenue: revenue, events: events)
            }
        }
        if commentary.isEmpty { commentary = ["Your club had a bye this round. The other fixtures have been played."] }
        round += 1
        return .simulated
    }

    /// Records the stadium, attendance and ticket revenue for one fixture,
    /// returning the revenue the economy step needs.
    private mutating func recordAttendance<R: RandomNumberGenerator>(index: Int, home: Club, rng: inout R) -> Int {
        let capacity = max(0, home.stadiumCapacity ?? 20_000)
        fixtures[index].stadiumCapacity = capacity
        fixtures[index].stadiumName = home.stadiumName ?? "\(home.name) Stadium"
        let attendance = Int((Double(capacity) * Double.random(in: 0.55...1.0, using: &rng)).rounded())
        fixtures[index].attendance = attendance
        let revenue = attendance * (home.id == selectedClub ? homeTicketPrice : 10)
        fixtures[index].ticketRevenue = revenue
        return revenue
    }

    /// Records who scored, when, and the commentary lines for one fixture.
    private mutating func recordGoalEvents<R: RandomNumberGenerator>(index: Int, home: Club, away: Club, homeGoals: Int, awayGoals: Int, simulator: MatchSimulator, rng: inout R) -> [(Int, String)] {
        var events: [(Int, String)] = []
        var recorded: [GoalEvent] = []
        for (club, count) in [(home, homeGoals), (away, awayGoals)] {
            let squad = club.id == selectedClub ? club.players.filter { lineup.contains($0.id) } : Array(club.players.sorted { $0.rating > $1.rating }.prefix(11))
            for _ in 0..<count {
                let minute = Int.random(in: 1...90, using: &rng)
                let scorer = simulator.scorer(from: squad, rng: &rng)
                let assistant = Bool.random(using: &rng) ? squad.filter { $0.id != scorer?.id }.randomElement(using: &rng) : nil
                let description = GoalCommentary.describe(scorer: scorer?.name ?? club.name,
                                                          assist: assistant?.name, variation: minute + recorded.count)
                recorded.append(GoalEvent(clubID: club.id, clubName: club.name, scorerID: scorer?.id, scorerName: scorer?.name,
                                          assistID: assistant?.id, assistName: assistant?.name, minute: minute, goalDescription: description))
                events.append((minute, "\(minute)′  GOAL · \(scorer?.name ?? club.name) — \(club.name)\n\(description)"))
                if let assistant { events.append((minute, "    assist · \(assistant.name)")) }
            }
        }
        fixtures[index].goalEvents = recorded
        return events
    }

    /// Records both lineups, benches and pass maps for one fixture.
    private mutating func recordLineupsAndPasses<R: RandomNumberGenerator>(index: Int, home: Club, away: Club, rng: inout R) {
        let homeStarters = home.id == selectedClub ? lineup : Array(home.players.sorted { $0.rating > $1.rating }.prefix(11).map(\.id))
        let awayStarters = away.id == selectedClub ? lineup : Array(away.players.sorted { $0.rating > $1.rating }.prefix(11).map(\.id))
        let homeSubs = home.id == selectedClub ? Array(substitutes.prefix(5)) : SquadSelection.substitutes(from: home.players, excluding: homeStarters)
        let awaySubs = away.id == selectedClub ? Array(substitutes.prefix(5)) : SquadSelection.substitutes(from: away.players, excluding: awayStarters)
        fixtures[index].homeLineup = homeStarters
        fixtures[index].awayLineup = awayStarters
        fixtures[index].homeSubstitutes = homeSubs
        fixtures[index].awaySubstitutes = awaySubs
        var homePassMap: [Int: Int] = [:]
        for id in homeStarters { homePassMap[id] = Int.random(in: 18...72, using: &rng) }
        for id in homeSubs { homePassMap[id] = Int.random(in: 0...14, using: &rng) }
        var awayPassMap: [Int: Int] = [:]
        for id in awayStarters { awayPassMap[id] = Int.random(in: 18...72, using: &rng) }
        for id in awaySubs { awayPassMap[id] = Int.random(in: 0...14, using: &rng) }
        fixtures[index].homePasses = homePassMap
        fixtures[index].awayPasses = awayPassMap
    }

    /// Settles credits and writes the match commentary for a fixture involving
    /// the user's club. Revenue and wages are known by the time this runs.
    private mutating func settleMatchEconomy(index: Int, home: Club, away: Club, homeGoals: Int, awayGoals: Int, revenue: Int, events: [(Int, String)]) {
        let wages = home.id == selectedClub ? home.weeklyWages : away.weeklyWages
        let income = home.id == selectedClub ? revenue : 0
        creditBalance = credits + income - wages
        commentary = ["Kick-off · \(home.name) v \(away.name)"] + events.sorted { $0.0 < $1.0 }.map(\.1) + ["Full time · \(home.name) \(homeGoals) – \(awayGoals) \(away.name)", "Weekly wages · \(wages.formatted()) credits paid for the full squad"]
    }
}

enum Database {
    static func seedURL() throws -> URL {
        #if SWIFT_PACKAGE
        let resource = Bundle.module.url(forResource: "db", withExtension: "sqlite")
        #else
        let resource = Bundle.main.url(forResource: "db", withExtension: "sqlite")
        #endif
        guard let resource else {
            throw DatabaseIssue(message: "The app is missing its bundled db.sqlite. Rebuild or reinstall the application, or use Import database to select db.sqlite.")
        }
        return resource
    }

    static func load(_ url: URL) throws -> [Club] {
        let db = try FootballDatabase(url: url)
        let profiles = try db.playerProfiles()
        let values = try db.playerValues()
        let histories = try db.playerValueHistories()
        let hasStadiumLinks = !(try db.rows("SELECT name FROM sqlite_master WHERE type='table' AND name='stadium_team'")).isEmpty
        let stadiumRows = hasStadiumLinks ? try db.rows("SELECT st.team_id,s.stadium_name,s.stadium_seats + COALESCE((SELECT SUM(si.stadium_impr_add_seats) FROM stadium_improvement si WHERE si.stadium_id=s.id),0) AS seats FROM stadium_team st JOIN stadium s ON s.id=st.stadium_id ORDER BY st.id") : []
        // The contract table only exists after the writable migration runs, so its absence is expected.
        let contractRows = try? db.rows("SELECT player_id, player_contract_end_date FROM player_contract")
        let contractEnds = Dictionary((contractRows ?? []).compactMap { row -> (Int, Int)? in
            guard let pid = Int(row["player_id"] ?? ""), let end = Int(row["player_contract_end_date"] ?? "") else { return nil }
            return (pid, end)
        }, uniquingKeysWith: { max($0, $1) })
        let teamColumns = try db.rows("PRAGMA table_info(team)").map { $0["name"] ?? "" }
        let primaryColumn = teamColumns.contains("team_color_primary") ? "t.team_color_primary" : "NULL"
        let secondaryColumn = teamColumns.contains("team_color_secondary") ? "t.team_color_secondary" : "NULL"
        let teams = try db.rows("SELECT t.id,t.team_name,COALESCE(c.city_name,'') AS city_name,COALESCE(\(primaryColumn),'') AS team_color_primary,COALESCE(\(secondaryColumn),'') AS team_color_secondary FROM team t LEFT JOIN city c ON c.id=t.city_id ORDER BY t.id")
        return try teams.enumerated().map { teamIndex, teamRow in
            guard let id = Int(teamRow["id"] ?? "") else { throw DatabaseIssue(message: "Team row \(teamIndex) is missing its id.") }
            let playerRows = try db.rows("SELECT DISTINCT p.id,p.player_name || ' ' || p.player_lastname AS player_name,COALESCE((s.player_skills_phys_pace+s.player_skills_phys_stamina+s.player_skills_phys_strength)/3.0,10) AS rating FROM player p JOIN team_players tp ON tp.player_id=p.id LEFT JOIN player_skills_physical s ON s.player_id=p.id WHERE tp.team_id=? ORDER BY p.id", [String(id)])
            let players = playerRows.enumerated().compactMap { playerIndex, row -> Footballer? in
                // Skip rows without a usable id instead of silently reading player 0.
                guard let playerID = Int(row["id"] ?? "") else { return nil }
                let profile = profiles[playerID]
                let role = profile?.values["position_name"].map { position in
                    if position == "GK" { return "GK" }; if position.hasPrefix("D") { return "DEF" }; if position.hasPrefix("M") { return "MID" }; if position.hasPrefix("A") { return "FWD" }; return position
                } ?? role(playerIndex)
                let rating = min(99, max(1, Int((Double(row["rating"] ?? "") ?? 10) * 5)))
                return Footballer(id: playerID, name: row["player_name"] ?? "", role: role, rating: rating,
                                  profile: profile, marketValue: values[playerID], valueHistory: histories[playerID], contractEndDate: contractEnds[playerID])
            }
            let stadium = stadiumRows.last { $0["team_id"] == String(id) }
            return Club(id: id, name: teamRow["team_name"] ?? "", city: teamRow["city_name"] ?? "", players: players,
                        teamColorPrimary: teamRow["team_color_primary"], teamColorSecondary: teamRow["team_color_secondary"],
                        stadiumName: stadium?["stadium_name"], stadiumCapacity: stadium.flatMap { Int($0["seats"] ?? "") }.map { max(0, $0) })
        }
    }
    static func role(_ index: Int) -> String { index < 2 ? "GK" : index < 8 ? "DEF" : index < 14 ? "MID" : "FWD" }
    private static func fictionalNames(from resource: String) throws -> [String] {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: resource, withExtension: "txt"),
              let contents = try? String(contentsOf: url, encoding: .utf8) else {
            throw DatabaseIssue(message: "Could not read \(resource).txt. Rebuild or reinstall the app.")
        }
        return contents.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
    static func generateFictionalLeague<R: RandomNumberGenerator>(using rng: inout R) throws -> [Club] {
        let templates = demo
        let playerCount = templates.reduce(0) { $0 + $1.players.count }
        let firstNames = try fictionalNames(from: "human_male_names")
        let surnames = try fictionalNames(from: "halfling_surnames")
        var availableFirstNames = Set(firstNames).sorted().shuffled(using: &rng)
        guard availableFirstNames.count >= playerCount, !surnames.isEmpty else {
            throw DatabaseIssue(message: "The bundled name lists have too few entries to generate a fictional league.")
        }
        return templates.map { club in
            let colors = TeamKits.generated(using: &rng)
            return Club(id: club.id, name: club.name, city: club.city, players: club.players.map { player in
                let firstName = availableFirstNames.removeLast()
                let surname = surnames[Int.random(in: surnames.indices, using: &rng)]
                return Footballer(id: player.id, name: "\(firstName) \(surname)", role: player.role,
                           rating: Int.random(in: 50...89, using: &rng), careerAge: Int.random(in: 17...35, using: &rng),
                           marketValue: Int.random(in: 1...100, using: &rng))
            }, teamColorPrimary: colors.0, teamColorSecondary: colors.1)
        }
    }
    static var demo: [Club] {
        let names = ["Northbridge FC", "Portside Athletic", "Kingswood United", "Eastgate City", "Riverside Rovers", "Westhaven FC", "Oakfield Town", "Ironvale Athletic"]
        let first = ["Luca", "Alex", "Noah", "Leo", "Daniel", "Oliver", "Mateo", "James", "Adam", "Oscar", "Ethan", "Gabriel", "Theo", "Rafael", "Samuel", "Felix", "Marco", "Hugo", "Isaac", "Nico"]
        let last = ["Silva", "Morgan", "Rossi", "Clarke", "Costa", "Bennett", "Martin", "Santos", "Reed", "Walsh", "Meyer", "Evans", "Cole", "Rivera", "Brooks", "Moretti", "Hayes", "Dubois", "Stone", "Alves"]
        return names.enumerated().map { c,name in Club(id: c+1, name: name, city: name.components(separatedBy: " ")[0], players: (0..<20).map { p in Footballer(id: c*100+p+1, name: "\(first[p]) \(last[(p+c*3)%20])", role: role(p), rating: 55 + (p*7+c*11)%35) }) }
    }
}


extension Season {
    /// Brings older saves up to the current schema version without changing their data.
    mutating func migrateSchema() {
        if schemaVersion == nil || schemaVersion! < Self.currentSchemaVersion {
            schemaVersion = Self.currentSchemaVersion
        }
    }
}
