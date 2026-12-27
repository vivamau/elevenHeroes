import SwiftUI

/// A goal moment worth celebrating: who scored, when, and a reproducible confetti seed.
struct GoalCelebration: Identifiable, Equatable {
    enum Side: Equatable { case home, away }

    let id: String
    let side: Side
    let kit: String
    let minute: Int
    let scorer: String
    let assist: String?
    let confettiSeed: UInt64

    init(goal: GoalEvent, homeClubID: Int, homeKit: String, awayKit: String) {
        side = goal.clubID == homeClubID ? .home : .away
        kit = side == .home ? homeKit : awayKit
        minute = goal.minute ?? 90
        scorer = goal.scorerName ?? goal.clubName
        assist = goal.assistName
        id = "\(goal.clubID)-\(minute)-\(goal.scorerID ?? 0)"
        confettiSeed = Self.seed(clubID: goal.clubID, minute: minute, scorerID: goal.scorerID)
    }

    /// Mixes the goal's identity so the same goal always bursts identically.
    static func seed(clubID: Int, minute: Int, scorerID: Int?) -> UInt64 {
        var hash = UInt64(bitPattern: Int64(clubID)) &* 0x9e3779b97f4a7c15
        hash = (hash ^ UInt64(bitPattern: Int64(minute))) &* 0xbf58476d1ce4e5b9
        hash = (hash ^ UInt64(bitPattern: Int64(scorerID ?? 0))) &* 0x94d049bb133111eb
        hash ^= hash >> 31
        return hash
    }
}

/// When the celebration happens: one shared wall-clock timeline for the whole goal moment.
enum GoalTiming {
    /// Total celebration length, seconds.
    static let duration: Double = 3.2
    /// Seconds for the ball to fly from boot to net — the net flash and the confetti burst both start here.
    static let shotFlight: Double = 1.05
    /// Seconds the net flash lasts after the ball arrives.
    static let flash: Double = 0.6
}

/// The geometry of a goal being replayed on the pitch.
enum GoalReplay {
    /// The boot-to-net path, seeded so the same goal always strikes from the same spot.
    static func shot(side: GoalCelebration.Side, seed: UInt64) -> GoalShot {
        var rng = SplitMix(seed: seed &* 0x9e3779b97f4a7c15)
        let lateral = Double.random(in: -0.14...0.14, using: &rng)
        let depth = Double.random(in: 0...0.06, using: &rng)
        let curve = Double.random(in: -0.1...0.1, using: &rng)
        // Home renders on the left half and attacks the right goal; away mirrors.
        let goal = CGPoint(x: side == .home ? 0.985 : 0.015, y: 0.5 + lateral * 0.35)
        // The strike sits inside the penalty area, angled across the mouth.
        let strike = CGPoint(x: side == .home ? 0.90 - depth : 0.10 + depth, y: 0.5 + lateral)
        let control = CGPoint(x: (strike.x + goal.x) / 2, y: (strike.y + goal.y) / 2 + curve)
        return GoalShot(strike: strike, control: control, goal: goal)
    }

    /// Flight progress 0...1 across the shot's flight time.
    static func flight(at progress: Double) -> Double {
        min(1, progress * GoalTiming.duration / GoalTiming.shotFlight)
    }

    /// Position along the shot's curve; flight 0 is the boot, 1 is the net.
    static func ball(in shot: GoalShot, at flight: Double) -> CGPoint {
        let u = 1 - flight
        return CGPoint(
            x: u * u * shot.strike.x + 2 * u * flight * shot.control.x + flight * flight * shot.goal.x,
            y: u * u * shot.strike.y + 2 * u * flight * shot.control.y + flight * flight * shot.goal.y)
    }
}

/// A strike-to-net path in normalized pitch coordinates (0...1 across the pitch).
struct GoalShot: Equatable {
    let strike: CGPoint
    let control: CGPoint
    let goal: CGPoint
}

/// Deterministic confetti for a goal: the same celebration always bursts identically.
enum GoalConfetti {
    enum Role: Equatable { case kit, accent, white }

    struct Particle: Equatable {
        let velocityX: Double
        let velocityY: Double
        let flutterAmplitude: Double
        let flutterFrequency: Double
        let flutterPhase: Double
        let spin: Double
        let size: Double
        let role: Role
    }

    static let count = 26
    /// Seconds the burst floats down — a longer, gentler fall for the longer celebration.
    static let fallDuration: Double = 2.1
    static let gravity: Double = 0.5
    /// Burst origin in normalized panel coordinates (y grows downward).
    static let burst = CGPoint(x: 0.5, y: 0.52)

    static func particles(seed: UInt64) -> [Particle] {
        var rng = SplitMix(seed: seed)
        return (0..<count).map { index in
            Particle(
                velocityX: Double.random(in: -0.26...0.26, using: &rng),
                velocityY: -Double.random(in: 0.12...0.38, using: &rng),
                flutterAmplitude: Double.random(in: 0.02...0.05, using: &rng),
                flutterFrequency: Double.random(in: 4...7, using: &rng),
                flutterPhase: Double.random(in: 0...(2 * Double.pi), using: &rng),
                spin: Double.random(in: -2...2, using: &rng),
                size: Double.random(in: 4...9, using: &rng),
                role: role(at: index)
            )
        }
    }

    /// 16 kit, 7 accent, 3 white — roughly 60/25/15 of the burst.
    static func role(at index: Int) -> Role {
        index < 16 ? .kit : index < 23 ? .accent : .white
    }

    /// Normalized panel coordinates; progress runs 0...1 across the fall.
    static func position(of particle: Particle, at progress: Double) -> CGPoint {
        let time = progress * fallDuration
        return CGPoint(
            x: burst.x + particle.velocityX * time
                + particle.flutterAmplitude * sin(particle.flutterFrequency * time + particle.flutterPhase),
            y: burst.y + particle.velocityY * time + 0.5 * gravity * time * time)
    }

    static func rotation(of particle: Particle, at progress: Double) -> Double {
        particle.spin * progress * fallDuration * 2 * Double.pi
    }

    /// Full opacity until the final quarter, then a straight fade.
    static func opacity(at progress: Double) -> Double {
        progress < 0.75 ? 1 : max(0, 1 - (progress - 0.75) / 0.25)
    }
}

// SplitMix64 gives the burst its own reproducible stream, mirroring the Monte Carlo trials.
struct SplitMix: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var value = state
        value = (value ^ (value >> 30)) &* 0xbf58476d1ce4e5b9
        value = (value ^ (value >> 27)) &* 0x94d049bb133111eb
        return value ^ (value >> 31)
    }
}
