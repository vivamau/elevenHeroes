import Foundation
import Testing
@testable import ElevenHeroes

struct SimulationOutcomeTests {
    struct Seeded: RandomNumberGenerator {
        var state: UInt64 = 42
        mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state }
    }

    private func makeSeason() -> Season {
        let clubs = Database.demo
        return Season(clubs: clubs, fixtures: Season.schedule(clubs), selectedClub: 1,
                      lineup: Array(clubs[0].players.prefix(11).map(\.id)), demo: true)
    }

    @Test func simulateReportsSimulatedAndAdvancesTheRound() {
        var season = makeSeason()
        var rng = Seeded()
        #expect(season.simulate(using: &rng) == .simulated)
        #expect(season.round == 2)
    }

    @Test func simulateBlocksWhenGoalkeepersAreMissing() {
        var season = makeSeason()
        season.clubs[0].players.removeAll { $0.role == "GK" }
        var rng = Seeded()
        let before = season.round
        #expect(season.simulate(using: &rng) == .blocked("Buy enough goalkeepers to have at least two in your squad before playing."))
        #expect(season.round == before)
    }

    @Test func simulateBlocksWhenRetirementReplacementsAreNeeded() {
        var season = makeSeason()
        season.retirementReplacementsNeeded = 1
        var rng = Seeded()
        let before = season.round
        #expect(season.simulate(using: &rng) == .blocked("Buy replacements for your retired players in Market before playing."))
        #expect(season.round == before)
    }

    @Test func simulateBlocksWhenPlayersAreTooOld() {
        var season = makeSeason()
        season.clubs[1].players[0].careerAge = 41
        var rng = Seeded()
        let before = season.round
        #expect(season.simulate(using: &rng) == .blocked("This career contains players aged 41 or older. Start the next season to retire them."))
        #expect(season.round == before)
    }

    @Test func simulateReportsAlreadyFinishedWithoutAdvancing() {
        var season = makeSeason()
        var rng = Seeded()
        while season.simulate(using: &rng) == .simulated {}
        let finishedRound = season.round
        #expect(season.finished)
        #expect(season.simulate(using: &rng) == .alreadyFinished)
        #expect(season.round == finishedRound)
    }
}
