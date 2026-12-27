import Foundation
import Testing
@testable import ElevenHeroes

struct GoalCelebrationTests {
    private func event(clubID: Int = 7, scorerID: Int? = 3, scorerName: String? = "Ada",
                       assistName: String? = nil, minute: Int? = 34) -> GoalEvent {
        GoalEvent(clubID: clubID, clubName: "Test FC", scorerID: scorerID, scorerName: scorerName,
                  assistID: nil, assistName: assistName, minute: minute, goalDescription: nil)
    }

    @Test func sideAndKitFollowTheScoringClub() {
        let home = GoalCelebration(goal: event(), homeClubID: 7, homeKit: "#C2F559", awayKit: "#00BCD4")
        #expect(home.side == .home)
        #expect(home.kit == "#C2F559")
        let away = GoalCelebration(goal: event(clubID: 9), homeClubID: 7, homeKit: "#C2F559", awayKit: "#00BCD4")
        #expect(away.side == .away)
        #expect(away.kit == "#00BCD4")
    }

    @Test func namesAndMinuteFallBackSensibly() {
        let celebration = GoalCelebration(goal: event(scorerID: nil, scorerName: nil, minute: nil),
                                          homeClubID: 7, homeKit: "#aaa", awayKit: "#bbb")
        #expect(celebration.minute == 90)
        #expect(celebration.scorer == "Test FC")
        #expect(celebration.assist == nil)
        let assisted = GoalCelebration(goal: event(assistName: "Bob"), homeClubID: 7, homeKit: "#aaa", awayKit: "#bbb")
        #expect(assisted.assist == "Bob")
    }

    @Test func identityAndSeedAreStableAndDistinct() {
        let first = GoalCelebration(goal: event(), homeClubID: 7, homeKit: "#a", awayKit: "#b")
        let same = GoalCelebration(goal: event(), homeClubID: 7, homeKit: "#a", awayKit: "#b")
        #expect(first.id == same.id)
        #expect(first.confettiSeed == same.confettiSeed)
        let otherScorer = GoalCelebration(goal: event(scorerID: 4), homeClubID: 7, homeKit: "#a", awayKit: "#b")
        #expect(otherScorer.confettiSeed != first.confettiSeed)
        let otherMinute = GoalCelebration(goal: event(minute: 60), homeClubID: 7, homeKit: "#a", awayKit: "#b")
        #expect(otherMinute.confettiSeed != first.confettiSeed)
    }

    @Test func confettiIsReproducibleForASeed() {
        #expect(GoalConfetti.particles(seed: 42) == GoalConfetti.particles(seed: 42))
        #expect(GoalConfetti.particles(seed: 1) != GoalConfetti.particles(seed: 2))
    }

    @Test func confettiFollowsTheColorMix() {
        let particles = GoalConfetti.particles(seed: 7)
        #expect(particles.count == GoalConfetti.count)
        #expect(particles.filter { $0.role == .kit }.count == 16)
        #expect(particles.filter { $0.role == .accent }.count == 7)
        #expect(particles.filter { $0.role == .white }.count == 3)
    }

    @Test func particlesStayNearThePanelAndFallBelowTheBurst() {
        let particles = GoalConfetti.particles(seed: 42)
        for progress in [0.0, 0.25, 0.5, 0.75, 1.0] {
            for particle in particles {
                let point = GoalConfetti.position(of: particle, at: progress)
                #expect(point.x.isFinite && point.y.isFinite)
                #expect(point.x >= -0.1 && point.x <= 1.1)
                #expect(point.y >= 0.35 && point.y <= 1.7)
            }
        }
        // Gravity dominates by the end: every particle has fallen below the burst origin.
        for particle in particles {
            #expect(GoalConfetti.position(of: particle, at: 1.0).y >= GoalConfetti.burst.y)
        }
    }

    @Test func opacityHoldsThenFadesInTheFinalQuarter() {
        #expect(GoalConfetti.opacity(at: 0) == 1)
        #expect(GoalConfetti.opacity(at: 0.75) == 1)
        #expect(GoalConfetti.opacity(at: 1) == 0)
        var previous = 1.0
        for step in 0...20 {
            let value = GoalConfetti.opacity(at: Double(step) / 20)
            #expect(value <= previous)
            previous = value
        }
    }

    @Test func shotsAreSeededMirroredAndReproducible() {
        let home = GoalReplay.shot(side: .home, seed: 11)
        #expect(home == GoalReplay.shot(side: .home, seed: 11))
        let away = GoalReplay.shot(side: .away, seed: 11)
        // Home attacks the right goal, away mirrors — and both strike from inside the box.
        #expect(home.strike.x > away.strike.x)
        #expect(home.goal.x > away.goal.x)
        #expect(home.strike.x >= 0.83 && home.strike.x <= 0.91)
        #expect(away.strike.x >= 0.09 && away.strike.x <= 0.17)
        #expect(home.goal.y >= 0.42 && home.goal.y <= 0.58)
        #expect(GoalReplay.shot(side: .home, seed: 12) != home)
    }

    @Test func theBallLeavesTheBootAndLandsInTheNet() {
        let shot = GoalReplay.shot(side: .home, seed: 5)
        #expect(GoalReplay.ball(in: shot, at: 0) == shot.strike)
        #expect(GoalReplay.ball(in: shot, at: 1) == shot.goal)
        for step in 0...10 {
            let point = GoalReplay.ball(in: shot, at: Double(step) / 10)
            #expect(point.x >= 0 && point.x <= 1)
            #expect(point.y >= 0 && point.y <= 1)
        }
    }

    @Test func flightTracksTheShotAndClampsAtTheNet() {
        #expect(GoalReplay.flight(at: 0) == 0)
        #expect(GoalReplay.flight(at: GoalTiming.duration / GoalTiming.shotFlight) == 1)
        #expect(GoalReplay.flight(at: 1) == 1)
        var previous = -1.0
        for step in 0...20 {
            let value = GoalReplay.flight(at: Double(step) / 20)
            #expect(value >= previous)
            previous = value
        }
    }

    @Test func theCelebrationFitsInsideItsWindow() {
        #expect(GoalTiming.shotFlight < GoalTiming.duration)
        #expect(GoalTiming.shotFlight + GoalConfetti.fallDuration <= GoalTiming.duration)
        #expect(GoalTiming.shotFlight + GoalTiming.flash <= GoalTiming.duration)
    }
}
