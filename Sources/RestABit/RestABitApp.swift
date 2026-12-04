import AppKit
import SwiftUI
import OSLog
import RestABitCore

@main
enum RestABitApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
        withExtendedLifetime(delegate) {}
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private enum Block: Hashable { case sleep, displaySleep, lock, inactiveSession }

    let log = Logger(subsystem: "local.restabit.app", category: "reminder")
    let preferences: Preferences
    private let loginAtStartup = LoginAtStartup()
    let headphoneMonitor: HeadphoneMotionMonitor
    private let foregroundProtection = ForegroundProtection()
    var schedule: ReminderSchedule
    private(set) var art: FoxArt?
    private(set) var item: NSStatusItem?
    private(set) var statusMenuIsOpen = false
    private(set) var statusFillStep: Int?
    let menu = NSMenu()
    private(set) var aboutWindow: NSWindow?
    private(set) var settings: NSWindow?
    private var settingsFrame: CGRect?
    private var blocks: Set<Block> = []
    var nextPresentation: Double = 0
    var previousEdge: EntranceOrigin?
    var previousEdgeMotion: EdgeMotion?
    private var previousBlinkMotion: BlinkMotion?
    private var previousPelvicMotion: PelvicPracticeMotion?
    var previousRestScene: RestScene?
    var random = SeededRandom(seed: UInt64.random(in: .min ... .max))
    private(set) var nudge: NudgePresentation?
    private(set) var blink: BlinkPresentation?
    private(set) var headphoneNudge: BlinkPresentation?
    private(set) var pelvicPractice: PelvicPracticePresentation?
    private(set) var shoulderPractice: ShoulderRelaxationPresentation?
    private var retreat: NudgePresentation?
    private(set) var rest: RestPresentation?
    private(set) var fadingRest: RestPresentation?
    private let deadline = PresentationDeadline()
    private let headphoneDeadline = PresentationDeadline()
    private var pendingCommit: (batch: ReminderBatch, eyeBreakDuration: TimeInterval)?
    private var testing = false
    #if DEBUG
    var probeFixturePID: pid_t?
    #endif

    override init() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        testing = arguments.contains("--ui-probe") || arguments.contains("--memory-probe")
        #endif
        let preferences = Preferences(defaults: testing ? nil : .standard)
        self.preferences = preferences
        headphoneMonitor = HeadphoneMotionMonitor(preferences: preferences)
        schedule = ReminderSchedule(rules: preferences.rules)
        super.init()
    }

    var now: Double { ProcessInfo.processInfo.systemUptime }
    private var inputIdleTime: TimeInterval {
        #if DEBUG
        if testing { return 0 }
        #endif
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                        eventType: CGEventType(rawValue: UInt32.max)!)
    }
    var workspace: NSWorkspace { .shared }
    private var reducedMotion: Bool { workspace.accessibilityDisplayShouldReduceMotion }
    private var presentationAvailable: Bool {
        nudge == nil && blink == nil && pelvicPractice == nil && shoulderPractice == nil
            && rest == nil && retreat == nil && fadingRest == nil && blocks.isEmpty
    }
    private var isExcluded: Bool {
        foregroundProtection.isExcluded(workspace.frontmostApplication, exclusions: preferences.excluded)
    }

    func pauseReason(for application: NSRunningApplication? = nil,
                             refresh: Bool = false) -> ForegroundProtection.Reason? {
        foregroundProtection.reason(for: application ?? workspace.frontmostApplication,
                                    exclusions: preferences.excluded,
                                    pauseForFullScreen: preferences.pauseForFullScreen, now: now, refresh: refresh)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Copy.language = preferences.language
        art = FoxArt()
        if art == nil { log.error("Required fox artwork could not load") }
        preferences.changed = { [weak self] in self?.applyPreferences() }
        headphoneMonitor.signalLost = { [weak self] in self?.dismissHeadphoneNudge() }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.menu = menu
        menu.delegate = self
        self.item = item
        updateStatusLabel()
        menuNeedsUpdate(menu)
        registerSystemEvents()

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.18
        RunLoop.main.add(timer, forMode: .common)
        tick()

        #if DEBUG
        if let probe = MemoryProbe.configuration {
            runMemoryProbe(probe.output, cycles: probe.cycles)
        } else if testing {
            runProbe()
        }
        #endif
    }

    func tick(activatedApplication: NSRunningApplication? = nil) {
        guard blocks.isEmpty else { return }
        let idle = inputIdleTime
        let time = now
        let reason = pauseReason(for: activatedApplication)
        let practicing = pelvicPractice?.isRunning == true || shoulderPractice?.isRunning == true
        schedule.advance(to: time, idle: idle, excluded: reason != nil, resting: rest != nil || practicing)
        let scheduledNudge = nudge.map { !$0.preview && !$0.demo } ?? false
        // The two-minute guide is an active break even when there is no keyboard or mouse input.
        let scheduledShoulderToCancel = shoulderPractice.map { !$0.preview && (reason != nil || !$0.isRunning) } ?? false
        if (reason != nil || idle >= ReminderSchedule.idlePauseAfter),
           scheduledNudge || blink?.preview == false || pelvicPractice?.preview == false || scheduledShoulderToCancel {
            cancelPresentation(cooldown: 0)
        }
        let clockSuspended = reason != nil || schedule.pausedUntil != nil ||
            idle >= ReminderSchedule.idlePauseAfter || (rest != nil && pendingCommit == nil) || practicing
        updateStatusIcon(at: time, suspended: clockSuspended)
        updateStatusHover(at: time, suspended: clockSuspended)
        // A verified live stream can stay active while the user reads without keyboard input.
        let atDesk = reason == nil && schedule.pausedUntil == nil && rest == nil
            && pelvicPractice == nil && shoulderPractice == nil
        headphoneMonitor.configure(enabled: preferences.headphoneMovementReminders && !testing, availableAtDesk: atDesk)
        guard reason == nil, presentationAvailable, time >= nextPresentation else { return }
        let allowsHeadphoneCue = atDesk && headphoneNudge == nil
            && (settings?.isKeyWindow != true || headphoneMonitor.isTestingCue)
        let presentation = schedule.nextPresentation(
            now: time, idle: idle, allowsHeadphoneCue: allowsHeadphoneCue,
            headphoneCueIsDue: headphoneMonitor.shouldRemind(at: time, minutes: preferences.headphoneMovementMinutes)
        )
        switch presentation {
        case .scheduled(let batch):
            show(batch: batch)
        case .headphoneMovement:
            if showHeadphoneNudge() { headphoneMonitor.markReminded(at: time) }
        case nil:
            break
        }
    }

    private func updateStatusLabel() {
        item?.button?.setAccessibilityLabel(Copy.name)
        updateStatusIcon(at: now, suspended: true, force: true)
    }

    func updateStatusHover(at time: TimeInterval, suspended: Bool) {
        guard !statusMenuIsOpen, blocks.isEmpty, let button = item?.button else { return }
        let title = statusHoverTitle(at: time, suspended: suspended)
        // Keep AppKit's tooltip registration intact while the text is the same.
        if button.toolTip != title { button.toolTip = title }
    }

    private func statusHoverTitle(at time: TimeInterval, suspended: Bool) -> String {
        if rest != nil || pelvicPractice?.isRunning == true || shoulderPractice?.isRunning == true {
            return Copy.text("休息中", "On a break")
        }
        if suspended {
            return Copy.text("提醒已暂停", "Reminders paused")
        }
        guard let (reminder, remaining) = schedule.nextScreenBreak(now: time) else {
            return Copy.text("休息提醒已关闭", "Break reminders off")
        }
        let action = reminder == .stand ? "站起来" : "远眺"
        let actionEnglish = reminder == .stand ? "Stand up" : "Look away"
        let delay = schedule.presentationDelay(for: remaining, now: time, notBefore: nextPresentation)
        if delay == 0 { return Copy.text("该\(action)啦", "\(actionEnglish) now") }
        let countdown = reminderCountdown(delay)
        return Copy.text("\(countdown)后\(action)", "\(actionEnglish) in \(countdown)")
    }

    private func reminderCountdown(_ delay: TimeInterval) -> String {
        if delay == 0 { return Copy.text("现在", "Now") }
        if delay < 60 {
            let seconds = Int(ceil(delay))
            return Copy.text("\(seconds) 秒", "\(seconds) sec")
        }
        let minutes = Int(ceil(delay / 60))
        return Copy.text("\(minutes) 分钟", "\(minutes) min")
    }

    func updateStatusIcon(at time: TimeInterval, suspended: Bool, force: Bool = false) {
        guard let button = item?.button else { return }
        let step: Int?
        if preferences.showMenuBarProgress, let progress = schedule.nextScreenBreakProgress(now: time, notBefore: nextPresentation) {
            let showingNudge = nudge.map { !$0.preview && !$0.demo && $0.batch.main.usesEdgeEntrance } ?? false
            let showingRest = rest != nil && pendingCommit != nil
            let fill = showingNudge || showingRest ? 1 : progress
            let current = Int((fill * Double(StatusIcon.fillSteps)).rounded(.down))
            step = suspended ? statusFillStep ?? current : current
        } else {
            step = nil
        }
        guard force || statusFillStep != step || button.image == nil else { return }
        statusFillStep = step
        let fill = step.map { CGFloat($0) / CGFloat(StatusIcon.fillSteps) }
        button.image = StatusIcon.image(accessibilityLabel: Copy.name, fill: fill)
    }

    private func applyPreferences() {
        if Copy.language != preferences.language {
            Copy.language = preferences.language
            updateStatusLabel()
            settings?.title = Copy.settingsTitle
            if let aboutWindow, let host = aboutWindow.contentView as? NSHostingView<AboutView> {
                aboutWindow.title = AboutView.title
                host.rootView = AboutView(chinese: Copy.chinese)
                aboutWindow.setContentSize(host.fittingSize)
            }
            nudge?.refreshCopy()
            blink?.refreshCopy()
            headphoneNudge?.refreshCopy()
            pelvicPractice?.refreshCopy()
            shoulderPractice?.refreshCopy()
            menuNeedsUpdate(menu)
        }
        let affectedNudge = nudge.flatMap { presentation in
            presentation.preview || presentation.demo ? nil : presentation.batch.included
        }?.contains { schedule.rules[$0] != preferences.rules[$0] } ?? false
        let affectedBlink = blink?.preview == false && schedule.rules[.blink] != preferences.rules[.blink]
        let affectedPractice = pelvicPractice?.preview == false &&
            schedule.rules[.pelvicFloor] != preferences.rules[.pelvicFloor]
        let affectedShoulders = shoulderPractice?.preview == false &&
            schedule.rules[.shoulders] != preferences.rules[.shoulders]
        for (kind, rule) in preferences.rules { schedule.update(rule, for: kind) }
        if affectedNudge || affectedBlink || affectedPractice || affectedShoulders {
            cancelPresentation()
        }
        tick()
    }

    @discardableResult
    func show(batch: ReminderBatch, preview: Bool = false, forcedEdge: EntranceOrigin? = nil,
                      demo: Bool = false, dismissOnly: Bool = false,
                      preferredScreen: NSScreen? = nil, samplePointer: CGPoint? = nil) -> Bool {
        guard presentationAvailable, preview || demo || pauseReason(refresh: true) == nil else { return false }
        let pointer = samplePointer ?? NSEvent.mouseLocation
        guard let screen = preferredScreen ?? NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return false }
        dismissHeadphoneNudge()
        if batch.main == .pelvicFloor { return showPelvicPractice(on: screen, preview: preview || demo) }
        if batch.main == .shoulders { return showShoulderRelaxation(on: screen, preview: preview || demo) }
        if batch.main == .blink {
            let style = nextVariant(preference: preferences.blinkMotion, rotating: .rotate,
                                    choices: BlinkMotion.variants, previous: previousBlinkMotion)
            previousBlinkMotion = style
            let presentation = BlinkPresentation(screen: screen, art: art, motion: !reducedMotion,
                                                 style: style, preview: preview || demo)
            blink = presentation
            presentation.show()
            if !preview && !demo { schedule.finish(batch) }
            deadline.schedule(.blink, after: Reminder.blink.presentationSeconds) { [weak self] in self?.dismissBlink() }
            return true
        }

        let safe = screen.visibleFrame
        let motion = !reducedMotion && !dismissOnly && batch.main.usesEdgeEntrance && art != nil
        let landing = motion ? Landing.choose(in: safe, pointer: pointer, previous: previousEdge,
                                              force: forcedEdge, using: &random) : nil
        let water = batch.main == .water && art != nil
            ? WaterScene(in: safe, pointer: pointer, backingScale: screen.backingScaleFactor) : nil
        let centerCard = (batch.main.usesEdgeEntrance || batch.main == .water)
            ? Landing.callout(near: CGPoint(x: safe.midX, y: safe.midY), in: safe,
                              pointer: pointer, preferred: .left, compact: batch.main == .water)?.frame
            : nil
        guard let frame = landing?.card ?? water?.callout.frame ?? centerCard ?? Landing.fallback(in: safe, pointer: pointer, compact: batch.main == .water) else {
            nextPresentation = now + 30
            return false
        }
        let style = nextVariant(preference: preferences.edgeMotion, rotating: .rotate,
                                choices: EdgeMotion.variants, previous: previousEdgeMotion)
        if let landing {
            previousEdge = landing.origin
            previousEdgeMotion = style
        }
        let presentation = NudgePresentation(batch: batch, screen: screen, cardFrame: frame, landing: landing, water: water,
                                             art: art, preview: preview, demo: demo, dismissOnly: dismissOnly, style: style,
                                             motion: !reducedMotion,
                                             confirm: { [weak self] in self?.confirmNudge() },
                                             postpone: { [weak self] in self?.snoozeNudge() })
        nudge = presentation
        if !preview && !demo && !dismissOnly {
            schedule.notePresentation(batch.main, now: now)
        }
        presentation.showEntrance()
        log.info("Heads-up shown, edge: \(landing?.origin.rawValue ?? "card", privacy: .public)")
        if presentation.entranceDuration > 0 {
            deadline.schedule(.nudge, after: presentation.entranceDuration) { [weak self, weak presentation] in
                guard let self, let presentation, nudge === presentation else { return }
                reveal(presentation)
            }
        } else {
            reveal(presentation)
        }
        return true
    }

    private func nextVariant<T: Equatable>(preference: T, rotating: T, choices: [T], previous: T?) -> T {
        guard preference == rotating else { return preference }
        if let previous, let index = choices.firstIndex(of: previous) {
            return choices[(index + 1) % choices.count]
        }
        return choices.randomElement(using: &random) ?? preference
    }

    func reveal(_ presentation: NudgePresentation) {
        if !presentation.preview, !presentation.demo, pauseReason(refresh: true) != nil {
            cancelPresentation(cooldown: 0)
            return
        }
        presentation.showCard(animated: !reducedMotion && presentation.entranceDuration > 0)
        let seconds: Double = presentation.preview ? 6 : (presentation.batch.main == .water ? 12 : 10)
        deadline.schedule(.nudge, after: seconds) { [weak self, weak presentation] in
            guard let self, let presentation, nudge === presentation else { return }
            if !presentation.preview, !presentation.demo, pauseReason(refresh: true) != nil {
                cancelPresentation(cooldown: 0)
                return
            }
            if !presentation.preview, !presentation.dismissOnly, presentation.batch.main != .water,
               preferences.autoStart || presentation.demo,
               !isExcluded, presentation.frontmostPID == workspace.frontmostApplication?.processIdentifier {
                confirmNudge()
            } else {
                if !presentation.preview && !presentation.demo {
                    schedule.finish(ReminderBatch(main: presentation.batch.main))
                }
                dismissNudge(animated: true)
            }
        }
    }

    @objc private func confirmNudge() {
        guard let nudge else { return }
        if !nudge.preview, !nudge.demo, pauseReason(refresh: true) != nil {
            cancelPresentation(cooldown: 0)
            return
        }
        let batch = nudge.batch
        if nudge.preview || nudge.dismissOnly || batch.main == .water {
            if !nudge.preview && !nudge.demo { schedule.finish(ReminderBatch(main: batch.main)) }
            dismissNudge(animated: true)
        } else {
            let screen = nudge.screen
            dismissNudge(animated: false)
            beginRest(batch: batch, screen: screen, recordReminder: !nudge.demo)
        }
    }

    @objc private func snoozeNudge() {
        guard let nudge, !nudge.preview, !nudge.dismissOnly, nudge.batch.main != .water else { return }
        if !nudge.demo { schedule.snooze(nudge.batch, now: now) }
        dismissNudge(animated: true)
        updateStatusIcon(at: now, suspended: false)
    }

    func dismissNudge(animated: Bool) {
        guard let presented = nudge else { return }
        deadline.cancel(.nudge)
        nudge = nil
        if !presented.preview && !presented.demo { leaveReminderGap(after: now) }
        if animated && !reducedMotion {
            retreat = presented
            presented.retreat { [weak self, weak presented] in
                guard let self, retreat === presented else { return }
                retreat = nil
            }
        } else {
            presented.close()
        }
    }

    func dismissBlink() {
        guard let blink else { return }
        self.blink = nil
        deadline.cancel(.blink)
        blink.close()
        if !blink.preview { leaveReminderGap(after: now) }
    }

    @discardableResult
    func showHeadphoneNudge() -> Bool {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        else { return false }
        let presentation = BlinkPresentation(screen: screen, art: art, motion: !reducedMotion,
                                             style: .hop, preview: false, cue: .movement)
        headphoneNudge = presentation
        presentation.show()
        headphoneDeadline.schedule(.blink, after: BlinkPresentation.Cue.movement.duration) { [weak self] in
            self?.dismissHeadphoneNudge()
        }
        return true
    }

    func dismissHeadphoneNudge() {
        guard let headphoneNudge else { return }
        self.headphoneNudge = nil
        headphoneDeadline.cancel(.blink)
        headphoneNudge.close()
    }

    private func showPelvicPractice(on screen: NSScreen, preview: Bool) -> Bool {
        let styles = PelvicPracticeMotion.allCases.filter { $0 != previousPelvicMotion }
        let style = styles.randomElement(using: &random) ?? .sitting
        guard let practice = PelvicPracticePresentation(screen: screen, art: art, style: style, motion: !reducedMotion,
                                                        preview: preview, start: { [weak self] in self?.startPelvicPractice() },
                                                        dismiss: { [weak self] in self?.dismissPelvicPractice() })
        else { return false }
        previousPelvicMotion = style
        pelvicPractice = practice
        practice.show()
        if !preview {
            schedule.notePresentation(.pelvicFloor, now: now)
            schedule.finish(ReminderBatch(main: .pelvicFloor))
            deadline.schedule(.practice, after: Reminder.pelvicFloor.presentationSeconds) { [weak self] in
                self?.dismissPelvicPractice()
            }
        }
        return true
    }

    func startPelvicPractice() {
        guard let practice = pelvicPractice, !practice.isRunning else { return }
        guard practice.preview || pauseReason(refresh: true) == nil else {
            dismissPelvicPractice()
            return
        }
        let time = now
        schedule.advance(to: time, idle: inputIdleTime, excluded: false, resting: true)
        practice.start(at: time)
        deadline.schedule(.practice, after: PelvicPracticeTiming.duration + 2.5) { [weak self] in
            self?.dismissPelvicPractice()
        }
    }

    func dismissPelvicPractice() {
        guard let practice = pelvicPractice else { return }
        pelvicPractice = nil
        deadline.cancel(.practice)
        let time = now
        if practice.isRunning {
            schedule.advance(to: time, idle: inputIdleTime, excluded: pauseReason() != nil, resting: false)
        }
        if !practice.preview || practice.isRunning { leaveReminderGap(after: time) }
        practice.close()
    }

    private func showShoulderRelaxation(on screen: NSScreen, preview: Bool) -> Bool {
        guard let practice = ShoulderRelaxationPresentation(
            screen: screen, motion: !reducedMotion, preview: preview,
            start: { [weak self] in self?.startShoulders() },
            next: { [weak self] in self?.advanceShoulders() },
            snooze: { [weak self] in self?.answerShoulders(snooze: true) },
            dismiss: { [weak self] in self?.answerShoulders() }
        ) else { return false }
        shoulderPractice = practice
        practice.show()
        if !preview {
            schedule.notePresentation(.shoulders, now: now)
            deadline.schedule(.shoulders, after: Reminder.shoulders.presentationSeconds) { [weak self] in
                self?.answerShoulders()
            }
        }
        return true
    }

    func startShoulders() {
        guard let practice = shoulderPractice, !practice.isRunning, !practice.isClosing else { return }
        guard practice.preview || pauseReason(refresh: true) == nil else {
            dismissShoulders(animated: false)
            return
        }
        let time = now
        schedule.advance(to: time, idle: inputIdleTime, excluded: false, resting: true)
        practice.start(at: time)
        scheduleShouldersEnd(after: ShoulderRelaxationTiming.duration)
    }

    func advanceShoulders() {
        guard let practice = shoulderPractice, practice.isRunning,
              let remaining = practice.advanceStep(at: now) else { return }
        scheduleShouldersEnd(after: remaining)
    }

    private func scheduleShouldersEnd(after remaining: TimeInterval) {
        deadline.schedule(.shoulders, after: remaining) { [weak self] in
            self?.answerShoulders()
        }
    }

    func answerShoulders(snooze: Bool = false) {
        guard let practice = shoulderPractice, !practice.isClosing else { return }
        if !practice.preview {
            let batch = ReminderBatch(main: .shoulders)
            if snooze { schedule.snooze(batch, now: now) }
            else if practice.isRunning { schedule.completeShoulderBreak(now: now) }
            else { schedule.finish(batch) }
        }
        dismissShoulders(animated: true)
    }

    func dismissShoulders(animated: Bool) {
        guard let practice = shoulderPractice else { return }
        deadline.cancel(.shoulders)
        let time = now
        if practice.isRunning {
            schedule.advance(to: time, idle: inputIdleTime, excluded: pauseReason() != nil, resting: false)
        }
        if !practice.preview || practice.isRunning { leaveReminderGap(after: time) }
        practice.close(animated: animated) { [weak self, weak practice] in
            guard let self, let practice, shoulderPractice === practice else { return }
            shoulderPractice = nil
        }
    }

    @objc func takeBreak() {
        if let nudge, !nudge.preview, !nudge.dismissOnly, nudge.batch.main != .water {
            confirmNudge()
            return
        }
        if let nudge, nudge.dismissOnly, nudge.batch.main != .water, !nudge.preview, !nudge.demo {
            schedule.finish(ReminderBatch(main: nudge.batch.main))
        }
        dismissPelvicPractice()
        dismissShoulders(animated: false)
        dismissBlink()
        dismissNudge(animated: false)
        retreat?.close()
        retreat = nil
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        beginRest(batch: ReminderBatch(main: .look), screen: screen)
    }

    func beginRest(batch: ReminderBatch, screen: NSScreen, duration override: Double? = nil,
                           recordReminder: Bool = true) {
        guard rest == nil, fadingRest == nil, blocks.isEmpty, !isExcluded else { return }
        dismissHeadphoneNudge()
        let duration = override ?? Double(preferences.breakSeconds(for: batch.main))
        let restBatch = schedule.screenBreak(starting: batch.main)
        let scene = nextVariant(preference: preferences.restScene, rotating: .rotate,
                                choices: RestScene.variants, previous: previousRestScene)
        previousRestScene = scene
        let presentation = RestPresentation(batch: restBatch, screen: screen, art: art, duration: duration,
                                            scene: scene, motion: !reducedMotion) { [weak self] dismissal in
            guard let self, let rest else { return }
            switch dismissal {
            case .requested:
                endRest(animated: false)
            case .focusLost:
                if rest.timing.remaining(at: now) == 0 {
                    endRest(animated: false)
                } else {
                    cancelPresentation()
                }
            }
        }
        rest = presentation
        pendingCommit = recordReminder ? (restBatch, Double(preferences.breakSeconds(for: .look))) : nil
        let time = now
        schedule.advance(to: time, idle: inputIdleTime, excluded: false, resting: true)
        updateStatusIcon(at: time, suspended: !recordReminder)
        presentation.show()
        let endsAt = presentation.timing.endsAt
        deadline.schedule(.rest, after: 0.10) { [weak self, weak presentation] in
            guard let self, let presentation, rest === presentation else { return }
            guard presentation.hasKeyboard else {
                log.error("Break window did not receive keyboard focus")
                endRest(animated: false, countBreak: false)
                nextPresentation = now + 30
                show(batch: batch, demo: !recordReminder, dismissOnly: true, preferredScreen: screen)
                return
            }
            log.info("Break window became key")
            deadline.schedule(.rest, after: max(0, endsAt - now)) { [weak self] in
                self?.endRest(animated: true)
            }
        }
    }

    @objc private func closeRest() { endRest(animated: false) }

    func endRest(animated: Bool, countBreak: Bool = true) {
        guard let presented = rest else { return }
        let time = now
        rest = nil
        deadline.cancel(.rest)
        schedule.advance(to: time, idle: inputIdleTime, excluded: isExcluded, resting: false)
        if countBreak, let pendingCommit {
            let elapsed = presented.timing.duration - presented.timing.remaining(at: time)
            schedule.completeScreenBreak(pendingCommit.batch, elapsed: elapsed,
                                         eyeBreakDuration: pendingCommit.eyeBreakDuration, now: time)
            leaveReminderGap(after: time)
        }
        pendingCommit = nil
        updateStatusIcon(at: time, suspended: !countBreak || schedule.pausedUntil != nil)
        if animated {
            fadingRest = presented
            presented.close(animated: true) { [weak self, weak presented] in
                guard let self, fadingRest === presented else { return }
                fadingRest = nil
            }
        } else {
            presented.close(animated: false)
        }
        log.info("Break window dismissed")
    }

    private func leaveReminderGap(after time: TimeInterval) {
        nextPresentation = max(nextPresentation, time + 6)
    }

    func cancelPresentation(cooldown: Double = 30) {
        if nudge != nil { dismissNudge(animated: false) }
        dismissHeadphoneNudge()
        dismissBlink()
        dismissPelvicPractice()
        dismissShoulders(animated: false)
        retreat?.close()
        retreat = nil
        endRest(animated: false, countBreak: false)
        fadingRest?.close(animated: false)
        fadingRest = nil
        nextPresentation = now + cooldown
    }

    @objc func pause() {
        schedule.setPause(until: now + 30 * 60)
        cancelPresentation(cooldown: 0)
        tick()
    }

    @objc private func resume() {
        schedule.setPause(until: nil)
        nextPresentation = now
        tick()
    }

    @objc private func preview() { show(batch: ReminderBatch(main: .look), preview: true) }

    @objc private func previewBlink() { show(batch: ReminderBatch(main: .blink), preview: true) }

    @objc private func previewWater() { show(batch: ReminderBatch(main: .water), preview: true) }

    @objc func previewPelvicPractice() {
        show(batch: ReminderBatch(main: .pelvicFloor), preview: true)
    }

    @objc private func previewRest() {
        guard presentationAvailable,
              let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        else { return }
        beginRest(batch: ReminderBatch(main: .look), screen: screen, recordReminder: false)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func openAbout() {
        if aboutWindow == nil {
            let host = NSHostingView(rootView: AboutView(chinese: Copy.chinese))
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = AboutView.title
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = host
            window.center()
            aboutWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        aboutWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func openSettings() {
        loginAtStartup.refresh()
        if settings == nil {
            let screenHeight = NSScreen.main?.visibleFrame.height ?? 820
            let height = max(425, min(790, screenHeight - 42))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 510, height: height),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = Copy.settingsTitle
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = NSHostingView(rootView: SettingsView(
                preferences: preferences, loginAtStartup: loginAtStartup,
                headphoneMonitor: headphoneMonitor,
                runningApps: { [weak self] in self?.runningExcludedAppCandidates() ?? [] },
                addRunningApp: { [weak self] in self?.applyExcludedApp($0) },
                chooseApp: { [weak self] in self?.addExcludedApp() },
                previewShoulders: { [weak self, weak window] in
                    self?.show(batch: ReminderBatch(main: .shoulders), preview: true, preferredScreen: window?.screen)
                }
            ))
            if let settingsFrame, NSScreen.screens.contains(where: { $0.visibleFrame.intersects(settingsFrame) }) {
                window.setFrame(settingsFrame, display: false)
            } else {
                window.center()
            }
            settings = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === aboutWindow { aboutWindow = nil }
        guard window === settings else { return }
        settingsFrame = window.frame
        settings = nil
    }

    private func addExcludedApp() {
        guard let settings, settings.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.applicationBundle]
        panel.prompt = Copy.text("添加", "Add")
        panel.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
        panel.beginSheetModal(for: settings) { [weak self] result in
            guard result == .OK, let url = panel.url else { return }
            self?.addExcludedAppAfterSheet(url)
        }
    }

    func addExcludedAppAfterSheet(_ url: URL) {
        // Deliver the change after AppKit finishes updating the sheet and its parent.
        DispatchQueue.main.async { [weak self] in self?.applyExcludedApp(url) }
    }

    func runningExcludedAppCandidates() -> [ExcludedApp] {
        #if DEBUG
        if testing {
            let fixture = probeFixturePID.flatMap { NSRunningApplication(processIdentifier: $0) }
            return ExcludedApp.runningCandidates(in: [fixture].compactMap { $0 }, excluding: preferences.excluded)
        }
        #endif
        return ExcludedApp.runningCandidates(in: workspace.runningApplications, excluding: preferences.excluded)
    }

    func applyExcludedApp(_ url: URL) {
        let canonical = url.resolvingSymlinksInPath().standardizedFileURL
        guard let bundle = Bundle(url: canonical), let id = bundle.bundleIdentifier else { return }
        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? canonical.deletingPathExtension().lastPathComponent
        applyExcludedApp(ExcludedApp(id: id, name: name, bundlePath: canonical.path))
    }

    private func applyExcludedApp(_ app: ExcludedApp) {
        if let index = preferences.excluded.firstIndex(where: { $0.id.caseInsensitiveCompare(app.id) == .orderedSame }) {
            if preferences.excluded[index] != app {
                preferences.excluded[index] = app
            }
        } else {
            preferences.excluded = preferences.excluded + [app]
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        menu.removeAllItems()
        let protection = pauseReason()
        let time = now
        let status: String
        if let paused = schedule.pausedUntil {
            let minutes = max(1, Int(ceil((paused - time) / 60)))
            status = Copy.text("已暂停 · \(minutes) 分钟", "Paused · \(minutes) min")
        } else if protection == .excluded {
            status = Copy.text("已为当前应用暂停", "Paused in this app")
        } else if protection == .fullScreen {
            status = Copy.text("全屏中，提醒已暂停", "Paused in full screen")
        } else if let (reminder, remaining) = schedule.next(now: time) {
            let delay = schedule.presentationDelay(for: remaining, now: time, notBefore: nextPresentation)
            let countdown = reminderCountdown(delay)
            status = Copy.text("下次提醒 · \(reminder.name) · \(countdown)", "Next · \(reminder.name) · \(countdown)")
        } else {
            status = Copy.text("提醒已关闭", "Reminders off")
        }
        menu.addItem(withTitle: status, action: nil, keyEquivalent: "")
        if schedule.pausedUntil == nil, protection == nil,
           let next = schedule.next(now: time), !next.0.usesEdgeEntrance,
           let (reminder, remaining) = schedule.nextScreenBreak(now: time) {
            let delay = schedule.presentationDelay(for: remaining, now: time, notBefore: nextPresentation)
            let countdown = reminderCountdown(delay)
            menu.addItem(withTitle: Copy.text("下次休息 · \(reminder.name) · \(countdown)",
                                            "Next break · \(reminder.name) · \(countdown)"),
                         action: nil, keyEquivalent: "")
        }
        menu.addItem(.separator())
        if rest != nil {
            add(Copy.text("结束休息", "End Break"), #selector(closeRest))
        } else {
            add(Copy.text("现在休息", "Take a Break"), #selector(takeBreak))
            if let nudge, !nudge.preview, !nudge.dismissOnly, nudge.batch.main != .water {
                add(Copy.text("稍后 5 分钟", "Snooze for 5 Min"), #selector(snoozeNudge))
            }
        }
        add(Copy.text("预览狐狸", "Preview Fox"), #selector(preview))
        add(Copy.text("预览眨眼提醒", "Preview Blink"), #selector(previewBlink))
        add(Copy.text("预览喝水提醒", "Preview Water"), #selector(previewWater))
        add(Copy.text("预览休息插画", "Preview Break"), #selector(previewRest))
        add(Copy.text("提肛练习…", "Kegel Exercises…"), #selector(previewPelvicPractice))
        if schedule.pausedUntil != nil {
            add(Copy.text("继续提醒", "Resume Reminders"), #selector(resume))
        } else {
            add(Copy.text("暂停 30 分钟", "Pause for 30 Min"), #selector(pause))
        }
        menu.addItem(.separator())
        add(Copy.text("设置…", "Settings…"), #selector(openSettings), key: ",")
        #if DEBUG
        let debugItem = NSMenuItem(title: Copy.text("开发预览", "Developer Preview"), action: nil, keyEquivalent: "")
        let debug = NSMenu()
        for edge in EntranceOrigin.allCases {
            let item = NSMenuItem(title: edge.previewTitle,
                                  action: #selector(previewEdge(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = edge.rawValue
            debug.addItem(item)
        }
        let seeded = NSMenuItem(title: Copy.text("重置随机种子 42", "Reset Seed to 42"), action: #selector(reseed), keyEquivalent: "")
        seeded.target = self
        debug.addItem(seeded)
        let quick = NSMenuItem(title: Copy.text("5 秒后预览完整流程", "Preview Full Flow in 5 Seconds"),
                               action: #selector(quickPreview), keyEquivalent: "")
        quick.target = self
        debug.addItem(quick)
        debugItem.submenu = debug
        menu.addItem(debugItem)
        #endif
        add(AboutView.title, #selector(openAbout))
        add(Copy.quitTitle, #selector(quit), key: "q")
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        statusMenuIsOpen = true
        item?.button?.toolTip = nil
    }

    func menuDidClose(_ menu: NSMenu) {
        if menu === self.menu { statusMenuIsOpen = false }
    }

    private func add(_ title: String, _ action: Selector, key: String = "") {
        menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
    }

    #if DEBUG
    @objc func reseed() {
        random = SeededRandom(seed: 42)
        previousEdge = nil
        previousEdgeMotion = nil
        previousBlinkMotion = nil
        previousPelvicMotion = nil
        previousRestScene = nil
    }

    @objc private func previewEdge(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let edge = EntranceOrigin(rawValue: name) else { return }
        dismissNudge(animated: false)
        show(batch: ReminderBatch(main: .look), preview: true, forcedEdge: edge)
    }

    @objc private func quickPreview() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, presentationAvailable, !isExcluded else { return }
            show(batch: ReminderBatch(main: .look), demo: true)
        }
    }
    #endif

    private func registerSystemEvents() {
        let events: [Notification.Name] = [
            NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
            NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.accessibilityDisplayOptionsDidChangeNotification
        ]
        for event in events {
            workspace.notificationCenter.addObserver(self, selector: #selector(systemChanged(_:)), name: event, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(systemChanged(_:)),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(systemChanged(_:)),
                                                               name: Notification.Name(name), object: nil)
        }
    }

    @objc private func systemChanged(_ note: Notification) {
        item?.button?.toolTip = nil
        switch note.name {
        case NSWorkspace.willSleepNotification: blocks.insert(.sleep)
        case NSWorkspace.didWakeNotification: blocks.remove(.sleep)
        case NSWorkspace.screensDidSleepNotification: blocks.insert(.displaySleep)
        case NSWorkspace.screensDidWakeNotification: blocks.remove(.displaySleep)
        case NSWorkspace.sessionDidResignActiveNotification: blocks.insert(.inactiveSession)
        case NSWorkspace.sessionDidBecomeActiveNotification: blocks.remove(.inactiveSession)
        case Notification.Name("com.apple.screenIsLocked"): blocks.insert(.lock)
        case Notification.Name("com.apple.screenIsUnlocked"): blocks.remove(.lock)
        case NSWorkspace.didActivateApplicationNotification:
            let activated = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let foreground = activated ?? workspace.frontmostApplication
            foregroundProtection.invalidateFullScreen()
            if rest != nil && rest?.frontmostPID != foreground?.processIdentifier {
                cancelPresentation()
            }
            tick(activatedApplication: foreground)
            return
        case NSWorkspace.activeSpaceDidChangeNotification, NSApplication.didChangeScreenParametersNotification:
            foregroundProtection.invalidateFullScreen()
            cancelPresentation()
            tick()
            return
        default:
            cancelPresentation()
            return
        }
        cancelPresentation(cooldown: 0)
        schedule.reset()
        headphoneMonitor.configure(enabled: preferences.headphoneMovementReminders && !testing,
                                   availableAtDesk: false)
    }

}
