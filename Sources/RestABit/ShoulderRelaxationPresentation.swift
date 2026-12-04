import AppKit
import QuartzCore
import SwiftUI
import RestABitCore

@MainActor
private final class ShoulderPanel: NSPanel {
    var escape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) { escape?() }
}

@MainActor
private final class ShoulderClock: ObservableObject {
    @Published var startedAt: TimeInterval?
}

@MainActor
private final class ShoulderGuideImages {
    private typealias Step = ShoulderRelaxationTiming.Step
    private static let decodeQueue = DispatchQueue(label: "local.restabit.shoulder-guide", qos: .utility)

    private var currentStep: Step?
    private var currentImage: CGImage?
    private var prepared: (step: Step, image: CGImage)?

    func image(for step: ShoulderRelaxationTiming.Step) -> CGImage? {
        if currentStep == step { return currentImage }
        currentStep = step
        if let prepared, prepared.step == step {
            currentImage = prepared.image
        } else {
            currentImage = Self.url(for: step).flatMap { ArtworkBitmap.load($0) }
        }
        prepared = nil

        let steps = Step.allCases
        if let index = steps.firstIndex(of: step), index + 1 < steps.count {
            let following = steps[index + 1]
            if let url = Self.url(for: following) {
                Self.decodeQueue.async { [weak self] in
                    guard let image = ArtworkBitmap.load(url) else { return }
                    DispatchQueue.main.async { [weak self] in
                        guard let self, currentStep == step else { return }
                        prepared = (following, image)
                    }
                }
            }
        }
        return currentImage
    }

    private static func url(for step: Step) -> URL? {
        Bundle.module.url(forResource: step.rawValue, withExtension: "webp", subdirectory: "Assets/ShoulderGuide")
    }

    #if DEBUG
    var hasAllPoses: Bool {
        Step.allCases.allSatisfy { step in
            guard let url = Self.url(for: step), let image = ArtworkBitmap.load(url) else { return false }
            return image.width == 340 && image.height == 340
        }
    }

    func hasDisplayed(_ step: ShoulderRelaxationTiming.Step) -> Bool {
        currentStep == step && currentImage != nil
    }
    #endif
}

@MainActor
final class ShoulderRelaxationPresentation {
    let preview: Bool
    private let panel: ShoulderPanel
    private let hosting: NSHostingView<ShoulderCard>
    private let clock = ShoulderClock()
    private let motion: Bool
    private let restingFrame: CGRect
    private(set) var isClosing = false

    var isRunning: Bool { clock.startedAt != nil && !isClosing }

    init?(screen: NSScreen, motion: Bool, preview: Bool, start: @escaping () -> Void,
          next: @escaping () -> Void, snooze: @escaping () -> Void, dismiss: @escaping () -> Void) {
        let safe = screen.visibleFrame
        guard safe.width >= 322, safe.height >= 310 else { return nil }
        self.preview = preview
        self.motion = motion
        let width = min(374, safe.width - 24)
        let imageSize = min(168, safe.height - 176)
        hosting = NSHostingView(rootView: ShoulderCard(clock: clock, poses: ShoulderGuideImages(), preview: preview,
                                                       start: start, next: next, snooze: snooze, dismiss: dismiss,
                                                       width: width, imageSize: imageSize))
        let height = max(246, ceil(hosting.fittingSize.height))
        let centerY = min(safe.minY + safe.height * 0.58, safe.maxY - height / 2 - 22)
        restingFrame = CGRect(x: safe.midX - width / 2, y: centerY - height / 2, width: width, height: height)
        panel = ShoulderPanel(contentRect: restingFrame, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        configure(panel, level: NudgePresentation.level)
        panel.title = Reminder.shoulders.name
        panel.escape = dismiss
        panel.contentView = hosting
        panel.hasShadow = true
    }

    func show() {
        if motion {
            panel.alphaValue = 0
            panel.setFrame(restingFrame.offsetBy(dx: 0, dy: 10), display: false)
        }
        panel.orderFrontRegardless()
        guard motion else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(restingFrame, display: true)
            panel.animator().alphaValue = 1
        }
    }

    func refreshCopy() {
        panel.title = Reminder.shoulders.name
        let updated = hosting.rootView
        hosting.rootView = updated
    }

    func start(at uptime: TimeInterval) { clock.startedAt = uptime }

    func advanceStep(at uptime: TimeInterval) -> TimeInterval? {
        guard let startedAt = clock.startedAt,
              let next = ShoulderRelaxationTiming.nextStepStart(at: uptime - startedAt) else { return nil }
        clock.startedAt = uptime - next
        return ShoulderRelaxationTiming.duration - next
    }

    func close(animated: Bool, finished: @escaping @MainActor () -> Void) {
        if animated && isClosing { return }
        isClosing = true
        panel.ignoresMouseEvents = true
        guard animated, motion else {
            panel.close()
            finished()
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(restingFrame.offsetBy(dx: 0, dy: 8), display: true)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak panel] in
            MainActor.assumeIsolated {
                panel?.close()
                finished()
            }
        }
    }

    #if DEBUG
    var debugPlacement: (CGRect, Bool) { (restingFrame, panel.isKeyWindow) }
    var debugHasAllPoses: Bool { hosting.rootView.poses.hasAllPoses }

    func debugHasDisplayedPose(_ step: ShoulderRelaxationTiming.Step) -> Bool {
        hosting.rootView.poses.hasDisplayed(step)
    }

    func debugStep(at uptime: TimeInterval) -> ShoulderRelaxationTiming.Step? {
        clock.startedAt.map { ShoulderRelaxationTiming.cue(at: uptime - $0).step }
    }

    func capture(to file: URL) -> Bool {
        panel.isVisible && ProbeCapture.view(hosting, to: file)
    }
    #endif
}

@MainActor
private struct ShoulderCard: View {
    @ObservedObject var clock: ShoulderClock
    @Environment(\.colorScheme) private var colorScheme
    let poses: ShoulderGuideImages
    let preview: Bool
    let start: () -> Void
    let next: () -> Void
    let snooze: () -> Void
    let dismiss: () -> Void
    let width: CGFloat
    let imageSize: CGFloat

    private var palette: Palette { Palette(dark: colorScheme == .dark) }

    var body: some View {
        Group {
            if let startedAt = clock.startedAt {
                let startDate = Date(timeIntervalSinceNow: startedAt - ProcessInfo.processInfo.systemUptime)
                TimelineView(.periodic(from: startDate, by: 1)) { _ in
                    content(elapsed: ProcessInfo.processInfo.systemUptime - startedAt)
                }
            } else {
                content(elapsed: nil)
            }
        }
        .frame(width: width)
        .background(palette.paper, in: RoundedRectangle(cornerRadius: 23))
        .overlay {
            RoundedRectangle(cornerRadius: 23).strokeBorder(palette.hairline, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private func content(elapsed: TimeInterval?) -> some View {
        let cue = ShoulderRelaxationTiming.cue(at: elapsed ?? 0)
        let running = elapsed != nil
        let count = ShoulderRelaxationTiming.stepCount
        let secondSide = cue.step.alternatesSides && cue.remaining <= ShoulderRelaxationTiming.stepSeconds
        let seconds = cue.step.alternatesSides && !secondSide
            ? cue.remaining - ShoulderRelaxationTiming.stepSeconds : cue.remaining
        let remaining = Int(ceil(seconds))
        let total = Int(ShoulderRelaxationTiming.duration)
        return VStack(spacing: 0) {
            HStack {
                Label(Reminder.shoulders.name, systemImage: Reminder.shoulders.icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.quiet)
                Spacer(minLength: 10)
                if running {
                    Text("\(cue.number)/\(count)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(palette.quiet)
                        .accessibilityLabel(Copy.text("第 \(cue.number) 个动作，共 \(count) 个",
                                                      "Move \(cue.number) of \(count)"))
                }
                Text(running ? Copy.text("\(remaining) 秒", "\(remaining) s")
                     : Copy.text("\(total / 60) 分 \(total % 60) 秒", "\(total / 60)m \(total % 60)s"))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.quiet)
                    .accessibilityHidden(running)
            }

            Group {
                if let pose = poses.image(for: cue.step) {
                    Image(decorative: pose, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .overlay {
                            ShoulderGuideArrows(step: cue.step)
                                .stroke(Palette(dark: false).accent, style: StrokeStyle(
                                    lineWidth: 1.9, lineCap: .round, lineJoin: .round
                                ))
                        }
                        .scaleEffect(x: secondSide ? -1 : 1, y: 1)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .transaction { $0.animation = nil }
                }
            }
            .frame(width: imageSize, height: imageSize)
            .padding(.vertical, 8)
            .accessibilityHidden(true)

            VStack(spacing: 4) {
                Text(running ? cue.step.title : Reminder.shoulders.nudge)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(running ? cue.step.detail : Copy.text("跟着狐狸做八个动作，动到舒服就好。",
                                                            "Follow the fox through eight moves at a comfortable pace."))
                    .font(.subheadline)
                    .foregroundStyle(palette.quiet)
                if running && cue.step.alternatesSides {
                    Text(secondSide ? Copy.text("换另一侧", "Switch sides") : Copy.text("先做一侧", "Start on one side"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accent)
                }
            }
            .multilineTextAlignment(.center)
            .frame(minHeight: 76, alignment: .top)

            HStack(spacing: 12) {
                if running {
                    Text(Copy.text("疼或晕就停", "Stop if it hurts or you feel dizzy"))
                        .font(.caption)
                        .foregroundStyle(palette.quiet)
                    Spacer(minLength: 4)
                    Button(Copy.text("结束", "End"), action: dismiss)
                        .buttonStyle(CardActionStyle(palette: palette, emphasis: cue.number == count))
                        .keyboardShortcut(.cancelAction)
                    if cue.number < count {
                        Button(Copy.text("下一步", "Next"), action: next)
                            .buttonStyle(CardActionStyle(palette: palette, emphasis: true))
                    }
                } else {
                    if !preview {
                        Button(Copy.text("跳过", "Skip"), action: dismiss)
                            .buttonStyle(CardActionStyle(palette: palette, emphasis: false))
                        Spacer(minLength: 4)
                        Button(Copy.text("稍后", "Later"), action: snooze)
                            .buttonStyle(CardActionStyle(palette: palette, emphasis: false))
                    } else {
                        Spacer(minLength: 4)
                        Button(Copy.text("关闭", "Close"), action: dismiss)
                            .buttonStyle(CardActionStyle(palette: palette, emphasis: false))
                    }
                    Button(Copy.text("开始", "Start"), action: start)
                        .buttonStyle(CardActionStyle(palette: palette, emphasis: true))
                }
            }
            .controlSize(.regular)
            .padding(.top, 8)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
}

private extension ShoulderRelaxationTiming.Step {
    var title: String {
        switch self {
        case .warmup: Copy.text("脊柱热身", "Overhead warm-up")
        case .elbowCircles: Copy.text("手肘画圈", "Elbow circles")
        case .sideBend: Copy.text("颈部侧弯", "Side neck tilt")
        case .neckFlexion: Copy.text("颈部前屈", "Gentle chin dip")
        case .neckExtension: Copy.text("颈部后仰", "Gentle upward look")
        case .cowFace: Copy.text("简化牛面式", "Easy behind-the-back reach")
        case .elbowPulldown: Copy.text("动态夹肘", "Elbow pull-down")
        case .elbowOpenClose: Copy.text("手肘开合", "Open and close your elbows")
        }
    }

    var detail: String {
        switch self {
        case .warmup:
            Copy.text("坐直，双臂从前方举到舒服的高度，再慢慢放下。",
                      "Sit tall. Raise both arms forward and up as far as comfortable, then lower.")
        case .elbowCircles:
            Copy.text("双手轻搭肩上。手肘慢慢画小圈，肩膀放松。",
                      "Rest your hands on your shoulders. Draw slow, small circles with your elbows.")
        case .sideBend:
            Copy.text("脸朝前，耳朵轻轻靠向一侧肩。手可轻搭头顶，别拉。",
                      "Face forward and tip one ear toward your shoulder. Let your hand rest lightly.")
        case .neckFlexion:
            Copy.text("肩膀放松，微收下巴向下看，再慢慢回正。",
                      "Relax your shoulders. Dip your chin slightly, then slowly come back to center.")
        case .neckExtension:
            Copy.text("视线稍往斜上方抬，下巴轻轻抬起，再回正。",
                      "Look slightly up, raising your chin gently, then return to center.")
        case .cowFace:
            Copy.text("一手从肩上绕到背后，另一手从腰后往上。够到舒服就好。",
                      "Reach one hand down from above and one up from your waist. Keep the reach easy.")
        case .elbowPulldown:
            Copy.text("从上方弯肘往下拉，手肘朝肋骨靠一点，再举回。",
                      "Pull down from overhead, bending your elbows toward your ribs, then raise your arms again.")
        case .elbowOpenClose:
            Copy.text("前臂朝上，手肘向前靠近，再慢慢向两侧打开。",
                      "Keep your forearms upright. Bring your elbows toward each other, then open them.")
        }
    }
}
