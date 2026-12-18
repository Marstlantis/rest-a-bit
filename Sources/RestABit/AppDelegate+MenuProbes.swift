#if DEBUG
import AppKit
import OSLog
import SwiftUI
import RestABitCore

@MainActor
extension AppDelegate {
    func verifyNativeFullScreen(fixturePID: pid_t, output: URL) async -> Bool {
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

        func waitForTick(_ condition: () -> Bool) async -> Bool {
            for _ in 0..<40 {
                tick(activatedApplication: app)
                if condition() { return true }
                try? await Task.sleep(for: .milliseconds(200))
            }
            return false
        }
        let originalSchedule = schedule
        defer { probeInputIdle = 0; schedule = originalSchedule }
        probeInputIdle = 7_200
        try? "enter".write(to: command, atomically: true, encoding: .utf8)
        let didEnter = await wait(for: "fullscreen")
        let detected = didEnter && pauseReason(for: app, refresh: true) == .fullScreen
        let held = detected && !show(batch: ReminderBatch(main: .look))
        try? "keep-display-awake".write(to: command, atomically: true, encoding: .utf8)
        let counting = await waitForTick { schedule.isCountingInFullScreen && !schedule.isIdle }
        let before = schedule.timeLeft(for: .stand, now: now) ?? -1
        try? await Task.sleep(for: .milliseconds(350))
        tick(activatedApplication: app)
        let advanced = (schedule.timeLeft(for: .stand, now: now) ?? before) < before
        preferences.pauseForFullScreen = false
        let canDisable = pauseReason(for: app, refresh: true) == nil
        preferences.pauseForFullScreen = true
        try? "exit".write(to: command, atomically: true, encoding: .utf8)
        let didExit = await wait(for: "windowed")
        try? await Task.sleep(for: .milliseconds(150))
        let windowedViewing = await waitForTick {
            let grace = schedule.presentationDelay(for: 0, now: now)
            return !schedule.isCountingInFullScreen && !schedule.isIdle && (20...30).contains(grace)
        }
        try? "release-display".write(to: command, atomically: true, encoding: .utf8)
        let stopped = await waitForTick { schedule.isIdle }
        let windowed = pauseReason(for: app, refresh: true) == nil
        let observations = [
            "entered=\(didEnter) detected=\(detected) held=\(held)",
            "counting=\(counting) advanced=\(advanced) toggle=\(canDisable)",
            "exited=\(didExit) windowed=\(windowed) graceWhileViewing=\(windowedViewing) released=\(stopped)"
        ]
        try? observations.joined(separator: "\n").write(to: output.appendingPathComponent("viewing-result.txt"),
                                                      atomically: true, encoding: .utf8)
        return held && counting && advanced && canDisable && didExit && windowedViewing && stopped && windowed
    }

    func verifyMenuBarProgress() -> Bool {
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
        updateStatusIcon(schedule.snapshot(now: time), suspended: false)
        guard statusFillStep == StatusIcon.fillSteps / 2, button.image?.isTemplate == true else { return false }
        let halfImage = button.image
        updateStatusIcon(schedule.snapshot(now: time), suspended: false)
        guard halfImage === button.image else { return false }

        schedule.advance(to: time + 30, idle: 0, excluded: false, resting: false)
        updateStatusIcon(schedule.snapshot(now: time + 30), suspended: true)
        guard halfImage === button.image && statusFillStep == StatusIcon.fillSteps / 2 else { return false }
        updateStatusIcon(schedule.snapshot(now: time + 30), suspended: false)
        guard statusFillStep == StatusIcon.fillSteps else { return false }

        schedule.snooze(ReminderBatch(main: .look), now: time + 30)
        updateStatusIcon(schedule.snapshot(now: time + 30), suspended: false)
        guard statusFillStep == 0 else { return false }
        schedule.update(ReminderRule(enabled: false, minutes: 1), for: .look)
        updateStatusIcon(schedule.snapshot(now: time + 30), suspended: false)
        return statusFillStep == nil && button.toolTip != Copy.name && button.image?.isTemplate == true
    }

    func verifyStatusHover() -> Bool {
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
        updateStatusHover(schedule.snapshot(now: time), suspended: false)
        guard button.toolTip == "Look away in 8 min" else { return false }
        updateStatusHover(schedule.snapshot(now: time), suspended: true)
        guard button.toolTip == "Reminders paused" else { return false }

        schedule.advance(to: time - 482, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time - 2, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time - 1, idle: 0, excluded: true, resting: false)
        schedule.advance(to: time, idle: 0, excluded: false, resting: false)
        updateStatusHover(schedule.snapshot(now: time), suspended: false)
        guard button.toolTip == "Look away in 30 sec" else { return false }
        updateStatusHover(schedule.snapshot(now: time + 29), suspended: false)
        guard button.toolTip == "Look away in 1 sec" else { return false }
        updateStatusHover(schedule.snapshot(now: time + 30), suspended: false)
        guard button.toolTip == "Look away now" else { return false }

        Copy.language = .chinese
        schedule = ReminderSchedule(rules: [.stand: ReminderRule(minutes: 3)])
        updateStatusHover(schedule.snapshot(now: time), suspended: false)
        guard button.toolTip == "3 分钟后站起来" else { return false }

        var closedForMenu = false
        let dismissMenu = Timer(timeInterval: 0.16, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.updateStatusHover(self.schedule.snapshot(now: time), suspended: false)
                closedForMenu = self.statusMenuIsOpen && button.toolTip == nil
                self.menu.cancelTracking()
            }
        }
        RunLoop.main.add(dismissMenu, forMode: .eventTracking)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: button)

        updateStatusHover(schedule.snapshot(now: time), suspended: false)
        return closedForMenu && !statusMenuIsOpen && button.toolTip == "3 分钟后站起来"
    }
}
#endif
