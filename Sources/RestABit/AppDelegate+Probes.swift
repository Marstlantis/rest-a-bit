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
                    let shown = show(batch: ReminderBatch(main: kind), origin: .preview,
                                     forcedEdge: edges[cycle % edges.count], preferredScreen: screen, samplePointer: pointer)
                    guard shown else {
                        probe.sample("failed-\(label)")
                        continue
                    }
                    if kind == .pelvicFloor { startPractice() }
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
                    dismissPractice()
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

    @discardableResult
    func makeReminderDue(_ reminder: Reminder) -> TimeInterval {
        let rules = Dictionary(uniqueKeysWithValues: Reminder.allCases.map {
            ($0, ReminderRule(enabled: $0 == reminder, minutes: 1))
        })
        let time = now
        schedule = ReminderSchedule(rules: rules)
        schedule.advance(to: time - 60, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time, idle: 0, excluded: false, resting: false)
        return time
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
            lines.append("A resumed sample discards a stale walk and preserves wear verification: \(HeadphoneMotionMonitor.verifySignalGap())")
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
            lines += await captureAnimations(on: screen, in: output, keepFrames: keepFrames, frontmost: frontmost)
            lines += await verifyRest(on: screen, output: output, frontmost: frontmost)
            lines.append("Interrupted invitation stays pending and completed manual practice counts: \(verifyPracticeOutcomes(on: screen))")
            lines.append("Centered shoulder break waits for consent, renders cues, and closes: \(await verifyShoulders(on: screen, output: output))")
            lines.append("AirPods cue stays visible for six seconds and yields to the timed guide: \(await verifyHeadphonePresentation(output: output))")
            lines.append("Walking dismisses standing, preserves the eye reminder and shows the reset: \(verifyWalkingReset(screen: screen, output: output))")
            lines.append("Menu and hover distinguish timed inactivity and headphone status: \(verifyIdleStatus())")
            lines += await verifySettings(output: output)
            let report = lines.joined(separator: "\n") + "\n"
            try? report.write(to: output.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }
}
#endif
