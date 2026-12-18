import SwiftUI
import RestABitCore

@MainActor
struct PracticeCard: View {
    private typealias Timing = PelvicPracticeTiming
    @ObservedObject var clock: PracticeClock
    let reminder: Reminder
    @Environment(\.colorScheme) private var colorScheme
    let width: CGFloat
    let imageSize: CGFloat
    let motion: Bool
    let scheduled: Bool
    let start: () -> Void
    let next: () -> Void
    let snooze: () -> Void
    let dismiss: () -> Void
    let poses = PracticeImages()

    var name: String {
        reminder == .shoulders ? Copy.text("肩颈放松", "Neck & shoulders") : Copy.text("盆底肌练习", "Pelvic floor practice")
    }
    private var palette: Palette { Palette(dark: colorScheme == .dark) }

    var body: some View {
        Group {
            if let start = clock.timelineStart {
                let date = Date(timeIntervalSinceNow: start - ProcessInfo.processInfo.systemUptime)
                TimelineView(.periodic(from: date, by: 1)) { _ in
                    let elapsed = ProcessInfo.processInfo.systemUptime - start
                    content(elapsed: motion ? elapsed : floor(elapsed))
                }
            } else {
                content(elapsed: nil)
            }
        }
        .padding(.horizontal, width < 340 ? 12 : 20)
        .padding(.vertical, 15)
        .frame(width: width)
        #if DEBUG
        .coordinateSpace(name: "practiceCard")
        #endif
        .background(alignment: .top) {
            PracticeBackdrop(size: imageSize, dark: palette.dark, shoulders: reminder == .shoulders,
                             inviting: clock.timelineStart == nil, motion: motion)
                .padding(.top, 46)
        }
        .background(palette.paper)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private struct Phase {
        let title: String
        let status: String
        let hint: String
        let number: Int
        let remaining: Double
        let duration: Double
        let seconds: Int
        let announcement: String
        var nextLabel: String?
    }

    @ViewBuilder
    private func content(elapsed: TimeInterval?) -> some View {
        if reminder == .shoulders {
            let cue = ShoulderRelaxationTiming.cue(at: elapsed ?? 0)
            let ended = cue.secondsLeft == 0
            let phase = Phase(title: ended ? Copy.text("本轮结束", "Session ended") : cue.displayTitle,
                              status: cue.status, hint: ended ? Copy.text("歇哈嘛", "Take a moment.") : cue.hint,
                              number: cue.number, remaining: cue.phaseRemaining,
                              duration: ShoulderRelaxationTiming.stepSeconds, seconds: cue.secondsLeft,
                              announcement: ended ? Copy.text("本轮结束", "Session ended") : cue.announcement,
                              nextLabel: cue.nextLabel)
            let total = Int(ShoulderRelaxationTiming.duration / 60)
            let seconds = Int(ShoulderRelaxationTiming.stepSeconds)
            let count = ShoulderRelaxationTiming.stepCount
            layout(elapsed == nil ? nil : phase, count: count, tone: palette.accent,
                   duration: Copy.text("共 \(total) 分钟", "\(total) min total"),
                   invitation: Copy.text("\(count) 个动作，每侧 \(seconds) 秒。疼或晕就停。",
                                         "\(count) moves, \(seconds) seconds per side.\nStop if it hurts or you feel dizzy.")) {
                shoulderImage(cue)
            }
        } else {
            let cue = elapsed.map { Timing.cue(elapsed: $0) }
            let resting = cue?.phase == .release || cue?.phase == .finished
            let color = cue?.phase == .prepare ? palette.quiet : palette.accent
            let phase = cue.map {
                Phase(title: $0.title, status: $0.roundLabel, hint: hint(for: $0), number: $0.round,
                      remaining: $0.phaseRemaining, duration: $0.phaseDuration,
                      seconds: $0.secondsLeft, announcement: $0.announcement)
            }
            layout(phase, count: Timing.rounds, tone: color,
                   duration: Copy.text("共 \(Int(Timing.duration)) 秒", "\(Int(Timing.duration)) s total"),
                   invitation: hint(for: nil)) {
                if let image = poses.pelvicPose(resting: resting) {
                    Image(decorative: image, scale: 2)
                        .resizable().scaledToFit()
                        .padding(imageSize * (cue == nil ? 0.05 : 0.105))
                }
            }
        }
    }

    @ViewBuilder
    private func shoulderImage(_ cue: ShoulderRelaxationTiming.Cue) -> some View {
        if let pose = poses.image(for: cue.step) {
            let open = motion ? poses.openPose(for: cue) : nil
            Image(decorative: open ?? pose, scale: 2)
                .resizable().scaledToFit()
                .overlay {
                    ShoulderGuideArrows(step: cue.step, openElbows: open != nil)
                        .stroke(palette.dark ? .white : Color(red: 0.54, green: 0.22, blue: 0.10),
                                style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                        .shadow(color: .black.opacity(palette.dark ? 0.9 : 0), radius: 1)
                }
                .scaleEffect(x: cue.secondSide ? -1 : 1, y: 1)
                .padding(imageSize * (clock.timelineStart == nil ? 0.05 : 0.10))
                .transaction { $0.animation = nil }
        }
    }

    private func layout<Art: View>(_ phase: Phase?, count: Int, tone: Color, duration: String,
                                   invitation: String, @ViewBuilder image: () -> Art) -> some View {
        let title = phase?.title ?? reminder.nudge
        let announcement = phase?.announcement
        return VStack(spacing: 0) {
            HStack {
                Label(name, systemImage: reminder.icon)
                    .fontWeight(.semibold)
                Spacer(minLength: 4)
                if let phase {
                    Text(phase.status).monospacedDigit()
                } else {
                    let label = scheduled ? Copy.text("跳过", "Skip") : Copy.text("关闭", "Close")
                    Button(action: dismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 26, height: 26)
                            .background(palette.ink.opacity(0.07), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(label)
                    .accessibilityLabel(label)
                    .keyboardShortcut(.cancelAction)
                }
            }
            .foregroundStyle(palette.quiet)
            .font(.system(size: 13))
            .frame(height: 26)
            .lineLimit(1)
            .minimumScaleFactor(0.88)

            ZStack {
                if let phase, phase.seconds > 0 {
                    Circle().strokeBorder(palette.track, lineWidth: 3)
                    PracticeRing(size: imageSize, remaining: phase.remaining, duration: phase.duration,
                                 tone: tone, motion: motion)
                }
                image()
            }
            .frame(width: imageSize, height: imageSize)
            #if DEBUG
            .background {
                GeometryReader { proxy in
                    Color.clear.onAppear { clock.artworkBounds = proxy.frame(in: .named("practiceCard")) }
                }
            }
            #endif
            .padding(.vertical, 5)
            .accessibilityHidden(true)

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                if let phase, phase.seconds > 0 {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(phase.seconds)").font(.system(size: 29, weight: .semibold).monospacedDigit())
                        Text(Copy.text("秒", "s")).font(.system(size: 15, weight: .medium))
                    }
                    .foregroundStyle(tone)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Copy.text("剩余 \(phase.seconds) 秒", "\(phase.seconds) seconds left"))
                }
            }
            .frame(height: 36)
            .lineLimit(1)
            .minimumScaleFactor(0.8)

            Text(phase?.hint ?? (duration + " · " + invitation))
                .font(.system(size: 12))
                .foregroundStyle(palette.quiet)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.9)
                .frame(height: 36)
            Spacer().frame(height: 13)
            controls(phase, count: count, tone: tone)
                .frame(height: 39)
        }
        .onChange(of: announcement, initial: true) {
            if let announcement { clock.announce(announcement) }
        }
    }

    private func hint(for cue: Timing.Cue?) -> String {
        if cue?.phase == .finished {
            return Copy.text("\(Timing.rounds) 轮都完成了。", "All \(Timing.rounds) rounds complete.")
        }
        if cue?.phase == .prepare {
            return Copy.text("自然呼吸，准备轻轻收缩并上提盆底肌。", "Breathe normally.\nGet ready to gently squeeze and lift.")
        }
        if cue != nil {
            return Copy.text("自然呼吸，臀腿放松。疼痛就停。",
                             "Breathe normally. Relax your legs and glutes.\nStop if it hurts.")
        }
        let ready = Int(Timing.prepareSeconds), squeeze = Int(Timing.squeezeSeconds), rest = Int(Timing.releaseSeconds)
        return Copy.text("准备 \(ready) 秒，跟练 \(Timing.rounds) 轮。收缩 \(squeeze) 秒，放松 \(rest) 秒。",
                         "Get ready for \(ready) seconds, then do \(Timing.rounds) rounds.\nSqueeze for \(squeeze) seconds, relax for \(rest).")
    }

    private func controls(_ phase: Phase?, count: Int, tone: Color) -> some View {
        HStack(spacing: 6) {
            if let phase {
                // Keep End away from Start so a double-click cannot end a new session.
                Button(phase.seconds == 0 ? Copy.text("关闭", "Close") : Copy.text("结束练习", "End session"),
                       action: dismiss)
                    .buttonStyle(CardActionStyle(palette: palette))
                    .keyboardShortcut(.cancelAction)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    ForEach(1...count, id: \.self) { round in
                        Capsule().fill(round <= phase.number ? tone : palette.track)
                            .frame(width: width < 340 ? (count > 5 ? 6 : 9) : 14, height: 5)
                    }
                }
                .accessibilityHidden(true)
                if let label = phase.nextLabel {
                    Spacer(minLength: 0)
                    Button(label, action: next)
                        .buttonStyle(CardActionStyle(palette: palette))
                } else if scheduled && reminder == .pelvicFloor && phase.seconds > 0 {
                    Spacer(minLength: 0)
                    laterButton
                }
            } else {
                if scheduled { laterButton }
                Button(action: start) {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill").font(.system(size: 11))
                        Text(Copy.text("开始跟练", "Start")).font(.system(size: 13, weight: .semibold))
                    }
                    .frame(width: width < 340 ? 102 : 124, height: 39)
                }
                .buttonStyle(CardActionStyle(palette: palette, primary: true))
            }
        }
    }

    private var laterButton: some View {
        Button(Copy.text("5 分钟后", "In 5 min"), action: snooze)
            .buttonStyle(CardActionStyle(palette: palette))
    }
}
