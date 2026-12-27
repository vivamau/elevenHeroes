import SwiftUI

struct MatchPlayback: Identifiable {
    let id = UUID()
    var fixture: Fixture
    let home: String
    let away: String
    var parameters: MatchSimulationParameters = .default
    var tactic: String = "Balanced"
    var homeKit = "#C2F559"
    var awayKit = "#00BCD4"
    var managedClubID: Int? = nil
    var squad: [Footballer] = []
    static let duration: Double = 60
    static let halfTime: Double = 28.5

    static func playbackTime(proposed: Double, halfTimeTaken: Bool) -> Double {
        min(proposed, halfTimeTaken ? duration : halfTime)
    }

    struct Action: Identifiable {
        let id: Int
        let minute: Int
        let text: String
        let goal: GoalEvent?
        var time: Double { Double(minute) / 90 * 57 }
    }

    var actions: [Action] {
        let passages = [
            "Kick-off! Both teams settle into their shape.",
            "\(home) work the ball across midfield, looking for an opening.",
            "\(away) press high and force the ball back into defence.",
            "A dangerous cross is cleared from the penalty area.",
            "A quick attack breaks down at the edge of the box.",
            "Half-time. The teams regroup for the second half.",
            "Play resumes, with both sides looking for space out wide.",
            "A through ball runs just too far and the keeper gathers it.",
            "The defence closes down a promising attack.",
            "The tempo rises as the final whistle approaches.",
            "One last push forward in the closing minutes."
        ]
        let minutes = [0, 9, 18, 27, 36, 45, 46, 57, 68, 79, 88]
        var result = zip(minutes, passages).enumerated().map {
            Action(id: $0.offset, minute: $0.element.0, text: $0.element.1, goal: nil)
        }
        for (index, goal) in (fixture.goalEvents ?? []).enumerated() {
            result.append(Action(id: passages.count + index, minute: goal.minute ?? 90,
                                 text: goal.goalDescription ?? "\(goal.scorerName ?? goal.clubName) scores!", goal: goal))
        }
        for (index, change) in (fixture.substitutions ?? []).enumerated() {
            result.append(Action(id: -1000 - index, minute: change.minute,
                text: "Substitution · \(change.incomingName) on for \(change.outgoingName)", goal: nil))
        }
        return result.sorted { $0.minute == $1.minute ? $0.id < $1.id : $0.minute < $1.minute }
    }

    func score(at elapsed: Double) -> (home: Int, away: Int) {
        let goals = actions.filter { $0.time <= elapsed }.compactMap(\.goal)
        return (goals.filter { $0.clubID == fixture.home }.count,
                goals.filter { $0.clubID == fixture.away }.count)
    }
}

struct LiveMatchView: View {
    let match: MatchPlayback
    let onFinish: () -> Void
    var onStrategyChange: (String, MatchSimulationParameters, Double) -> Void = { _, _, _ in }
    var onSubstitute: (Int, Int, Double) -> String? = { _, _, _ in "Substitutions unavailable." }
    @State private var paused = false
    @State private var halfTimeTaken = false
    @State private var atHalfTime = false
    @State private var showingSubstitution = false
    @State private var strategy = "Balanced"
    @State private var baselineTactic = "Balanced"
    @State private var baselineParameters = MatchSimulationParameters.default
    @State private var strategyParameters = MatchSimulationParameters.default
    @State private var elapsed: Double = 0
    @State private var showingCalculations = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var finished: Bool { elapsed >= MatchPlayback.duration }
    private var visible: [MatchPlayback.Action] { match.actions.filter { $0.time <= elapsed } }
    private var celebration: GoalCelebration? {
        guard let action = visible.last(where: { $0.goal != nil && elapsed - $0.time < GoalTiming.duration }),
              let goal = action.goal else { return nil }
        return GoalCelebration(goal: goal, homeClubID: match.fixture.home, homeKit: match.homeKit, awayKit: match.awayKit)
    }

    var body: some View {
        GeometryReader { geometry in
            let upperHeight = min(170.0, max(150.0, geometry.size.height * 0.30))
            VStack(spacing: 8) {
                scoreboard.frame(height: 78)
                HStack(alignment: .top, spacing: 8) {
                    dashboardPanel("DUGOUT", icon: "slider.horizontal.3") {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(StrategyMix.names, id: \.self) { name in
                                HStack(spacing: 6) {
                                    Text(name).font(.caption).frame(width: 62, alignment: .leading)
                                    Slider(value: Binding(get: {
                                        strategyParameters.strategyMix.value(for: name)
                                    }, set: {
                                        strategyParameters.setStrategyShare(name, to: $0)
                                    }), in: 0...1, step: 0.01, onEditingChanged: { editing in
                                        if !editing && !finished { onStrategyChange(strategy, strategyParameters, elapsed) }
                                    }).tint(AppTheme.accent).accessibilityLabel("\(name) share")
                                    Text(strategyParameters.strategyMix.value(for: name), format: .percent.precision(.fractionLength(0)))
                                        .font(.caption.monospacedDigit()).frame(width: 32, alignment: .trailing)
                                }.disabled(elapsed >= 57)
                            }
                            Button("Pause & substitute", systemImage: "arrow.left.arrow.right") {
                                paused = true
                                showingSubstitution = true
                            }.gamePrimaryAction().controlSize(.small).disabled(elapsed >= 57)
                                .padding(.top, 12)
                        }
                    }.frame(width: 250)
                    dashboardPanel("MATCH EVENTS", icon: "list.bullet") {
                        events
                    }
                    dashboardPanel("MATCH DETAILS", icon: "sportscourt") {
                        VStack(alignment: .leading, spacing: 6) {
                            detail("Competition", "Round \(match.fixture.round)")
                            detail("Venue", match.fixture.stadiumName ?? "Home stadium")
                            detail("Phase", finished ? "Full time" : atHalfTime ? "Half time" : elapsed < MatchPlayback.halfTime ? "First half" : "Second half")
                            Spacer(minLength: 0)
                        }.frame(maxWidth: .infinity, alignment: .topLeading)
                    }.frame(width: 170).help("Player movement is illustrative.")
                }.frame(height: upperHeight)
                dashboardPanel("ON THE PITCH", icon: "soccerball") {
                    HStack(spacing: 10) {
                        teamSummary(home: true).frame(width: 130)
                        ZStack {
                            // The replay ball replaces the passing ball while a goal is celebrated.
                            TacticalMatchPitch(elapsed: elapsed, reduceMotion: reduceMotion,
                                               homeKit: match.homeKit, awayKit: match.awayKit,
                                               showBall: celebration == nil || reduceMotion)
                            if let celebration {
                                // Ids restart each sequence per goal, so close goals retarget cleanly.
                                GoalShotReplay(celebration: celebration, reduceMotion: reduceMotion).id(celebration.id)
                                GoalBanner(celebration: celebration, reduceMotion: reduceMotion).id(celebration.id)
                                GoalConfettiLayer(celebration: celebration, reduceMotion: reduceMotion).id(celebration.id)
                            }
                        }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        teamSummary(home: false).frame(width: 130)
                    }
                }
                HStack {
                    Text(finished ? "Match report ready" : atHalfTime ? "Half time · adjust tactics or substitutions" : "\(max(0, 60 - Int(elapsed))) seconds to full time")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if atHalfTime {
                        Button("Start second half", systemImage: "play.fill") {
                            atHalfTime = false
                            paused = false
                        }.gamePrimaryAction()
                    }
                    Button("Score calculations") { showingCalculations = true }.gamePrimaryAction().disabled(!finished)
                    Button("View match report", action: onFinish).gamePrimaryAction().disabled(!finished).keyboardShortcut(.defaultAction)
                }.controlSize(.small)
            }.padding(12)
        }.frame(width: min(920, (NSScreen.main?.visibleFrame.width ?? 1024) - 48), height: AppTheme.sheetHeight(620))
            .background(LinearGradient(colors: [AppTheme.background, Color(red: 0.025, green: 0.22, blue: 0.15)], startPoint: .top, endPoint: .bottom))
            .preferredColorScheme(.dark)
            .interactiveDismissDisabled()
            .sheet(isPresented: $showingCalculations) {
                ScoreCalculationView(fixture: match.fixture, homeName: match.home, awayName: match.away)
            }
            .sheet(isPresented: $showingSubstitution) {
                MatchSubstitutionView(match: match, onSubstitute: { off, on in onSubstitute(off, on, elapsed) }, onResume: {
                    showingSubstitution = false
                    if !atHalfTime { paused = false }
                })
            }
            .onAppear {
                baselineTactic = match.tactic
                baselineParameters = match.parameters
                strategy = match.tactic
                strategyParameters = match.parameters
            }
            .task(id: paused) {
                guard !paused, !finished else { return }
                let startingElapsed = elapsed
                let clock = ContinuousClock()
                let start = clock.now
                while !Task.isCancelled && !finished {
                    do { try await clock.sleep(until: start.advanced(by: .milliseconds(Int((elapsed - startingElapsed + 0.1) * 1000)))) }
                    catch { return }
                    let duration = start.duration(to: clock.now).components
                    elapsed = MatchPlayback.playbackTime(
                        proposed: startingElapsed + Double(duration.seconds) + Double(duration.attoseconds) / 1e18,
                        halfTimeTaken: halfTimeTaken)
                    if !halfTimeTaken && elapsed >= MatchPlayback.halfTime {
                        halfTimeTaken = true
                        atHalfTime = true
                        paused = true
                        return
                    }
                    if finished {
                        strategy = baselineTactic
                        strategyParameters = baselineParameters
                    }
                }
            }
    }

    private var scoreboard: some View {
        VStack(spacing: 6) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(finished ? "FULL TIME" : atHalfTime ? "HALF TIME" : paused ? "PAUSED" : "LIVE MATCH")
                        .font(.caption2.bold()).foregroundStyle(AppTheme.accent)
                    Text("\(min(90, Int(elapsed / 57 * 90)))′")
                        .font(.title2.monospacedDigit().bold())
                }.frame(width: 80, alignment: .leading)
                MatchTeamLabel(name: match.home, kit: match.homeKit).frame(maxWidth: .infinity, alignment: .trailing)
                let score = match.score(at: elapsed)
                HStack(spacing: 8) {
                    ScoreDigit(value: score.home, reduceMotion: reduceMotion)
                    Text(":")
                    ScoreDigit(value: score.away, reduceMotion: reduceMotion)
                }.font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit().fixedSize()
                MatchTeamLabel(name: match.away, kit: match.awayKit).frame(maxWidth: .infinity, alignment: .leading)
            }.font(.headline)
            ProgressView(value: elapsed, total: MatchPlayback.duration).tint(AppTheme.accent)
        }.padding(10).background(.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 8))
    }

    private func dashboardPanel<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.system(size: 11, weight: .heavy)).tracking(1)
                .foregroundStyle(.white.opacity(0.65))
            content()
        }.padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(red: 0.075, green: 0.11, blue: 0.13).opacity(0.95), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.12)))
    }

    private func detail(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.caption.bold()).lineLimit(2).help(value)
        }
    }

    private func teamSummary(home: Bool) -> some View {
        let clubID = home ? match.fixture.home : match.fixture.away
        let goals = visible.compactMap(\.goal).filter { $0.clubID == clubID }
        return VStack(alignment: .leading, spacing: 6) {
            MatchTeamLabel(name: home ? match.home : match.away, kit: home ? match.homeKit : match.awayKit)
                .font(.caption.bold())
            HStack {
                Text("Goals")
                Spacer()
                Text("\(goals.count)").bold().monospacedDigit()
            }.font(.caption).padding(7).background(.white.opacity(0.06))
            ScrollView {
            VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(goals.enumerated()), id: \.offset) { _, goal in
                Text("\(goal.minute ?? 90)′  \(goal.scorerName ?? goal.clubName)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            }
            }
            Text(home ? "HOME" : "AWAY").font(.caption2.bold()).tracking(2).foregroundStyle(.secondary)
        }.frame(maxHeight: .infinity, alignment: .top)
    }

    private var events: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(visible) { action in
                        EventRow(action: action, homeClubID: match.fixture.home,
                                 homeKit: match.homeKit, awayKit: match.awayKit, reduceMotion: reduceMotion)
                            .id(action.id)
                        Divider().opacity(0.4)
                    }
                    if finished { Text("Full time — the final whistle blows.").font(.headline).id(-1) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: visible.count) { _, _ in
                if let last = visible.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
            .onChange(of: finished) { _, done in if done { proxy.scrollTo(-1, anchor: .bottom) } }
        }
    }

}

/// The shirt shows the kit selected for this fixture, including any clash-driven alternate.
private struct MatchTeamLabel: View {
    let name: String
    let kit: String

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let logo = CSVTeam.logo(for: name), let url = URL(string: logo) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFit() }
                        else { Image(systemName: "shield.lefthalf.filled").foregroundStyle(.secondary) }
                    }
                } else {
                    Image(systemName: "shield.lefthalf.filled").foregroundStyle(.secondary)
                }
            }.frame(width: 24, height: 24).accessibilityHidden(true)
            Text(name).lineLimit(2)
            Image(systemName: "tshirt.fill")
                .font(.system(size: 17))
                .foregroundStyle(TeamKits.color(kit))
                .padding(5)
                .background(AppTheme.background, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.35)))
                .help("Match shirt colour: \(kit)")
                .accessibilityLabel("Match shirt colour \(kit)")
        }.accessibilityElement(children: .combine)
    }
}

/// A score digit that pops when its value changes; the spring retargets if goals arrive close together.
private struct ScoreDigit: View {
    let value: Int
    let reduceMotion: Bool
    @State private var scale: CGFloat = 1

    var body: some View {
        Text("\(value)")
            .scaleEffect(scale)
            .task(id: value) {
                guard !reduceMotion, value > 0 else { return }
                withAnimation(.spring(response: 0.16, dampingFraction: 0.45)) { scale = 1.3 }
                try? await Task.sleep(for: .milliseconds(160))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.34, dampingFraction: 0.55)) { scale = 1 }
            }
    }
}

/// A match-event line; goals wear a kit-coloured rail and fade in once.
private struct EventRow: View {
    let action: MatchPlayback.Action
    let homeClubID: Int
    let homeKit: String
    let awayKit: String
    let reduceMotion: Bool
    @State private var shown = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let goal = action.goal {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(TeamKits.color(goal.clubID == homeClubID ? homeKit : awayKit))
                    .frame(width: 3, height: 13)
                    .padding(.top, 3)
            }
            Text("\(action.minute)′").font(.caption.monospacedDigit().bold())
                .foregroundStyle(AppTheme.accent).frame(width: 28, alignment: .leading)
            Text(action.text).font(.callout)
                .foregroundStyle(action.goal == nil ? Color.white.opacity(0.7) : .white)
                .fixedSize(horizontal: false, vertical: true)
        }
        .opacity(action.goal == nil || reduceMotion || shown ? 1 : 0)
        .onAppear {
            guard action.goal != nil, !reduceMotion else { return }
            withAnimation(.easeOut(duration: 0.2)) { shown = true }
        }
    }
}

/// The GOAL banner: springs in, holds, then drifts off toward the scoring side.
private struct GoalBanner: View {
    let celebration: GoalCelebration
    let reduceMotion: Bool
    @State private var scale: CGFloat = 0.9
    @State private var opacity: Double = 0
    @State private var drift: CGFloat = 0

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 6) {
                Text("GOAL!")
                    .font(.system(size: 27, weight: .black, design: .rounded))
                    .foregroundStyle(TeamKits.color(celebration.kit))
                Text("· \(celebration.minute)′")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.85))
            }
            Text(celebration.scorer).font(.headline)
            if let assist = celebration.assist {
                Text("assist · \(assist)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 13)
        .background(.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(TeamKits.color(celebration.kit), lineWidth: 2))
        .scaleEffect(reduceMotion ? 1 : scale)
        .opacity(reduceMotion ? 1 : opacity)
        .offset(x: drift)
        // The events list and score already announce the goal — no double VoiceOver.
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { return }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.78)) { scale = 1; opacity = 1 }
            try? await Task.sleep(for: .milliseconds(2300))
            guard !Task.isCancelled else { return }
            withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.6)) {
                opacity = 0
                drift = celebration.side == .home ? -44 : 44
            }
        }
    }
}

/// The goal being replayed: the ball is struck from the penalty area, curves into the net,
/// and the net flashes as it arrives. The passing ball is hidden while this plays.
private struct GoalShotReplay: View {
    let celebration: GoalCelebration
    let reduceMotion: Bool
    @State private var start = Date()
    @State private var finished = false

    var body: some View {
        Group {
            if reduceMotion || finished {
                Color.clear
            } else {
                TimelineView(.animation) { timeline in
                    let progress = min(1, timeline.date.timeIntervalSince(start) / GoalTiming.duration)
                    Canvas { context, size in
                        draw(progress: progress, in: size, context: context)
                    }
                }
                .task {
                    try? await Task.sleep(for: .seconds(GoalTiming.duration))
                    guard !Task.isCancelled else { return }
                    finished = true
                }
            }
        }
        // The banner and events list carry the announcement — the replay is decoration.
        .accessibilityHidden(true)
    }

    private func draw(progress: Double, in size: CGSize, context: GraphicsContext) {
        // Same inset as TacticalMatchPitch so the ball lands exactly in the goal mouth.
        let rect = CGRect(x: 12, y: 10, width: max(1, size.width - 24), height: max(1, size.height - 20))
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: rect.minX + p.x * rect.width, y: rect.minY + p.y * rect.height)
        }
        let shot = GoalReplay.shot(side: celebration.side, seed: celebration.confettiSeed)
        let elapsedSinceGoal = progress * GoalTiming.duration
        let flight = GoalReplay.flight(at: progress)
        let kit = TeamKits.color(celebration.kit)
        // The ball dissolves into the net as the flash plays.
        let ballFade = min(1, max(0, 1 - (elapsedSinceGoal - GoalTiming.shotFlight) / GoalTiming.flash))
        if ballFade > 0 {
            for step in 1...9 {
                let trail = flight - Double(step) * 0.05
                guard trail > 0 else { continue }
                let dot = point(GoalReplay.ball(in: shot, at: trail))
                let radius = 4 - Double(step) * 0.35
                context.fill(Path(ellipseIn: CGRect(x: dot.x - radius, y: dot.y - radius,
                                                    width: radius * 2, height: radius * 2)),
                             with: .color(kit.opacity(0.5 * ballFade * (1 - Double(step) / 10))))
            }
            let position = point(GoalReplay.ball(in: shot, at: flight))
            let radius: CGFloat = 5.5
            context.fill(Path(ellipseIn: CGRect(x: position.x - radius, y: position.y - radius,
                                                width: radius * 2, height: radius * 2)),
                         with: .color(.white.opacity(ballFade)))
            context.stroke(Path(ellipseIn: CGRect(x: position.x - radius, y: position.y - radius,
                                                  width: radius * 2, height: radius * 2)),
                           with: .color(kit.opacity(ballFade)), lineWidth: 1.5)
        }
        let flash = (elapsedSinceGoal - GoalTiming.shotFlight) / GoalTiming.flash
        guard flash > 0, flash < 1 else { return }
        let centre = point(shot.goal)
        let radius = 6 + 34 * flash
        context.stroke(Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius,
                                              width: radius * 2, height: radius * 2)),
                       with: .color(kit.opacity(0.9 * (1 - flash))), lineWidth: 3)
        let inner = radius * 0.55
        context.stroke(Path(ellipseIn: CGRect(x: centre.x - inner, y: centre.y - inner,
                                              width: inner * 2, height: inner * 2)),
                       with: .color(.white.opacity(0.5 * (1 - flash))), lineWidth: 1.5)
    }
}

/// A one-shot confetti burst over the pitch, seeded so the same goal always bursts identically.
/// The burst waits for the ball to reach the net, then floats down for the rest of the celebration.
private struct GoalConfettiLayer: View {
    let celebration: GoalCelebration
    let reduceMotion: Bool
    @State private var start = Date()
    @State private var started = false
    @State private var finished = false

    var body: some View {
        if reduceMotion || finished || !started {
            Color.clear
        } else {
            TimelineView(.animation) { timeline in
                let progress = min(1, timeline.date.timeIntervalSince(start) / GoalConfetti.fallDuration)
                Canvas { context, size in
                    let fade = GoalConfetti.opacity(at: progress)
                    guard fade > 0 else { return }
                    for particle in GoalConfetti.particles(seed: celebration.confettiSeed) {
                        context.fill(scrap(of: particle, at: progress, in: size),
                                     with: .color(color(of: particle.role).opacity(fade)))
                    }
                }
            }
            .task {
                try? await Task.sleep(for: .seconds(GoalTiming.shotFlight))
                guard !Task.isCancelled else { return }
                start = Date()
                started = true
                try? await Task.sleep(for: .seconds(GoalConfetti.fallDuration))
                guard !Task.isCancelled else { return }
                finished = true
            }
        }
    }

    /// A small rotated paper scrap centred on the particle's position.
    private func scrap(of particle: GoalConfetti.Particle, at progress: Double, in size: CGSize) -> Path {
        let centre = GoalConfetti.position(of: particle, at: progress)
        let x = centre.x * size.width
        let y = centre.y * size.height
        let angle = GoalConfetti.rotation(of: particle, at: progress)
        let halfWidth = particle.size / 2
        let halfHeight = particle.size * 0.31
        let corners = [(-halfWidth, -halfHeight), (halfWidth, -halfHeight), (halfWidth, halfHeight), (-halfWidth, halfHeight)]
            .map { corner in
                CGPoint(x: x + corner.0 * cos(angle) - corner.1 * sin(angle),
                        y: y + corner.0 * sin(angle) + corner.1 * cos(angle))
            }
        var rect = Path()
        rect.move(to: corners[0])
        for corner in corners.dropFirst() { rect.addLine(to: corner) }
        rect.closeSubpath()
        return rect
    }

    private func color(of role: GoalConfetti.Role) -> Color {
        role == .kit ? TeamKits.color(celebration.kit) : role == .accent ? AppTheme.accent : .white
    }
}
