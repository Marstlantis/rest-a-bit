#if DEBUG
import AppKit
import OSLog
import SwiftUI
import RestABitCore

@MainActor
extension AppDelegate {
    func runMemoryProbe(_ output: URL, cycles: Int) {
        guard let screen = NSScreen.main else { return }
        Task { @MainActor in
            var probe = MemoryProbe()
            let pointer = CGPoint(x: screen.visibleFrame.minX + 16, y: screen.visibleFrame.minY + 16)
            let edges = EntranceOrigin.allCases
            reseed()
            try? await Task.sleep(for: .seconds(2))
            probe.sample("idle")

            // Exercise every entrance once, then revisit all views to detect retained memory.
            for cycle in 0..<cycles {
                for kind in [Reminder.blink, .look, .water, .pelvicFloor] {
                    let label = "\(cycle)-\(kind.rawValue)"
                    let shown = show(batch: ReminderBatch(main: kind), preview: true,
                                     forcedEdge: edges[cycle % edges.count], preferredScreen: screen, samplePointer: pointer)
                    guard shown else {
                        probe.sample("failed-\(label)")
                        continue
                    }
                    if kind == .pelvicFloor { startPelvicPractice() }
                    let sampleDelay = kind == .pelvicFloor && cycle == 0 ? 3_400 : 350
                    try? await Task.sleep(for: .milliseconds(sampleDelay))
                    probe.sample(label + "-moving")
                    if cycle < edges.count && kind == .look {
                        let remainder = max(0, (nudge?.entranceDuration ?? 0) - 0.10)
                        try? await Task.sleep(for: .seconds(remainder))
                        probe.sample(label + "-card")
                    }
                    dismissBlink()
                    dismissNudge(animated: false)
                    dismissPelvicPractice()
                }

                openSettings()
                try? await Task.sleep(for: .milliseconds(300))
                probe.sample("\(cycle)-settings")
                settings?.close()
                beginRest(batch: ReminderBatch(main: .look), screen: screen, duration: 5, recordReminder: false)
                try? await Task.sleep(for: .milliseconds(650))
                probe.sample("\(cycle)-rest")
                if rest?.hasKeyboard != true { probe.sample("failed-\(cycle)-rest") }
                endRest(animated: true)
                try? await Task.sleep(for: .milliseconds(600))
                probe.sample("\(cycle)-closed")
            }

            try? await Task.sleep(for: .seconds(5))
            probe.sample("settled")
            probe.write(to: output, screen: screen)
            NSApp.terminate(nil)
        }
    }

    private func verifyEdgePriority(screen: NSScreen, pointer: CGPoint) -> Bool {
        let original = schedule
        let originalEdge = previousEdge
        let originalMotion = previousEdgeMotion
        let originalRandom = random
        defer {
            dismissNudge(animated: false)
            schedule = original
            previousEdge = originalEdge
            previousEdgeMotion = originalMotion
            random = originalRandom
        }

        let rule = ReminderRule(minutes: 1)
        schedule = ReminderSchedule(rules: [.look: rule, .blink: rule])
        let time = now
        schedule.advance(to: time - 300, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time - 241, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time - 5, idle: 235, excluded: false, resting: false)
        schedule.advance(to: time - 1, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time, idle: 0, excluded: false, resting: false)
        guard let batch = schedule.due(now: time),
              show(batch: batch, forcedEdge: .left, preferredScreen: screen, samplePointer: pointer)
        else { return false }
        return nudge?.batch == ReminderBatch(main: .look) && blink == nil
            && schedule.timeLeft(for: .blink, now: now) == 60
    }

    private func verifyNativeFullScreen(fixturePID: pid_t, output: URL) async -> Bool {
        guard let app = NSRunningApplication(processIdentifier: fixturePID),
              pauseReason(for: app, refresh: true) == nil else { return false }
        let command = output.appendingPathComponent("fullscreen-command.txt")
        let state = output.appendingPathComponent("fullscreen-state.txt")
        func wait(for expected: String) async -> Bool {
            for _ in 0..<40 {
                if (try? String(contentsOf: state, encoding: .utf8)) == expected { return true }
                try? await Task.sleep(for: .milliseconds(100))
            }
            return false
        }

        try? "enter".write(to: command, atomically: true, encoding: .utf8)
        let didEnter = await wait(for: "fullscreen")
        let detected = didEnter && pauseReason(for: app, refresh: true) == .fullScreen
        let held = detected && !show(batch: ReminderBatch(main: .look))
        preferences.pauseForFullScreen = false
        let canDisable = pauseReason(for: app, refresh: true) == nil
        preferences.pauseForFullScreen = true
        try? "exit".write(to: command, atomically: true, encoding: .utf8)
        let didExit = await wait(for: "windowed")
        try? await Task.sleep(for: .milliseconds(150))
        return held && canDisable && didExit && pauseReason(for: app, refresh: true) == nil
    }

    private func verifyMenuBarProgress() -> Bool {
        guard !preferences.showMenuBarProgress, statusFillStep == nil, let button = item?.button else { return false }
        let originalSchedule = schedule
        defer {
            schedule = originalSchedule
            preferences.showMenuBarProgress = false
        }

        preferences.showMenuBarProgress = true
        let time = now
        schedule = ReminderSchedule(rules: [
            .look: ReminderRule(minutes: 1),
            .stand: ReminderRule(enabled: false, minutes: 60)
        ])
        schedule.advance(to: time - 30, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time, idle: 0, excluded: false, resting: false)
        updateStatusIcon(at: time, suspended: false)
        guard statusFillStep == StatusIcon.fillSteps / 2, button.image?.isTemplate == true else { return false }
        let halfImage = button.image
        updateStatusIcon(at: time, suspended: false)
        guard halfImage === button.image else { return false }

        schedule.advance(to: time + 30, idle: 0, excluded: false, resting: false)
        updateStatusIcon(at: time + 30, suspended: true)
        guard halfImage === button.image && statusFillStep == StatusIcon.fillSteps / 2 else { return false }
        updateStatusIcon(at: time + 30, suspended: false)
        guard statusFillStep == StatusIcon.fillSteps else { return false }

        schedule.snooze(ReminderBatch(main: .look), now: time + 30)
        updateStatusIcon(at: time + 30, suspended: false)
        guard statusFillStep == 0 else { return false }
        schedule.update(ReminderRule(enabled: false, minutes: 1), for: .look)
        updateStatusIcon(at: time + 30, suspended: false)
        return statusFillStep == nil && button.toolTip != Copy.name && button.image?.isTemplate == true
    }

    private func verifyStatusHover() -> Bool {
        guard let button = item?.button, !preferences.showMenuBarProgress else { return false }
        let originalSchedule = schedule
        let originalLanguage = Copy.language
        let originalNextPresentation = nextPresentation
        let time = now
        nextPresentation = 0
        defer {
            schedule = originalSchedule
            Copy.language = originalLanguage
            nextPresentation = originalNextPresentation
            tick()
        }

        Copy.language = .english
        schedule = ReminderSchedule(rules: [.look: ReminderRule(minutes: 8)])
        updateStatusHover(at: time, suspended: false)
        guard button.toolTip == "Look away in 8 min" else { return false }
        updateStatusHover(at: time, suspended: true)
        guard button.toolTip == "Reminders paused" else { return false }

        schedule.advance(to: time - 482, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time - 2, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time - 1, idle: 0, excluded: true, resting: false)
        schedule.advance(to: time, idle: 0, excluded: false, resting: false)
        updateStatusHover(at: time, suspended: false)
        guard button.toolTip == "Look away in 30 sec" else { return false }
        updateStatusHover(at: time + 29, suspended: false)
        guard button.toolTip == "Look away in 1 sec" else { return false }
        updateStatusHover(at: time + 30, suspended: false)
        guard button.toolTip == "Look away now" else { return false }

        Copy.language = .chinese
        schedule = ReminderSchedule(rules: [.stand: ReminderRule(minutes: 3)])
        updateStatusHover(at: time, suspended: false)
        guard button.toolTip == "3 分钟后站起来" else { return false }

        var closedForMenu = false
        let dismissMenu = Timer(timeInterval: 0.16, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.updateStatusHover(at: time, suspended: false)
                closedForMenu = self.statusMenuIsOpen && button.toolTip == nil
                self.menu.cancelTracking()
            }
        }
        RunLoop.main.add(dismissMenu, forMode: .eventTracking)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: button)

        updateStatusHover(at: time, suspended: false)
        return closedForMenu && !statusMenuIsOpen && button.toolTip == "3 分钟后站起来"
    }

    private func verifyPelvicPractice(on screen: NSScreen, output: URL) async -> Bool {
        let originalLanguage = Copy.language
        defer {
            dismissPelvicPractice()
            Copy.language = originalLanguage
            menuNeedsUpdate(menu)
        }
        Copy.language = .english
        menuNeedsUpdate(menu)
        let englishMenu = menu.items.contains { $0.title == "Kegel Exercises…" && $0.action == #selector(previewPelvicPractice) }
        guard PelvicPracticeMotion.allCases.allSatisfy({
            $0.frames().count == PelvicPracticeTiming.foxFrameCount && $0.frames(motion: false).count == 1
        }),
              show(batch: ReminderBatch(main: .pelvicFloor), preview: true, preferredScreen: screen),
              let practice = pelvicPractice else { return false }
        try? await Task.sleep(for: .milliseconds(660))
        let englishInvitation = practice.capture(in: output, label: "ready-english")
        Copy.language = .chinese
        practice.refreshCopy()
        menuNeedsUpdate(menu)
        let chineseNames = Reminder.pelvicFloor.name == "提肛" &&
            menu.items.contains { $0.title == "提肛练习…" && $0.action == #selector(previewPelvicPractice) }
        try? await Task.sleep(for: .milliseconds(260))
        let greeting = practice.capture(in: output, label: "greeting")
        try? await Task.sleep(for: .milliseconds(1_810))
        let invitation = !practice.isRunning && practice.isCompactAndClickThrough &&
            practice.capture(in: output, label: "ready")
        startPelvicPractice()
        try? await Task.sleep(for: .milliseconds(3_320))
        let transition = practice.capture(in: output, label: "transition")
        try? await Task.sleep(for: .milliseconds(790))
        let contraction = practice.isRunning && practice.capture(in: output, label: "squeeze")
        Copy.language = .english
        practice.refreshCopy()
        try? await Task.sleep(for: .milliseconds(150))
        let englishContraction = practice.capture(in: output, label: "squeeze-english")
        try? await Task.sleep(for: .milliseconds(3_030))
        let release = practice.capture(in: output, label: "release")
        dismissPelvicPractice()
        return englishMenu && chineseNames && englishInvitation && englishContraction && greeting &&
            invitation && transition && contraction && release && practice.isClosed
    }

    private func verifyRunningAppMenu(in host: NSView, fixtureID: String) async -> Bool {
        let originalExclusions = preferences.excluded
        defer { preferences.excluded = originalExclusions }
        preferences.excluded = []
        try? await Task.sleep(for: .milliseconds(120))
        guard let button = ProbeCapture.view(with: .init("addExcludedApplication"), in: host) as? NSPopUpButton,
              let runningMenu = button.item(at: 1)?.submenu, button.item(at: 2)?.action != nil else { return false }
        let cancelTracking: @MainActor @Sendable () -> Void = { runningMenu.cancelTrackingWithoutAnimation() }
        let dismissMenu = Timer(timeInterval: 0.12, repeats: false) { _ in
            MainActor.assumeIsolated(cancelTracking)
        }
        RunLoop.main.add(dismissMenu, forMode: .eventTracking)
        runningMenu.popUp(positioning: nil, at: .zero, in: button)
        dismissMenu.invalidate()
        guard runningMenu.items.count == 1, let item = runningMenu.item(at: 0),
              let candidate = item.representedObject as? ExcludedApp, candidate.id == fixtureID,
              item.isEnabled, item.image != nil else { return false }
        runningMenu.performActionForItem(at: 0)
        try? await Task.sleep(for: .milliseconds(150))
        guard preferences.excluded == [candidate], runningExcludedAppCandidates().isEmpty else { return false }
        preferences.excluded = []
        return runningExcludedAppCandidates().map(\.id) == [fixtureID]
    }

    private func verifyInterruptedBreaks(on screen: NSScreen) async -> (waterPreserved: Bool, focusLossCancels: Bool) {
        let originalSchedule = schedule
        let originalNextPresentation = nextPresentation
        let originalScene = previousRestScene
        defer {
            cancelPresentation(cooldown: 0)
            schedule = originalSchedule
            nextPresentation = originalNextPresentation
            previousRestScene = originalScene
        }

        func makeReminderDue(_ reminder: Reminder) {
            let rules = Dictionary(uniqueKeysWithValues: Reminder.allCases.map {
                ($0, ReminderRule(enabled: $0 == reminder, minutes: 1))
            })
            let time = now
            schedule = ReminderSchedule(rules: rules)
            schedule.advance(to: time - 60, idle: 0, excluded: false, resting: false)
            schedule.advance(to: time, idle: 0, excluded: false, resting: false)
        }

        makeReminderDue(.water)
        let pointer = CGPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.midY)
        guard show(batch: ReminderBatch(main: .water), preferredScreen: screen, samplePointer: pointer),
              let water = nudge else { return (false, false) }
        reveal(water)
        takeBreak()
        try? await Task.sleep(for: .milliseconds(250))
        let waterStillDue = rest?.hasKeyboard == true && schedule.timeLeft(for: .water, now: now) == 0
        endRest(animated: false)
        let waterNext = schedule.next(now: now)
        let waterPreserved = waterStillDue && waterNext?.0 == .water
            && (24...25).contains(waterNext?.1 ?? -1)

        makeReminderDue(.look)
        takeBreak()
        try? await Task.sleep(for: .milliseconds(250))
        guard rest?.hasKeyboard == true else { return (waterPreserved, false) }
        let focus = NSPanel(contentRect: CGRect(x: pointer.x, y: pointer.y, width: 100, height: 80),
                            styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        focus.isReleasedWhenClosed = false
        focus.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .milliseconds(180))
        let focusLossCancels = rest == nil && schedule.timeLeft(for: .look, now: now) == 0
            && (29...30).contains(nextPresentation - now)
        focus.close()
        return (waterPreserved, focusLossCancels)
    }

    private func captureProgressFox(_ rest: RestPresentation, in output: URL, prefix: String) async -> Int {
        let start = now
        var frames = Set<Data>()
        for index in 0..<24 {
            let delay = start + Double(index) / 20 - now
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            let image = output.appendingPathComponent(String(format: "%@-%03d.png", prefix, index))
            if rest.captureProgressFox(to: image), let data = try? Data(contentsOf: image) {
                frames.insert(data)
            }
        }
        return frames.count
    }

    private func verifyHeadphonePresentation(output: URL) async -> Bool {
        let originalSchedule = schedule
        let originalNextPresentation = nextPresentation
        let foreground = workspace.frontmostApplication?.processIdentifier
        defer {
            dismissHeadphoneNudge()
            dismissShoulders(animated: false)
            schedule = originalSchedule
            nextPresentation = originalNextPresentation
        }
        guard !preferences.headphoneMovementReminders, headphoneMonitor.status == .off,
              NSImage(systemSymbolName: "airpodspro", accessibilityDescription: nil) != nil else { return false }

        let rules = Dictionary(uniqueKeysWithValues: Reminder.allCases.map {
            ($0, ReminderRule(enabled: $0 == .shoulders, minutes: 1))
        })
        schedule = ReminderSchedule(rules: rules)
        let time = now
        schedule.advance(to: time - 60, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time, idle: 0, excluded: false, resting: false)
        // Let the probe inspect the cue before allowing the normal timer to show the due guide.
        nextPresentation = time + 2
        guard showHeadphoneNudge(), let cue = headphoneNudge else { return false }
        try? await Task.sleep(for: .milliseconds(680))
        let pictured = cue.capture(to: output.appendingPathComponent("headphones-movement-cue.png"))
        guard pictured, cue.isVisible, cue.passesPointerThrough,
              workspace.frontmostApplication?.processIdentifier == foreground,
              schedule.due(now: now)?.main == .shoulders else { return false }
        nextPresentation = now
        tick()
        guard shoulderPractice?.preview == false, headphoneNudge == nil else { return false }
        dismissShoulders(animated: false)

        schedule.finish(ReminderBatch(main: .shoulders))
        let openedAt = now
        guard showHeadphoneNudge(), let longerCue = headphoneNudge else { return false }
        try? await Task.sleep(for: .milliseconds(4600))
        guard longerCue.hasVisibleContent,
              longerCue.capture(to: output.appendingPathComponent("headphones-movement-cue-hold.png")) else { return false }
        let closesBy = openedAt + BlinkPresentation.Cue.movement.duration + 0.6
        while longerCue.isVisible && now < closesBy { try? await Task.sleep(for: .milliseconds(40)) }
        return !longerCue.isVisible && headphoneNudge == nil && now - openedAt >= 5.8
    }

    private func verifyAirPodsSettingsButton(output: URL) async -> Bool {
        let button = AirPodsSettingsButton(enabled: .constant(false), minutes: .constant(15), monitor: headphoneMonitor)
        let view = NSHostingView(rootView: button.frame(width: 90, height: 64))
        let anchor = NSPanel(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                             styleMask: [.titled], backing: .buffered, defer: false)
        anchor.contentView = view
        anchor.center()
        anchor.makeKeyAndOrderFront(nil)
        defer { anchor.close() }
        try? await Task.sleep(for: .milliseconds(120))

        func click(_ point: CGPoint, in window: NSWindow) -> Bool {
            for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [],
                                                      timestamp: now, windowNumber: window.windowNumber,
                                                      context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return false }
                NSApp.postEvent(event, atStart: false)
            }
            return true
        }

        let existingWindows = Set(NSApp.windows.map(\.windowNumber))
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        guard click(center, in: anchor) else { return false }
        try? await Task.sleep(for: .milliseconds(260))
        guard let popup = NSApp.windows.first(where: { $0.isVisible && !existingWindows.contains($0.windowNumber) }),
              let content = popup.contentView else { return false }
        let collapsedHeight = popup.frame.height
        let bounds = content.bounds
        let infoPoint = content.convert(CGPoint(x: bounds.maxX - 27,
                                                 y: content.isFlipped ? bounds.minY + 27 : bounds.maxY - 27),
                                        to: nil)
        guard ProbeCapture.view(content, to: output.appendingPathComponent("headphones-settings.png")),
              click(infoPoint, in: popup) else { return false }
        try? await Task.sleep(for: .milliseconds(260))
        return popup.frame.height > collapsedHeight + 70
            && ProbeCapture.view(content, to: output.appendingPathComponent("headphones-compatibility.png"))
    }

    private func verifyAirPodsTestInterruption(output: URL) async -> Bool {
        let monitor = HeadphoneMotionMonitor(preferences: Preferences(defaults: nil))
        monitor.beginSyntheticCueTest()
        guard monitor.isTestingCue, monitor.testInterruption == nil else { return false }
        monitor.configure(enabled: true, availableAtDesk: false)
        guard monitor.status == .suspended, !monitor.isTestingCue, monitor.testInterruption == .paused else { return false }

        let view = NSHostingView(rootView: AirPodsMovementSettings(enabled: .constant(true), minutes: .constant(15),
                                                                   monitor: monitor))
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: view.fittingSize),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.contentView = view
        panel.center()
        panel.orderFrontRegardless()
        defer { panel.close() }
        try? await Task.sleep(for: .milliseconds(150))
        let rendered = ProbeCapture.view(view, to: output.appendingPathComponent("airpods-test-interrupted.png"))
        monitor.beginSyntheticCueTest()
        return rendered && monitor.isTestingCue && monitor.testInterruption == nil
    }

    private func verifyShoulders(on screen: NSScreen, output: URL) async -> Bool {
        let originalLanguage = preferences.language
        let originalAppearance = NSApp.appearance
        let originalSchedule = schedule
        let originalNextPresentation = nextPresentation
        let foreground = workspace.frontmostApplication?.processIdentifier
        defer {
            dismissShoulders(animated: false)
            schedule = originalSchedule
            nextPresentation = originalNextPresentation
            preferences.language = originalLanguage
            NSApp.appearance = originalAppearance
        }
        preferences.language = .chinese
        NSApp.appearance = NSAppearance(named: .aqua)
        guard show(batch: ReminderBatch(main: .shoulders), preview: true, preferredScreen: screen),
              let practice = shoulderPractice else { return false }
        try? await Task.sleep(for: .milliseconds(330))
        let (frame, isKey) = practice.debugPlacement
        let safe = screen.visibleFrame
        let placement = safe.contains(frame) && abs(frame.midX - safe.midX) < 2 && frame.midY > safe.midY
        let waited = !practice.isRunning && !isKey && workspace.frontmostApplication?.processIdentifier == foreground
        let invitation = practice.capture(to: output.appendingPathComponent("shoulders-invitation.png"))
        startShoulders()
        guard practice.isRunning, practice.debugStep(at: now) == .warmup else { return false }
        advanceShoulders()
        guard practice.debugStep(at: now) == .elbowCircles else { return false }
        var phases = true
        var stepStart: TimeInterval = 0
        for step in ShoulderRelaxationTiming.Step.allCases {
            practice.start(at: now - stepStart - 1)
            try? await Task.sleep(for: .milliseconds(290))
            phases = practice.debugStep(at: now) == step
                && practice.debugHasDisplayedPose(step)
                && practice.capture(to: output.appendingPathComponent("shoulders-\(step.rawValue).png")) && phases
            stepStart = ShoulderRelaxationTiming.nextStepStart(at: stepStart) ?? ShoulderRelaxationTiming.duration
        }
        practice.start(at: now - 38)
        try? await Task.sleep(for: .milliseconds(290))
        let secondSide = practice.capture(to: output.appendingPathComponent("shoulders-switched-side.png"))
        preferences.language = .english
        NSApp.appearance = NSAppearance(named: .darkAqua)
        practice.start(at: now - 86)
        try? await Task.sleep(for: .milliseconds(290))
        let dark = practice.capture(to: output.appendingPathComponent("shoulders-dark.png"))
        answerShoulders()
        try? await Task.sleep(for: .milliseconds(300))
        guard placement && waited && invitation && phases && secondSide && dark && practice.debugHasAllPoses
            && shoulderPractice == nil else { return false }

        let rules = Dictionary(uniqueKeysWithValues: Reminder.allCases.map {
            ($0, ReminderRule(enabled: $0 == .shoulders, minutes: 1))
        })
        schedule = ReminderSchedule(rules: rules)
        let time = now
        schedule.advance(to: time - 60, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time, idle: 0, excluded: false, resting: false)
        nextPresentation = 0
        guard let batch = schedule.due(now: time), batch.main == .shoulders,
              show(batch: batch, preferredScreen: screen),
              let scheduled = shoulderPractice, !scheduled.preview, !scheduled.isRunning else { return false }
        try? await Task.sleep(for: .milliseconds(320))
        let scheduledCard = scheduled.capture(to: output.appendingPathComponent("shoulders-scheduled.png"))
        answerShoulders(snooze: true)
        try? await Task.sleep(for: .milliseconds(300))
        let snoozed = schedule.timeLeft(for: .shoulders, now: now)
        return scheduledCard && (299...300).contains(snoozed ?? 0) && shoulderPractice == nil
    }

    func runProbe() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--ui-probe"), arguments.count > flag + 2,
              let fixturePID = Int32(arguments[flag + 2]), let screen = NSScreen.main else {
            log.error("UI probe needs an output directory, a fixture PID, and a screen")
            return
        }
        let output = URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
        probeFixturePID = fixturePID
        let keepFrames = arguments.contains("--keep-frames")
        try? String(ProcessInfo.processInfo.processIdentifier)
            .write(to: output.appendingPathComponent("probe-pid.txt"), atomically: true, encoding: .utf8)
        Task { @MainActor in
            var lines: [String] = []
            let expectedName = Copy.chinese ? "歇哈嘛" : "Rest a Bit"
            let expectedQuit = Copy.chinese ? "退出歇哈嘛" : "Quit Rest a Bit"
            let menuBrandMatches = Bundle.main.bundleIdentifier == "local.restabit.app"
                && item?.button?.toolTip != Copy.name
                && item?.button?.image?.accessibilityDescription == expectedName
                && menu.items.last?.title == expectedQuit
            lines.append("Menu and application identity match: \(menuBrandMatches) [\(expectedName)]")
            lines.append("Status icon hover does not show the app name: \(item?.button != nil && item?.button?.toolTip != Copy.name)")
            lines.append("Optional menu-bar progress, pause, snooze and static fallback verified: \(verifyMenuBarProgress())")
            lines.append("Synthetic previous settings migrate and persist: \(Preferences.verifyMigration())")
            lines.append("Damaged settings recover valid values and retain a backup: \(Preferences.verifyRecovery())")
            lines.append("Login item registration states verified without changing login items: \(LoginAtStartup.verifyTransitions())")
            let hiddenBundles = [
                "/System/Library/CoreServices/CoreLocationAgent.app",
                "/System/Library/CoreServices/CoreServicesUIAgent.app",
                "/System/Library/Frameworks/LocalAuthentication.framework/Support/coreautha.bundle"
            ].map { URL(fileURLWithPath: $0) }
            let visibleBundles = [
                "/System/Applications/TV.app",
                "/System/Library/CoreServices/Finder.app",
                "/System/Library/CoreServices/Applications/Screen Sharing.app",
                "/Applications/Sample Menu Bar App.app"
            ].map { URL(fileURLWithPath: $0) }
            let filtersServices = hiddenBundles.allSatisfy { !ExcludedApp.isSelectableRunningBundle($0) }
                && visibleBundles.allSatisfy(ExcludedApp.isSelectableRunningBundle)
            lines.append("Running app filter hides system services and keeps user apps: \(filtersServices)")
            lines.append("Forward direction sprite sets loaded: \(art?.hasDirectionalGaits == true)")
            let deadlines = PresentationDeadline()
            var called: [String] = []
            deadlines.schedule(.blink, after: 0) { called.append("blink") }
            deadlines.schedule(.rest, after: 0) { called.append("rest") }
            deadlines.cancel(.nudge)
            try? await Task.sleep(for: .milliseconds(45))
            lines.append("Only the current presentation deadline fires: \(called == ["rest"])")
            reseed()
            let frontmost = { self.workspace.frontmostApplication?.processIdentifier == fixturePID }
            lines.append("Synthetic editor initially frontmost: \(frontmost())")
            lines.append("Native status hover countdown, localization, pause and menu dismissal: \(verifyStatusHover())")
            let fullScreenVerified = await verifyNativeFullScreen(fixturePID: fixturePID, output: output)
            lines.append("Native full-screen pause, toggle, and exit verified: \(fullScreenVerified)")
            let practice = await verifyPelvicPractice(on: screen, output: output)
            lines.append("Centered pelvic practice waits for consent, renders both phases, and closes: \(practice)")
            if !frontmost() {
                NSRunningApplication(processIdentifier: fixturePID)?.activate(options: [])
                for _ in 0..<10 where !frontmost() {
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            let fixtureURL = output.appendingPathComponent("Fixture.app")
            applyExcludedApp(fixtureURL)
            let liveExclusion = frontmost() && pauseReason(refresh: true) == .excluded
                && !show(batch: ReminderBatch(main: .look))
            lines.append("Automatic reminder held for the excluded foreground app: \(liveExclusion)")
            preferences.excluded = []
            let safe = screen.visibleFrame
            let pointer = CGPoint(x: safe.midX, y: safe.midY)
            let edgeStyles: [EntranceOrigin: EdgeMotion] = [
                .left: .dash, .right: .hop, .bottom: .hop, .top: .peek,
                .topLeft: .hop, .topRight: .peek, .bottomLeft: .dash, .bottomRight: .hop
            ]
            for edge in EntranceOrigin.allCases {
                preferences.edgeMotion = edgeStyles[edge] ?? .dash
                guard show(batch: ReminderBatch(main: .look), forcedEdge: edge,
                           demo: true, preferredScreen: screen, samplePointer: pointer), let sample = nudge else {
                    lines.append("\(edge.rawValue): failed to show")
                    continue
                }
                var retainedFocus = frontmost()
                var count = 0
                let start = now
                let frameCount = Int(ceil((sample.entranceDuration + 0.22) * 30))
                let captureIndices = ProbeCapture.frameIndices(count: frameCount, keepAll: keepFrames)
                for index in 0..<frameCount {
                    let delay = start + Double(index) / 30 - now
                    if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
                    retainedFocus = retainedFocus && frontmost() && NSApp.keyWindow == nil
                    if captureIndices.contains(index) {
                        let name = String(format: "%@-%03d.png", edge.rawValue, index)
                        if sample.captureFox(to: output.appendingPathComponent(name)) { count += 1 }
                    }
                }
                let card = sample.captureCard(to: output.appendingPathComponent("card-\(edge.rawValue).png"))
                lines.append("\(edge.rawValue): captured \(count) stage frames and card=\(card), kept editor frontmost=\(retainedFocus)")
                lines.append("\(edge.rawValue): arrived at the center and kept animation click-through: \(sample.arrivesAtCenter && sample.usesCompactStage && count == captureIndices.count)")
                lines.append("\(edge.rawValue): slows down before stopping: \(sample.slowsBeforeArrival)")
                lines.append("\(edge.rawValue): keeps forward heading: \(sample.keepsForwardHeading)")
                lines.append("\(edge.rawValue): cue fits its own content: \(card && sample.cardFrame.width < 215 && sample.cardFitsLocalizedContent)")
                if let stage = sample.stageFrame {
                    let frame = sample.cardFrame
                    let values: [CGFloat] = [
                        safe.width, safe.height, stage.minX - safe.minX, safe.maxY - stage.maxY, stage.width, stage.height,
                        frame.minX - safe.minX, safe.maxY - frame.maxY, frame.width, frame.height
                    ]
                    let metadata = values.map { String(Int($0.rounded())) }.joined(separator: " ")
                        + " " + String(format: "%.3f", sample.entranceDuration) + "\n"
                    try? metadata.write(to: output.appendingPathComponent("layout-\(edge.rawValue).txt"),
                                        atomically: true, encoding: .utf8)
                }
                dismissNudge(animated: false)
                try? await Task.sleep(for: .milliseconds(120))
            }
            preferences.edgeMotion = .rotate
            let originalLanguage = preferences.language
            preferences.language = .english
            let combined = ReminderBatch(main: .stand, included: [.stand, .look])
            if show(batch: combined, forcedEdge: .right, demo: true, preferredScreen: screen, samplePointer: pointer),
               let sample = nudge {
                try? await Task.sleep(for: .seconds(sample.entranceDuration + 0.25))
                let captured = sample.captureCard(to: output.appendingPathComponent("card-combined-english.png"))
                lines.append("Combined English cue fits beside the fox: \(captured && sample.arrivesAtCenter && sample.cardFitsLocalizedContent)")
                dismissNudge(animated: false)
            }
            for kind in [Reminder.stand, .water] {
                let batch = kind == .stand ? combined : ReminderBatch(main: .water)
                guard let frame = Landing.fallback(in: safe, pointer: pointer, compact: kind == .water) else { continue }
                let fallback = NudgePresentation(batch: batch, screen: screen, cardFrame: frame, landing: nil,
                                                 water: nil, art: nil, preview: false, demo: false, dismissOnly: false,
                                                 style: .dash, motion: false, confirm: {}, postpone: {})
                fallback.showCard(animated: false)
                let captured = fallback.captureCard(to: output.appendingPathComponent("fallback-\(kind.rawValue).png"))
                lines.append("English \(kind.rawValue) fallback fits: \(captured && fallback.cardFitsLocalizedContent && safe.contains(fallback.cardFrame))")
                fallback.close()
            }
            preferences.language = originalLanguage
            lines.append("Scheduled edge reminder skips overlapping blink: \(verifyEdgePriority(screen: screen, pointer: pointer))")
            preferences.language = .english
            if show(batch: ReminderBatch(main: .water), preview: true, preferredScreen: screen, samplePointer: pointer),
               let scene = nudge {
                var retainedFocus = frontmost()
                let start = now
                let frames = 63
                let captureIndices = ProbeCapture.frameIndices(count: frames, keepAll: keepFrames)
                var captured = 0
                for index in 0..<frames {
                    let delay = start + Double(index) / 30 - now
                    if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
                    retainedFocus = retainedFocus && frontmost() && NSApp.keyWindow == nil
                    if captureIndices.contains(index) {
                        let name = String(format: "water-%03d.png", index)
                        if scene.captureFox(to: output.appendingPathComponent(name)) { captured += 1 }
                    }
                }
                let card = scene.captureCard(to: output.appendingPathComponent("card-water.png"))
                let verified = art?.hasWaterPoses == true && scene.waterSceneIsCentered
                    && retainedFocus && captured == captureIndices.count && card
                lines.append("Water scene is centered and leaves focus on the editor: \(verified)")
                lines.append("Water cue fits its complete English text: \(card && scene.cardFitsLocalizedContent)")
                if let stage = scene.stageFrame {
                    let frame = scene.cardFrame
                    let values: [CGFloat] = [
                        safe.width, safe.height, stage.minX - safe.minX, safe.maxY - stage.maxY, stage.width, stage.height,
                        frame.minX - safe.minX, safe.maxY - frame.maxY, frame.width, frame.height
                    ]
                    let metadata = values.map { String(Int($0.rounded())) }.joined(separator: " ")
                        + " " + String(format: "%.3f", scene.entranceDuration) + "\n"
                    try? metadata.write(to: output.appendingPathComponent("layout-water.txt"), atomically: true, encoding: .utf8)
                }
                dismissNudge(animated: false)
            } else {
                lines.append("Water scene did not open")
            }
            preferences.language = originalLanguage
            preferences.blinkMotion = .hop
            if show(batch: ReminderBatch(main: .blink), preview: true, preferredScreen: screen), let sample = blink {
                let centered = abs(sample.windowFrame.midX - safe.midX) <= 1 &&
                    abs(sample.windowFrame.midY - safe.midY) <= 1
                lines.append("Blink stage is centered and click-through: \(centered && sample.passesPointerThrough)")
                var count = 0
                var retainedFocus = frontmost()
                let start = now
                let captureIndices = ProbeCapture.frameIndices(count: 100, keepAll: keepFrames)
                for index in 0..<100 {
                    let delay = start + Double(index) / 30 - now
                    if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
                    retainedFocus = retainedFocus && frontmost() && NSApp.keyWindow == nil && rest == nil
                    if captureIndices.contains(index) {
                        let name = String(format: "blink-%03d.png", index)
                        if sample.capture(to: output.appendingPathComponent(name)) { count += 1 }
                    }
                }
                lines.append("Blink captured \(count) frames and kept editor frontmost: \(retainedFocus && count == captureIndices.count)")
                let closeLimit = start + Reminder.blink.presentationSeconds + 0.5
                while sample.isVisible && now < closeLimit { try? await Task.sleep(for: .milliseconds(40)) }
                lines.append("Blink closed on its own: \(!sample.isVisible)")
            } else {
                lines.append("Blink did not open")
            }

            let staticBlink = BlinkPresentation(screen: screen, art: art, motion: false, style: .hop, preview: true)
            staticBlink.show()
            try? await Task.sleep(for: .milliseconds(180))
            let staticCapture = staticBlink.capture(to: output.appendingPathComponent("blink-static.png"))
            staticBlink.close()
            lines.append("Reduced-motion blink rendered: \(staticCapture)")

            for style in [BlinkMotion.rise, .sway] {
                let sample = BlinkPresentation(screen: screen, art: art, motion: true, style: style, preview: true)
                sample.show()
                var captured = 0
                var retainedFocus = frontmost()
                let start = now
                let captureIndices = ProbeCapture.frameIndices(count: 100, keepAll: keepFrames)
                for index in 0..<100 {
                    let delay = start + Double(index) / 30 - now
                    if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
                    retainedFocus = retainedFocus && frontmost() && NSApp.keyWindow == nil
                    if captureIndices.contains(index) {
                        let name = String(format: "blink-%@-%03d.png", style.rawValue, index)
                        if sample.capture(to: output.appendingPathComponent(name)) { captured += 1 }
                    }
                }
                sample.close()
                lines.append("Blink style \(style.rawValue) rendered: \(captured == captureIndices.count && retainedFocus)")
            }
            preferences.blinkMotion = .rotate

            preferences.restScene = .hills
            preferences.setBreakSeconds(7, for: .look)
            beginRest(batch: ReminderBatch(main: .look), screen: screen, recordReminder: false)
            try? await Task.sleep(for: .milliseconds(500))
            let shortStride = rest?.progressFoxStrideDuration
            if let rest {
                lines.append("Custom eye break duration used by the countdown: \(rest.timing.duration == 7)")
                lines.append("Rest panel became key: \(rest.hasKeyboard)")
                lines.append("Rest rendered: \(rest.capture(to: output.appendingPathComponent("rest.png")))")
                lines.append("Rest covers the screen above the menu bar: \(rest.coversScreenAboveMenuBar)")
                let initial = rest.timing.secondsRemaining(at: now)
                let foxFrames = await captureProgressFox(rest, in: output, prefix: "rest-progress-fox")
                lines.append("Rest progress fox cycles through all three poses: \(foxFrames == 3)")
                let subsequent = rest.timing.secondsRemaining(at: now)
                let countdownCapture = rest.capture(to: output.appendingPathComponent("rest-countdown.png"))
                lines.append("Rest countdown decreased with the running deadline: \(subsequent < initial && countdownCapture) [\(initial) -> \(subsequent)]")
                rest.postEscapeForProbe()
                try? await Task.sleep(for: .milliseconds(100))
            } else {
                lines.append("Rest panel missing")
            }
            lines.append("Rest closed on Escape: \(rest == nil && fadingRest == nil)")
            lines.append("Synthetic editor frontmost after Escape: \(frontmost())")
            if rest == nil && frontmost() {
                try? Data().write(to: output.appendingPathComponent("escaped.flag"), options: .atomic)
            }
            try? await Task.sleep(for: .milliseconds(350))
            beginRest(batch: ReminderBatch(main: .look), screen: screen, duration: 1, recordReminder: false)
            try? await Task.sleep(for: .milliseconds(1_350))
            lines.append("Rest closed on its own and returned to editor: \(rest == nil && fadingRest == nil && frontmost())")

            for scene in [RestScene.shore, .grove] {
                preferences.restScene = scene
                beginRest(batch: ReminderBatch(main: .look), screen: screen, recordReminder: false)
                try? await Task.sleep(for: .milliseconds(300))
                let captured = rest?.capture(to: output.appendingPathComponent("rest-\(scene.rawValue).png")) == true
                lines.append("Rest illustration \(scene.rawValue) rendered: \(captured && scene.illustration != nil)")
                endRest(animated: false, countBreak: false)
                try? await Task.sleep(for: .milliseconds(120))
            }
            lines.append("Rest illustration hills loaded: \(RestScene.hills.illustration != nil)")
            preferences.setBreakSeconds(20, for: .look)
            preferences.language = .english
            preferences.setBreakSeconds(145, for: .stand)
            beginRest(batch: combined, screen: screen, recordReminder: false)
            try? await Task.sleep(for: .milliseconds(350))
            let standCaptured = rest?.capture(to: output.appendingPathComponent("rest-stand-english.png")) == true
            lines.append("English standing break rendered: \(standCaptured)")
            lines.append("Custom standing break duration used by the countdown: \(rest?.timing.duration == 145)")
            let standingStride = rest?.progressFoxStrideDuration
            var standingFoxFrames = 0
            if let rest {
                standingFoxFrames = await captureProgressFox(rest, in: output, prefix: "standing-progress-fox")
            }
            let slower = standingFoxFrames == 3 && shortStride == 0.48
                && standingStride.map { $0 > 0.48 && $0 < 0.72 } == true
                && FoxProgressTrack.strideDuration(for: 300) == 0.72
                && FoxProgressTrack.strideDuration(for: 3_600) == 0.72
            lines.append("Rest progress fox slows down on longer breaks: \(slower)")
            endRest(animated: false, countBreak: false)
            preferences.setBreakSeconds(300, for: .stand)
            preferences.language = .chinese
            beginRest(batch: ReminderBatch(main: .stand), screen: screen, recordReminder: false)
            try? await Task.sleep(for: .milliseconds(350))
            let chineseStanding = rest?.capture(to: output.appendingPathComponent("rest-stand-chinese.png")) == true
            lines.append("Chinese standing break rendered: \(chineseStanding)")
            endRest(animated: false, countBreak: false)
            preferences.language = originalLanguage
            let still = RestPresentation(batch: combined, screen: screen, art: art, duration: 20,
                                         scene: .plain, motion: false, ended: { _ in })
            still.show()
            try? await Task.sleep(for: .milliseconds(200))
            let stillCaptured = still.captureProgressFox(to: output.appendingPathComponent("rest-progress-fox-static.png"))
            lines.append("Reduced-motion progress fox uses a still pose: \(stillCaptured && still.progressFoxStrideDuration == nil)")
            still.close(animated: false)
            let systemAppearance = NSApp.appearance
            NSApp.appearance = NSAppearance(named: .darkAqua)
            beginRest(batch: ReminderBatch(main: .look), screen: screen, recordReminder: false)
            try? await Task.sleep(for: .milliseconds(300))
            let darkSceneCaptured = rest?.capture(to: output.appendingPathComponent("rest-dark.png")) == true
            endRest(animated: false, countBreak: false)
            _ = show(batch: ReminderBatch(main: .look), forcedEdge: .right, demo: true,
                     preferredScreen: screen, samplePointer: pointer)
            try? await Task.sleep(for: .seconds((nudge?.entranceDuration ?? 0) + 0.22))
            let darkCardCaptured = nudge?.captureCard(to: output.appendingPathComponent("card-dark.png")) == true
            dismissNudge(animated: false)
            NSApp.appearance = systemAppearance
            lines.append("Dark illustration and callout rendered: \(darkSceneCaptured && darkCardCaptured)")
            preferences.restScene = .rotate
            let interrupted = await verifyInterruptedBreaks(on: screen)
            lines.append("Manual rest preserves an unconfirmed water reminder: \(interrupted.waterPreserved)")
            lines.append("Early focus loss leaves the break pending: \(interrupted.focusLossCancels)")
            lines.append("Upper-center shoulder break waits for consent, renders cues, and closes: \(await verifyShoulders(on: screen, output: output))")
            lines.append("AirPods cue stays visible for six seconds and yields to the timed guide: \(await verifyHeadphonePresentation(output: output))")

            openSettings()
            try? await Task.sleep(for: .milliseconds(250))
            let settingsCaptured = settings?.contentView.map {
                ProbeCapture.view($0, to: output.appendingPathComponent("settings.png"))
            } ?? false
            lines.append("Settings rendered: \(settingsCaptured)")
            lines.append("AirPods Pro icon and compatibility details open: \(await verifyAirPodsSettingsButton(output: output))")
            let expectedTitle = Copy.chinese ? "歇哈嘛设置" : "Rest a Bit Settings"
            lines.append("Settings title matches: \(settings?.title == expectedTitle) [\(expectedTitle)]")
            if let window = settings, let host = window.contentView {
                let fixtureURL = output.appendingPathComponent("Fixture.app")
                let sheet = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 180, height: 80),
                                     styleMask: [.titled], backing: .buffered, defer: false)
                window.beginSheet(sheet, completionHandler: nil)
                try? await Task.sleep(for: .milliseconds(100))
                window.endSheet(sheet)
                addExcludedAppAfterSheet(fixtureURL)
                addExcludedAppAfterSheet(fixtureURL)
                try? await Task.sleep(for: .milliseconds(350))
                let expectedID = Bundle(url: fixtureURL)?.bundleIdentifier
                let updated = expectedID != nil && preferences.excluded.count == 1 &&
                    preferences.excluded.first?.id == expectedID && window.attachedSheet == nil
                var captured = false
                var runningMenuVerified = false
                if let scroll = ProbeCapture.scrollView(in: host), let document = scroll.documentView {
                    let origin = scroll.contentView.bounds.origin
                    let bottom = document.isFlipped ? max(0, document.frame.height - scroll.contentView.bounds.height) : 0
                    scroll.contentView.scroll(to: CGPoint(x: origin.x, y: bottom))
                    scroll.reflectScrolledClipView(scroll.contentView)
                    try? await Task.sleep(for: .milliseconds(150))
                    captured = ProbeCapture.view(host, to: output.appendingPathComponent("settings-excluded.png"))
                    if let expectedID {
                        runningMenuVerified = await verifyRunningAppMenu(in: host, fixtureID: expectedID)
                    }
                    scroll.contentView.scroll(to: origin)
                    scroll.reflectScrolledClipView(scroll.contentView)
                }
                lines.append("Excluded app appears after sheet closes without reopening settings: \(updated && captured)")
                lines.append("Running app menu adds the fixture and filters existing exclusions: \(runningMenuVerified)")
                let syntheticHelper = fixtureURL.appendingPathComponent("Contents/Frameworks/Fixture Helper.app", isDirectory: true)
                let identity = ForegroundIdentity(bundleIdentifier: "example.invalid.helper", locations: [syntheticHelper])
                let unrelated = ForegroundIdentity(bundleIdentifier: "example.invalid.helper", locations: [])
                let iconAndMatching = preferences.excluded.first.map { exclusion in
                    let olderExclusion = ExcludedApp(id: exclusion.id, name: exclusion.name)
                    return exclusion.applicationIcon != nil && identity.matches(exclusion)
                        && identity.matches(olderExclusion) && !unrelated.matches(exclusion)
                } ?? false
                lines.append("Excluded icon and nested helper matching verified: \(iconAndMatching)")
            }
            settings?.setContentSize(NSSize(width: 480, height: settings?.contentView?.frame.height ?? 660))
            preferences.excluded.append(ExcludedApp(
                id: "local.restabit.demo-long-name",
                name: "Sample Application with an Unusually Long Name for Checking English Settings Layout at the Minimum Window Width"
            ))
            for language in [AppLanguage.english, .chinese] {
                preferences.language = language
                try? await Task.sleep(for: .milliseconds(150))
                let title = language == .chinese ? "歇哈嘛设置" : "Rest a Bit Settings"
                let quit = language == .chinese ? "退出歇哈嘛" : "Quit Rest a Bit"
                let logo = language == .chinese ? "歇哈嘛" : "Rest a Bit"
                let verified = settings?.title == title && menu.items.last?.title == quit
                    && item?.button?.image?.accessibilityDescription == logo && item?.button?.toolTip != Copy.name
                let captured = settings?.contentView.map {
                    ProbeCapture.view($0, to: output.appendingPathComponent("settings-\(language.rawValue).png"))
                } ?? false
                lines.append("Live language \(language.rawValue) updated: \(verified && captured)")
            }
            preferences.language = .system
            let originalAppearance = NSApp.appearance
            NSApp.appearance = NSAppearance(named: .darkAqua)
            preferences.showMenuBarProgress = true
            try? await Task.sleep(for: .milliseconds(150))
            let darkProgressSettings = settings?.contentView.map {
                ProbeCapture.view($0, to: output.appendingPathComponent("settings-progress-dark.png"))
            } ?? false
            lines.append("Enabled menu-bar progress settings rendered in dark mode: \(darkProgressSettings)")
            preferences.showMenuBarProgress = false
            NSApp.appearance = originalAppearance
            let settingsFrame = settings?.frame
            settings?.close()
            let released = settings == nil
            openSettings()
            lines.append("Closed settings rebuilds at the same position: \(released && settings?.frame == settingsFrame)")
            settings?.close()
            var aboutRendered = true
            for language in [AppLanguage.chinese, .english] {
                preferences.language = language
                let title = language == .chinese ? "关于歇哈嘛" : "About Rest a Bit"
                guard let menuItem = menu.items.first(where: { $0.title == title }), let action = menuItem.action,
                      NSApp.sendAction(action, to: menuItem.target, from: menuItem), let aboutWindow else {
                    aboutRendered = false
                    break
                }
                try? await Task.sleep(for: .milliseconds(150))
                let captured = aboutWindow.contentView.map {
                    ProbeCapture.view($0, to: output.appendingPathComponent("about-\(language.rawValue).png"))
                } ?? false
                aboutRendered = aboutRendered && aboutWindow.title == title && aboutWindow.isVisible && captured
            }
            aboutWindow?.close()
            lines.append("About opens from the menu, updates language and closes: \(aboutRendered && aboutWindow == nil)")
            lines.append("AirPods test reports monitoring pause and clears the message on retry: \(await verifyAirPodsTestInterruption(output: output))")
            let report = lines.joined(separator: "\n") + "\n"
            try? report.write(to: output.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }
}
#endif
