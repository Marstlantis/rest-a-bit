#if DEBUG
import AppKit
import OSLog
import SwiftUI
import RestABitCore

@MainActor
extension AppDelegate {
    func verifyHeadphonePresentation(output: URL) async -> Bool {
        let originalSchedule = schedule
        let originalNextPresentation = nextPresentation
        let foreground = workspace.frontmostApplication?.processIdentifier
        defer {
            dismissHeadphoneNudge()
            dismissPractice()
            schedule = originalSchedule
            nextPresentation = originalNextPresentation
        }
        guard !preferences.headphoneMovementReminders, headphoneMonitor.status == .off,
              NSImage(systemSymbolName: "airpodspro", accessibilityDescription: nil) != nil else { return false }

        let time = makeReminderDue(.shoulders)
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
        guard activePractice?.reminder == .shoulders, activePractice?.origin == .scheduled, headphoneNudge == nil else { return false }
        dismissPractice()

        schedule.finish(ReminderBatch(main: .shoulders))
        let openedAt = now
        guard showHeadphoneNudge(), let longerCue = headphoneNudge else { return false }
        try? await Task.sleep(for: .milliseconds(4600))
        guard longerCue.hasVisibleContent,
              longerCue.capture(to: output.appendingPathComponent("headphones-movement-cue-hold.png")) else { return false }
        let closesBy = openedAt + HeadphoneMovementReminder.presentationSeconds + 0.6
        while longerCue.isVisible && now < closesBy { try? await Task.sleep(for: .milliseconds(40)) }
        return !longerCue.isVisible && headphoneNudge == nil && now - openedAt >= 5.8
            && nextPresentation - now > 5
    }

    func verifyAirPodsSettingsButton(output: URL) async -> Bool {
        let button = AirPodsSettingsButton(enabled: .constant(false), minutes: .constant(15), monitor: headphoneMonitor)
        let view = NSHostingView(rootView: button.frame(width: 90, height: 64))
        let anchor = NSPanel(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                             styleMask: [.titled], backing: .buffered, defer: false)
        anchor.contentView = view
        anchor.center()
        anchor.makeKeyAndOrderFront(nil)
        defer { anchor.close() }
        try? await Task.sleep(for: .milliseconds(120))

        let existingWindows = Set(NSApp.windows.map(\.windowNumber))
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        guard ProbeCapture.click(center, in: anchor) else { return false }
        try? await Task.sleep(for: .milliseconds(260))
        guard let popup = NSApp.windows.first(where: { $0.isVisible && !existingWindows.contains($0.windowNumber) }),
              let content = popup.contentView else { return false }
        let collapsedHeight = popup.frame.height
        let bounds = content.bounds
        let infoPoint = content.convert(CGPoint(x: bounds.maxX - 27,
                                                 y: content.isFlipped ? bounds.minY + 27 : bounds.maxY - 27),
                                        to: nil)
        guard ProbeCapture.view(content, to: output.appendingPathComponent("headphones-settings.png")),
              ProbeCapture.click(infoPoint, in: popup) else { return false }
        try? await Task.sleep(for: .milliseconds(260))
        return popup.frame.height > collapsedHeight + 70
            && ProbeCapture.view(content, to: output.appendingPathComponent("headphones-compatibility.png"))
    }

    func verifyWalkingReset(screen: NSScreen, output: URL) -> Bool {
        let originalSchedule = schedule
        let originalNext = nextPresentation
        let language = Copy.language
        let enabled = preferences.headphoneMovementReminders
        defer {
            cancelPresentation(cooldown: 0)
            preferences.headphoneMovementReminders = enabled
            Copy.language = language
            schedule = originalSchedule
            nextPresentation = originalNext
            menuNeedsUpdate(menu)
        }
        preferences.headphoneMovementReminders = true
        Copy.language = .chinese
        let time = now
        let rule = ReminderRule(minutes: 1)
        schedule = ReminderSchedule(rules: [.stand: rule, .look: rule])
        schedule.advance(to: time - 60, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time, idle: 0, excluded: false, resting: false)
        guard let batch = schedule.due(now: time), batch.included == [.stand, .look],
              show(batch: batch, preferredScreen: screen), let card = nudge else { return false }
        reveal(card)
        headphoneMonitor.showSyntheticWalkingStatus(.confirmed)
        menuNeedsUpdate(menu)
        guard let standing = menu.items.first(where: { $0.title == "站立倒计时 · 0:00" }) else { return false }
        menuWillOpen(menu)
        let walked = applyConfirmedWalk(at: now)
        menuDidClose(menu)
        guard nudge == nil, rest == nil, walked.standingRemaining == 60, walked.due?.main == .look,
              schedule.timeLeft(for: .stand, now: now) == 60,
              schedule.due(now: now) == ReminderBatch(main: .look),
              headphoneMonitor.lastWalkReset != nil,
              standing.title == "站立倒计时 · 1:00" else { return false }

        let content = AirPodsMovementSettings(enabled: .constant(true), minutes: .constant(15),
                                              monitor: headphoneMonitor)
            .background(Color(nsColor: .windowBackgroundColor))
        let host = NSHostingView(rootView: content)
        host.frame.size = host.fittingSize
        return ProbeCapture.view(host, to: output.appendingPathComponent("walking-reset.png"))
    }

    func verifyIdleStatus() -> Bool {
        let originalSchedule = schedule
        let originalLanguage = Copy.language
        let enabled = preferences.headphoneMovementReminders
        defer {
            preferences.headphoneMovementReminders = enabled
            Copy.language = originalLanguage
            schedule = originalSchedule
            tick()
            menuNeedsUpdate(menu)
        }
        preferences.headphoneMovementReminders = true
        Copy.language = .chinese
        headphoneMonitor.configure(enabled: true, availableAtDesk: false)
        let time = now
        schedule.advance(to: time, idle: 180, excluded: false, resting: false)
        updateStatusHover(schedule.snapshot(now: time), suspended: true)
        menuNeedsUpdate(menu)
        let titles = menu.items.map(\.title)
        return titles.contains("空闲中，定时提醒已暂停") && titles.contains("AirPods 活动提醒 · 已暂停")
            && item?.button?.toolTip == "空闲中，定时提醒已暂停\nAirPods 活动提醒 · 已暂停"
    }

    func verifyAirPodsTestInterruption(output: URL) async -> Bool {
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
}
#endif
