import AppKit
import SwiftUI
import RestABitCore

@MainActor
final class PracticeClock: ObservableObject {
    @Published var timelineStart: TimeInterval?
    #if DEBUG
    var artworkBounds: CGRect?
    #endif
    private(set) var lastAnnouncement: String?

    func announce(_ message: String) {
        guard message != lastAnnouncement else { return }
        lastAnnouncement = message
        NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }
}

@MainActor
final class PracticePresentation {
    let reminder: Reminder
    let origin: ReminderSchedule.Origin
    private let card: DismissiblePanel
    private let host: NSHostingView<PracticeCard>
    private let clock = PracticeClock()
    private var shoulderSession: ShoulderRelaxationTiming.Session?

    init?(reminder: Reminder, screen: NSScreen, motion: Bool, origin: ReminderSchedule.Origin,
          start: @escaping () -> Void, next: @escaping () -> Void,
          snooze: @escaping () -> Void, dismiss: @escaping () -> Void) {
        let safe = screen.visibleFrame
        guard safe.width >= 308, safe.height >= 280 else { return nil }
        self.reminder = reminder
        self.origin = origin
        let width = min(374, safe.width - 24)
        let view = PracticeCard(clock: clock, reminder: reminder, width: width, imageSize: min(148, safe.height - 210),
                                motion: motion, scheduled: origin == .scheduled,
                                start: start, next: next, snooze: snooze, dismiss: dismiss)
        host = NSHostingView(rootView: view)
        let height = ceil(host.fittingSize.height)
        let frame = CGRect(x: safe.midX - width / 2, y: safe.midY - height / 2, width: width, height: height)
        card = DismissiblePanel(practiceFrame: frame, title: view.name, view: host, dismiss: dismiss)
        card.becomesKeyOnlyIfNeeded = false
    }

    var isRunning: Bool { clock.timelineStart != nil }

    func show() { card.orderFrontRegardless() }

    func refreshCopy() {
        card.title = host.rootView.name
        let updated = host.rootView
        host.rootView = updated
    }

    func start(at uptime: TimeInterval) {
        if reminder == .shoulders { shoulderSession = .init(startedAt: uptime) }
        clock.timelineStart = uptime
    }

    func advanceStep(at uptime: TimeInterval) {
        guard shoulderSession?.advance(at: uptime) != nil else { return }
        clock.timelineStart = shoulderSession?.timelineStart
    }

    private var endsAt: TimeInterval? {
        let duration = reminder == .shoulders ? ShoulderRelaxationTiming.duration : PelvicPracticeTiming.duration
        return clock.timelineStart.map { $0 + duration }
    }

    func closeDelay(at time: TimeInterval) -> TimeInterval? {
        endsAt.map { max(0, $0 + 2.5 - time) }
    }

    func outcome(_ requested: ReminderSchedule.Outcome, at now: TimeInterval) -> ReminderSchedule.Outcome {
        guard let end = endsAt, now >= end || requested == .completed else { return requested }
        // The closing message cannot make up for practice time skipped with Next.
        return shoulderSession?.endOutcome(at: min(now, end)) ?? .completed
    }

    func close() {
        card.close()
        card.escape = nil
        card.contentView = nil
    }

    #if DEBUG
    var isCompactAndNonactivating: Bool {
        guard let safe = card.screen?.visibleFrame else { return false }
        return safe.contains(card.frame) && !card.isKeyWindow && card.frame.width <= 374 &&
            abs(card.frame.midX - safe.midX) < 2 && abs(card.frame.midY - safe.midY) < 2
    }

    var isClosed: Bool { !card.isVisible }
    var debugAnnouncement: String? { clock.lastAnnouncement }
    var debugHasPoses: Bool { host.rootView.poses.hasPelvicPoses }
    var debugHasAllPoses: Bool { host.rootView.poses.hasAllPoses }
    func verifiesMirror(first: URL, second: URL) -> Bool {
        guard let bounds = clock.artworkBounds, bounds.width > 18, host.bounds.width > 0 else { return false }
        return ProbeCapture.mirroredPose(first, second, in: bounds.insetBy(dx: 9, dy: 9), cardWidth: host.bounds.width)
    }
    func debugSnooze() { host.rootView.snooze() }
    func debugHasDisplayedPose(_ step: ShoulderRelaxationTiming.Step) -> Bool {
        host.rootView.poses.hasDisplayed(step)
    }
    func debugStep(at uptime: TimeInterval) -> ShoulderRelaxationTiming.Step? {
        shoulderSession.map { ShoulderRelaxationTiming.cue(at: uptime - $0.timelineStart).step }
    }
    func capture(to file: URL) -> Bool {
        card.isVisible && ProbeCapture.stage(host, flipped: true, to: file)
    }
    #endif
}
