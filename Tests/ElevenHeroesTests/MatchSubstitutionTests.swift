import Foundation
import Testing
@testable import ElevenHeroes

struct MatchSubstitutionTests {
    @Test func substitutionPreservesPastAndChangesOnlyMatchLineup() throws {
        let clubs = Array(Database.demo.prefix(4))
        var season = Season(clubs: clubs, fixtures: Season.schedule(clubs), selectedClub: clubs[0].id, demo: true)
        let squad = clubs[0].players
        season.lineup = [squad[0].id] + Array(squad.filter { $0.role != "GK" }.prefix(10).map(\.id))
        season.substitutes = Array(squad.filter { !season.lineup.contains($0.id) }.prefix(5).map(\.id))
        let savedLineup = season.lineup
        var rng = SeasonTests.Seeded(state: 42)
        season.simulate(using: &rng)
        let original = try #require(season.fixtures.first { $0.round == 1 && ($0.home == season.selectedClub || $0.away == season.selectedClub) })
        let off = try #require(squad.first { original.activeLineup(for: season.selectedClub).contains($0.id) && $0.role != "GK" })
        let on = try #require(squad.first { original.availableBench(for: season.selectedClub).contains($0.id) && $0.role != "GK" })
        let result = try season.substitute(fixtureID: original.id, outgoing: off.id, incoming: on.id,
            minute: 30, parameters: .default, rng: &rng)
        let stage = try #require(result.scoreCalculations?.last)
        let impact = try #require(stage.substitutionImpact)
        let strengthChange = Double(on.rating - off.rating) / 11
        #expect(abs(impact.strengthAfter - impact.strengthBefore - strengthChange) < 0.000001)
        let expectedHomeChange = strengthChange * MatchSimulationParameters.default.powerWeight * (original.home == season.selectedClub ? 1 : -1)
        #expect(abs(stage.home.strength - impact.homeBefore.strength - expectedHomeChange) < 0.000001)
        #expect(abs(stage.away.strength - impact.awayBefore.strength + expectedHomeChange) < 0.000001)
        #expect(impact.change.outgoingID == off.id && impact.change.incomingID == on.id)
        #expect(result.activeLineup(for: season.selectedClub).count == 11)
        #expect(result.activeLineup(for: season.selectedClub).contains(on.id))
        #expect(!result.activeLineup(for: season.selectedClub).contains(off.id))
        #expect(!result.availableBench(for: season.selectedClub).contains(on.id))
        #expect(season.lineup == savedLineup)
        #expect(result.homeLineup == original.homeLineup && result.awayLineup == original.awayLineup)
        #expect((result.goalEvents ?? []).filter { ($0.minute ?? 90) <= 30 }.map(\.scorerID) == (original.goalEvents ?? []).filter { ($0.minute ?? 90) <= 30 }.map(\.scorerID))
        #expect((result.goalEvents ?? []).filter { ($0.minute ?? 90) > 30 }.allSatisfy { $0.scorerID != off.id && $0.assistID != off.id })
        #expect(throws: (any Error).self) {
            try season.substitute(fixtureID: original.id, outgoing: on.id, incoming: off.id, minute: 31, parameters: .default, rng: &rng)
        }
        let decoded = try JSONDecoder().decode(Fixture.self, from: JSONEncoder().encode(result))
        #expect(decoded.scoreCalculations?.last?.substitutionImpact?.strengthAfter == impact.strengthAfter)
        #expect(decoded.scoreCalculations?.last?.substitutionImpact?.homeBefore.expected == impact.homeBefore.expected)
        #expect(decoded.substitutions?.first?.incomingID == on.id)
        #expect(decoded.activeLineup(for: season.selectedClub) == result.activeLineup(for: season.selectedClub))
    }

    /// Issue #1: a substituted player must never return to the pitch. The old
    /// `toggle` bug could leave a starter also listed on the bench; the bench must
    /// still refuse them, both before and after they are substituted off.
    @Test func aSubstitutedPlayerCannotReturnEvenWhenTheBenchOverlapsTheXI() throws {
        let clubs = Array(Database.demo.prefix(4))
        var season = Season(clubs: clubs, fixtures: Season.schedule(clubs), selectedClub: clubs[0].id, demo: true)
        let squad = clubs[0].players
        let keeper = try #require(squad.first { $0.role == "GK" })
        let outfielders = squad.filter { $0.role != "GK" }
        season.lineup = [keeper.id] + Array(outfielders.prefix(10).map(\.id))
        // Reproduce the old corruption: the last starter also sits on the bench.
        let overlap = outfielders[9]
        season.substitutes = [overlap.id] + Array(outfielders.dropFirst(10).prefix(4).map(\.id))
        var rng = SeasonTests.Seeded(state: 7)
        season.simulate(using: &rng)
        let fixture = try #require(season.fixtures.first { $0.round == 1 && ($0.home == season.selectedClub || $0.away == season.selectedClub) })
        // A starter is on the pitch but never offered as a substitute.
        #expect(fixture.activeLineup(for: season.selectedClub).contains(overlap.id))
        #expect(!fixture.availableBench(for: season.selectedClub).contains(overlap.id))
        // They cannot be substituted on while already starting.
        let starter = outfielders[0]
        #expect(throws: (any Error).self) {
            try season.substitute(fixtureID: fixture.id, outgoing: starter.id, incoming: overlap.id, minute: 20, parameters: .default, rng: &rng)
        }
        // Substituting them off works, and they can never come back on.
        let on = try #require(fixture.availableBench(for: season.selectedClub).first { id in squad.first { $0.id == id }?.role != "GK" })
        let result = try season.substitute(fixtureID: fixture.id, outgoing: overlap.id, incoming: on, minute: 30, parameters: .default, rng: &rng)
        #expect(result.activeLineup(for: season.selectedClub).contains(on))
        #expect(!result.activeLineup(for: season.selectedClub).contains(overlap.id))
        #expect(!result.availableBench(for: season.selectedClub).contains(overlap.id))
        #expect(throws: (any Error).self) {
            try season.substitute(fixtureID: fixture.id, outgoing: on, incoming: overlap.id, minute: 31, parameters: .default, rng: &rng)
        }
    }

    /// The root cause of issue #1: promoting a bench player into the XI must remove
    /// them from the bench so the two lists can never overlap.
    @Test @MainActor func promotingASubstituteToTheXIRemovesThemFromTheBench() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = GameStore(saveURL: folder.appending(path: "season.json"))
        store.generateCareerData()
        store.start(1)
        let before = try #require(store.season)
        #expect(before.lineup.count == 11)
        #expect(Set(before.lineup).intersection(Set(before.substitutes)).isEmpty)
        // Free a starting slot, then move a bench player into the XI.
        store.toggle(before.lineup[0])
        let promoted = try #require(store.season?.substitutes.first)
        store.toggle(promoted)
        let season = try #require(store.season)
        #expect(season.lineup.count == 11)
        #expect(season.lineup.contains(promoted))
        #expect(!season.substitutes.contains(promoted))
        #expect(Set(season.lineup).intersection(Set(season.substitutes)).isEmpty)
    }
}
