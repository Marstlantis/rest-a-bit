#if DEBUG
import AppKit
import OSLog
import SwiftUI
import RestABitCore

@MainActor
extension AppDelegate {
    private func verifyMergedTimeout(on screen: NSScreen, output: URL) async -> Bool {
        let original = schedule
        let originalNext = nextPresentation
        let language = Copy.language
        defer {
            cancelPresentation(cooldown: 0)
            schedule = original
            nextPresentation = originalNext
            Copy.language = language
        }
        let minute = ReminderRule(minutes: 1)
        let time = now
        schedule = ReminderSchedule(rules: [.look: minute, .stand: minute, .blink: minute])
        schedule.advance(to: time - 120, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time - 60, idle: 0, excluded: false, resting: false)
        guard let first = schedule.due(now: time - 60) else { return false }
        schedule.notePresentation(first.main, now: time - 60)
        schedule.resolve(first, as: .timedOut, now: time - 60)
        schedule.advance(to: time, idle: 0, excluded: false, resting: false)
        Copy.language = .english
        guard let batch = schedule.due(now: time), batch.included == [.stand, .look],
              show(batch: batch, preferredScreen: screen), let card = nudge else { return false }
        try? await Task.sleep(for: .seconds(card.entranceDuration + 0.35))
        guard card.cardTitle.contains("blink twice"), card.cardFitsLocalizedContent,
              card.captureCard(to: output.appendingPathComponent("merged-blink-english.png")) else { return false }
        Copy.language = .chinese
        card.refreshCopy()
        try? await Task.sleep(for: .milliseconds(180))
        guard card.cardTitle.contains("眨两哈眼"), card.cardFitsLocalizedContent,
              card.captureCard(to: output.appendingPathComponent("merged-blink-chinese.png")) else { return false }
        let limit = now + 11
        while nudge != nil && now < limit { try? await Task.sleep(for: .milliseconds(50)) }
        return nudge == nil && rest == nil && nextPresentation - now > 5
            && (schedule.timeLeft(for: .stand, now: now) ?? 0) > 58
            && (schedule.timeLeft(for: .look, now: now) ?? 0) > 58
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

    func verifyRest(on screen: NSScreen, output: URL, frontmost: () -> Bool) async -> [String] {
        var lines: [String] = []
        let originalLanguage = preferences.language
        let combined = ReminderBatch(main: .stand, included: [.stand, .look])
        let pointer = CGPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.midY)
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
        _ = show(batch: ReminderBatch(main: .look), forcedEdge: .right, mode: .demo,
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
        lines.append("Merged alert includes blink in both languages and retires both timers: \(await verifyMergedTimeout(on: screen, output: output))")
        return lines
    }
}
#endif
