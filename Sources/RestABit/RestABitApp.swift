import AppKit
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
final class AppDelegate: NSObject, NSApplicationDelegate {
    enum Block: Hashable { case sleep, displaySleep, lock, inactiveSession }

    let log = Logger(subsystem: "local.restabit.app", category: "reminder")
    let preferences: Preferences
    let loginAtStartup = LoginAtStartup()
    let headphoneMonitor: HeadphoneMotionMonitor
    let foregroundProtection = ForegroundProtection()
    var schedule: ReminderSchedule
    private(set) var art: FoxArt?
    private(set) var item: NSStatusItem?
    var statusMenuIsOpen = false
    var statusFillStep: Int?
    let menu = NSMenu()
    let standingCountdownItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    var aboutWindow: NSWindow?
    var settings: NSWindow?
    var settingsFrame: CGRect?
    var blocks: Set<Block> = []
    var nextPresentation: Double = 0
    var previousEdge: EntranceOrigin?
    var previousEdgeMotion: EdgeMotion?
    var previousBlinkMotion: BlinkMotion?
    var previousRestScene: RestScene?
    var random = SeededRandom(seed: UInt64.random(in: .min ... .max))
    var nudge: NudgePresentation?
    var blink: BlinkPresentation?
    var headphoneNudge: BlinkPresentation?
    var activePractice: PracticePresentation?
    var retreat: NudgePresentation?
    var rest: RestPresentation?
    var fadingRest: RestPresentation?
    let deadline = PresentationDeadline()
    let headphoneDeadline = PresentationDeadline()
    var pendingCommit: (batch: ReminderBatch, eyeBreakDuration: TimeInterval)?
    private(set) var testing = false
    #if DEBUG
    var probeFixturePID: pid_t?
    var probeInputIdle: TimeInterval = 0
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
    var inputIdleTime: TimeInterval {
        #if DEBUG
        if testing { return probeInputIdle }
        #endif
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                        eventType: CGEventType(rawValue: UInt32.max)!)
    }
    var workspace: NSWorkspace { .shared }
    var reducedMotion: Bool { workspace.accessibilityDisplayShouldReduceMotion }
    var isPracticing: Bool { activePractice?.isRunning == true }

    func screenAtPointer(_ pointer: CGPoint = NSEvent.mouseLocation) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
    }

    var presentationAvailable: Bool {
        nudge == nil && blink == nil && activePractice == nil
            && rest == nil && retreat == nil && fadingRest == nil && blocks.isEmpty
    }
    var isExcluded: Bool {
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

    func displayAwake(for app: NSRunningApplication?, idle: TimeInterval,
                              fullScreen: Bool, at time: TimeInterval) -> Bool {
        #if DEBUG
        if testing && app?.processIdentifier != probeFixturePID { return false }
        #endif
        return foregroundProtection.keepsDisplayAwake(app, idle: idle, fullScreen: fullScreen, now: time)
    }

    func tick(activatedApplication: NSRunningApplication? = nil) {
        guard blocks.isEmpty else { return }
        let idle = inputIdleTime
        let time = now
        let foreground = activatedApplication ?? workspace.frontmostApplication
        let reason = pauseReason(for: foreground)
        let practicing = isPracticing
        let available = schedule.pausedUntil == nil && rest == nil && !practicing
        let atDesk = reason == nil && available
        let viewing = available && reason != .excluded &&
            displayAwake(for: foreground, idle: idle, fullScreen: reason == .fullScreen, at: time)
        let movement = atDesk && preferences.headphoneMovementReminders ? headphoneMonitor.confirmedMovement(at: time) : nil
        schedule.advance(to: time, idle: idle, excluded: reason == .excluded, resting: rest != nil || practicing,
                         date: Date(), verifiedMovementAt: movement, fullScreen: reason == .fullScreen, displayAwake: viewing)
        let scheduledNudge = nudge?.policy.recordsReminder == true
        // Following a guide does not require keyboard or mouse input.
        let scheduledPractice = activePractice?.origin == .scheduled
        if (reason != nil || schedule.isIdle),
           scheduledNudge || blink?.preview == false || (scheduledPractice && (reason != nil || !practicing)) {
            cancelPresentation(cooldown: 0)
        }
        headphoneMonitor.configure(enabled: preferences.headphoneMovementReminders && !testing, availableAtDesk: atDesk)
        let walked = atDesk && preferences.headphoneMovementReminders && headphoneMonitor.takeConfirmedWalk(at: time)
        let snapshot = walked ? applyConfirmedWalk(at: time) : statusSnapshot(at: time)
        let clockSuspended = (reason != nil && !schedule.isCountingInFullScreen) || schedule.pausedUntil != nil ||
            schedule.isIdle || (rest != nil && pendingCommit == nil) || practicing
        updateStatusIcon(snapshot, suspended: clockSuspended)
        updateStatusHover(snapshot, suspended: clockSuspended)
        guard reason == nil, presentationAvailable, time >= nextPresentation else { return }
        let allowsHeadphoneCue = preferences.headphoneMovementReminders && atDesk && headphoneNudge == nil
            && (settings?.isKeyWindow != true || headphoneMonitor.isTestingCue)
        let presentation = snapshot.nextPresentation(
            idle: idle, allowsHeadphoneCue: allowsHeadphoneCue,
            testingHeadphoneCue: headphoneMonitor.isTestingCue,
            headphoneCueIsDue: headphoneMonitor.shouldRemind(at: time, minutes: preferences.headphoneMovementMinutes)
        )
        switch presentation {
        case .scheduled(let batch):
            show(batch: batch)
        case .headphoneMovement:
            if showHeadphoneNudge() {
                headphoneMonitor.markReminded(at: time)
                // Input can resume during a cue that began while timed reminders were idle.
                leaveReminderGap(after: time + HeadphoneMovementReminder.presentationSeconds)
            }
        case nil:
            break
        }
    }

    private func statusSnapshot(at time: TimeInterval) -> ReminderSchedule.Snapshot {
        let snapshot = schedule.snapshot(now: time)
        if statusMenuIsOpen { refreshStandingCountdown(snapshot.standingRemaining) }
        return snapshot
    }

    @discardableResult
    func applyConfirmedWalk(at time: TimeInterval) -> ReminderSchedule.Snapshot {
        guard schedule.rules[.stand]?.enabled == true else { return statusSnapshot(at: time) }
        schedule.resetStandingAfterWalking()
        headphoneMonitor.recordWalkReset()
        if let nudge, nudge.policy.recordsReminder, nudge.batch.main == .stand {
            // Leave any pending eye reminder in the scheduler and cancel auto-start.
            dismissNudge(animated: false)
        }
        // A walk can also arrive from the card deadline between timer ticks.
        return statusSnapshot(at: time)
    }

    private func applyPreferences() {
        if Copy.language != preferences.language {
            Copy.language = preferences.language
            updateStatusLabel()
            refreshWindowLanguage()
            nudge?.refreshCopy()
            blink?.refreshCopy()
            headphoneNudge?.refreshCopy()
            activePractice?.refreshCopy()
            menuNeedsUpdate(menu)
        }
        let affectedNudge = nudge.flatMap { presentation in
            presentation.policy.recordsReminder ? presentation.batch.included : nil
        }?.contains { schedule.rules[$0] != preferences.rules[$0] } ?? false
        let affectedBlink = blink?.preview == false && schedule.rules[.blink] != preferences.rules[.blink]
        let affectedPractice = activePractice.map {
            $0.origin == .scheduled && schedule.rules[$0.reminder] != preferences.rules[$0.reminder]
        } ?? false
        let time = now
        for (kind, rule) in preferences.rules { schedule.update(rule, for: kind, now: time) }
        if affectedNudge || affectedBlink || affectedPractice {
            cancelPresentation(cooldown: ReminderSchedule.presentationGap)
        }
        tick()
    }
}
