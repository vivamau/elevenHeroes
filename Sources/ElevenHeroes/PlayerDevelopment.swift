import Foundation

/// One player's overall rating change at a season rollover.
struct DevelopmentChange: Codable, Hashable, Identifiable {
    let playerID: Int
    let playerName: String
    let clubID: Int?
    let clubName: String
    let age: Int
    let previousRating: Int
    let newRating: Int

    var id: Int { playerID }
    var change: Int { newRating - previousRating }
}

/// The rating changes produced when a season rolled over into `year`.
struct DevelopmentReport: Codable, Equatable {
    let year: Int
    let changes: [DevelopmentChange]

    func changes(forClub id: Int) -> [DevelopmentChange] {
        changes.filter { $0.clubID == id }
    }
}

extension Footballer {
    /// Stable ceiling for players whose career did not record a potential yet.
    /// Derived only from identity and the player's age/rating when first seen.
    static func derivedPotential(rating: Int, age: Int, id: Int) -> Int {
        let mixed = UInt64(bitPattern: Int64(id)) &* 0x9E37_79B9_7F4A_7C15
        let spread = Int((mixed >> 33) % 7)
        let upside: Int
        switch age {
        case ..<19: upside = 10 + spread * 2
        case 19...21: upside = 6 + spread * 2
        case 22...24: upside = 3 + spread
        case 25...27: upside = 1 + spread / 2
        default: upside = 0
        }
        return min(99, max(rating, rating + upside))
    }

    /// Overall change for a player at the end of a season, before applying it.
    /// Young players grow toward their potential, regular starters aged 23 or
    /// younger develop one point faster, and veterans decline from 31.
    static func developmentDelta(rating: Int, potential: Int, age: Int, regularStarter: Bool) -> Int {
        let gap = potential - rating
        if age <= 27, gap > 0 {
            let rate: Double
            let cap: Int
            switch age {
            case ..<20: rate = 0.5; cap = 6
            case 20...21: rate = 0.4; cap = 5
            case 22...23: rate = 0.33; cap = 4
            default: rate = 0.25; cap = 2
            }
            var gain = min(gap, min(cap, max(1, Int((Double(gap) * rate).rounded()))))
            if regularStarter, age <= 23 { gain = min(gap, gain + 1) }
            return gain
        }
        if age >= 31 {
            let step: Int
            switch age {
            case 31...32: step = 1
            case 33...34: step = 2
            case 35...37: step = 3
            default: step = 4
            }
            return -min(max(0, rating - 1), step)
        }
        return 0
    }

    /// Applies an overall change, revalues the player on the career scale, and
    /// records the new valuation in the player's history.
    @discardableResult
    mutating func applyDevelopment(delta: Int, stadiumIncome: Int?, clubID: Int?, clubName: String?, seasonYear: Int) -> Int {
        let old = rating
        let new = min(99, max(1, old + delta))
        guard new != old else { return 0 }
        rating = new
        if marketValue != nil {
            if let stadiumIncome {
                marketValue = Self.marketValue(for: new, stadiumIncome: stadiumIncome)
            } else {
                marketValue = max(1, Int((Double(creditsValue) * Double(new) / Double(max(1, old))).rounded()))
            }
        }
        let verb = new > old ? "Improved" : "Declined"
        recordValue(teamID: clubID, teamName: clubName, event: "\(verb) · \(old) → \(new) overall", matchweek: 1, seasonYear: seasonYear)
        return new - old
    }
}

extension Season {
    /// Gives every active player a stored potential once, so later rating
    /// changes never alter the ceiling. Older saves receive one on load.
    mutating func ensureDevelopmentProfiles() {
        for clubIndex in clubs.indices {
            for playerIndex in clubs[clubIndex].players.indices where clubs[clubIndex].players[playerIndex].potential == nil {
                let player = clubs[clubIndex].players[playerIndex]
                clubs[clubIndex].players[playerIndex].potential = Footballer.derivedPotential(
                    rating: player.rating, age: player.careerAge ?? player.age(in: year), id: player.id)
            }
        }
        marketPlayers = marketPlayers?.map { entry in
            var player = entry.player
            if player.potential == nil {
                player.potential = Footballer.derivedPotential(
                    rating: player.rating, age: player.careerAge ?? player.age(in: year), id: player.id)
            }
            return MarketPlayer(player: player, clubID: entry.clubID, clubName: entry.clubName)
        }
    }

    /// Ages ratings toward potential or into decline using the completed
    /// season's starting lineups. Call after ages have been incremented.
    mutating func applyPlayerDevelopment(from completedFixtures: [Fixture]) {
        ensureDevelopmentProfiles()
        var starts: [Int: Int] = [:]
        var clubMatches: [Int: Int] = [:]
        for fixture in completedFixtures where fixture.homeGoals != nil && fixture.awayGoals != nil {
            clubMatches[fixture.home, default: 0] += 1
            clubMatches[fixture.away, default: 0] += 1
            for id in fixture.homeLineup ?? [] { starts[id, default: 0] += 1 }
            for id in fixture.awayLineup ?? [] { starts[id, default: 0] += 1 }
        }

        var changes: [DevelopmentChange] = []
        var updated: [Int: Footballer] = [:]
        for clubIndex in clubs.indices {
            let club = clubs[clubIndex]
            for playerIndex in clubs[clubIndex].players.indices {
                var player = clubs[clubIndex].players[playerIndex]
                let age = player.careerAge ?? player.age(in: year)
                guard age < 41 else { continue }
                let matches = clubMatches[club.id] ?? 0
                let playerStarts = starts[player.id] ?? 0
                let regularStarter = matches > 0 && playerStarts * 2 >= matches
                let before = player.rating
                let potential = player.potential ?? before
                let delta = Footballer.developmentDelta(rating: before, potential: potential, age: age, regularStarter: regularStarter)
                let applied = player.applyDevelopment(delta: delta, stadiumIncome: economyStadiumIncome,
                                                      clubID: club.id, clubName: club.name, seasonYear: year)
                player.developmentDelta = applied
                clubs[clubIndex].players[playerIndex] = player
                updated[player.id] = player
                if applied != 0 {
                    changes.append(DevelopmentChange(playerID: player.id, playerName: player.name, clubID: club.id,
                                                     clubName: club.name, age: age, previousRating: before, newRating: player.rating))
                }
            }
        }
        var seenMarketIDs = Set<Int>()
        marketPlayers = marketPlayers?.map { entry in
            var player = entry.player
            guard seenMarketIDs.insert(player.id).inserted else {
                return MarketPlayer(player: player, clubID: entry.clubID, clubName: entry.clubName)
            }
            if let clubPlayer = updated[player.id] {
                // Market snapshots can duplicate squad players; keep them in sync without double-applying changes.
                return MarketPlayer(player: clubPlayer, clubID: entry.clubID, clubName: entry.clubName)
            }
            let age = player.careerAge ?? player.age(in: year)
            guard age < 41 else {
                return MarketPlayer(player: player, clubID: entry.clubID, clubName: entry.clubName)
            }
            let before = player.rating
            let delta = Footballer.developmentDelta(rating: before, potential: player.potential ?? before, age: age, regularStarter: false)
            let applied = player.applyDevelopment(delta: delta, stadiumIncome: economyStadiumIncome,
                                                  clubID: entry.clubID, clubName: entry.clubName, seasonYear: year)
            player.developmentDelta = applied
            if applied != 0 {
                changes.append(DevelopmentChange(playerID: player.id, playerName: player.name, clubID: entry.clubID,
                                                 clubName: entry.clubName, age: age, previousRating: before, newRating: player.rating))
            }
            return MarketPlayer(player: player, clubID: entry.clubID, clubName: entry.clubName)
        }
        developmentReport = DevelopmentReport(year: year, changes: changes)
    }
}
