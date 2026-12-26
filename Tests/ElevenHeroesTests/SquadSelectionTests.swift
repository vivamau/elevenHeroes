import Foundation
import Testing
@testable import ElevenHeroes

struct SquadSelectionTests {
    @Test func startersFollowTheDefaultFormation() {
        let club = Database.demo[0]
        let picked = SquadSelection.starters(from: club)
        #expect(picked.count == 11)
        #expect(Set(picked).count == 11)
        let roles = picked.map { id in club.players.first { $0.id == id }?.role }
        #expect(roles.filter { $0 == "GK" }.count == 1)
        #expect(roles.filter { $0 == "DEF" }.count == 4)
        #expect(roles.filter { $0 == "MID" }.count == 4)
        #expect(roles.filter { $0 == "FWD" }.count == 2)
    }

    @Test func startersFillMissingRolesWithTheBestRemainingPlayers() throws {
        var club = Database.demo[0]
        // Remove every goalkeeper: the lineup must still reach 11, filled by rating.
        club.players.removeAll { $0.role == "GK" }
        let picked = SquadSelection.starters(from: club)
        #expect(picked.count == 11)
        #expect(Set(picked).count == 11)
        // Role slots take the best players per role; the spare slot goes to the
        // highest-rated player still available.
        for (role, count) in [("DEF", 4), ("MID", 4), ("FWD", 2)] {
            let best = club.players.filter { $0.role == role }.sorted { $0.rating > $1.rating }.prefix(count).map(\.id)
            #expect(Set(best).isSubset(of: Set(picked)))
        }
        let remaining = club.players.filter { !picked.contains($0.id) }
        let spare = try #require(club.players.first { $0.id == picked.last })
        // Ratings tie, so the exact filler is unspecified — but it must be a
        // maximally-rated player among those left over.
        #expect(spare.rating >= (remaining.map(\.rating).max() ?? 0))
    }

    @Test func substitutesPreferOneGoalkeeperAndNeverOverlapTheLineup() {
        let club = Database.demo[0]
        let lineup = SquadSelection.starters(from: club)
        let subs = SquadSelection.substitutes(from: club.players, excluding: lineup)
        #expect(subs.count == 5)
        #expect(subs.allSatisfy { !lineup.contains($0) })
        let roles = subs.map { id in club.players.first { $0.id == id }?.role }
        #expect(roles.filter { $0 == "GK" }.count <= 1)
    }

    @Test func substitutesBackfillWhenTheSquadIsThin() {
        let squad = [
            Footballer(id: 1, name: "A", role: "DEF", rating: 70),
            Footballer(id: 2, name: "B", role: "MID", rating: 60),
            Footballer(id: 3, name: "C", role: "FWD", rating: 50),
        ]
        let subs = SquadSelection.substitutes(from: squad, excluding: [])
        #expect(subs.count == 3)
        #expect(Set(subs) == [1, 2, 3])
    }
}
