import Foundation

public struct ReminderSchedule {
    public enum Presentation: Equatable {
        case scheduled(ReminderBatch)
        case headphoneMovement
    }

    public enum Origin {
        case scheduled, manual, preview

        public func invitationSeconds(for exercise: Reminder) -> TimeInterval? {
            switch self {
            case .scheduled: exercise.presentationSeconds
            case .manual: 60
            case .preview: nil
            }
        }
    }
    public enum Outcome { case completed, skipped, timedOut, snoozed, interrupted }

    private static let breakMergeWindow: TimeInterval = 30
    private static let snoozeDuration: TimeInterval = 5 * 60
    private static let blinkBreakWindow: TimeInterval = 120
    private static let waterConflictWindow: TimeInterval = 30
    private static let waterGapAfterHeadsUp: TimeInterval = 40
    private static let waterGapAfterRest: TimeInterval = 25
    private static let shoulderGapAfterRest: TimeInterval = 120
    private static let roomBetweenShortBreaks: TimeInterval = 30
    public static let presentationGap: TimeInterval = 6
    private static let gracePeriod: TimeInterval = 30
    public static let idlePauseAfter: TimeInterval = 120
    private static let longIdleGraceAfter: TimeInterval = 600
    private static let longViewing: TimeInterval = 600
    private static let backlogGap: TimeInterval = 60
    private static let relatedCueWindow: TimeInterval = 60
    private static let longAbsence: TimeInterval = 3_600
    public private(set) var rules: [Reminder: ReminderRule]
    public private(set) var pausedUntil: TimeInterval?
    public private(set) var isIdle = false
    private var elapsed: [Reminder: TimeInterval] = [:]
    private var snoozedUntil: [Reminder: TimeInterval] = [:]
    private var editedUntil: [Reminder: TimeInterval] = [:]
    private var previousTick: TimeInterval?
    private var previouslyCounting = false
    private var lastNonInputActivity: TimeInterval?
    private var suspendedAt: Date?
    private var workDay: DateInterval?
    private var needsReentryGrace = false
    private var skippedBlinks = 0
    private var eligibleAfter: TimeInterval = 0
    private var waterDeferredUntil: TimeInterval = 0
    private var shoulderDeferredUntilWork: TimeInterval?
    private var presentationSuppressed = false
    private var fullScreenWork: TimeInterval = 0
    private var firstMinuteEndsAt: TimeInterval = 0
    private var backlog: Set<Reminder> = []
    private var backlogWait: TimeInterval = 0
    private var headphoneQuietUntil: TimeInterval = 0
    public var isCountingInFullScreen: Bool { presentationSuppressed && previouslyCounting }

    public init(rules: [Reminder: ReminderRule] = [:]) {
        self.rules = Dictionary(uniqueKeysWithValues: Reminder.allCases.map {
            ($0, rules[$0] ?? $0.defaultRule)
        })
    }

    public mutating func update(_ rule: ReminderRule, for reminder: Reminder, now: TimeInterval? = nil) {
        guard let old = rules[reminder], old != rule else { return }
        rules[reminder] = rule
        backlog.remove(reminder)
        if old.enabled != rule.enabled {
            finish(ReminderBatch(main: reminder))
        } else if rule.enabled && snoozedUntil[reminder] == nil {
            let overdue = elapsed[reminder, default: 0] >= rule.seconds
            editedUntil[reminder] = overdue ? (now ?? previousTick ?? 0) + Self.gracePeriod : nil
        }
    }

    // Sleep, screen sleep and locking may overlap. Only the first event starts the absence.
    public mutating func suspend(at date: Date) {
        guard suspendedAt == nil else { return }
        // Reading before a lock is not part of the confirmed absence.
        suspendedAt = date
        previousTick = nil
        previouslyCounting = false
        resetShortCycles()
        fullScreenWork = 0
    }

    public static func isIdle(at now: TimeInterval, inputIdle: TimeInterval,
                              verifiedMovementAt: TimeInterval?, displayAwake: Bool = false) -> Bool {
        guard !displayAwake, inputIdle >= idlePauseAfter else { return false }
        guard let verifiedMovementAt else { return true }
        return now - verifiedMovementAt >= idlePauseAfter
    }

    public mutating func advance(to now: TimeInterval, idle: TimeInterval, excluded: Bool, resting: Bool,
                                 date: Date? = nil, verifiedMovementAt: TimeInterval? = nil,
                                 fullScreen: Bool = false, displayAwake: Bool = false) {
        // Use civil time only for a day boundary or an absence spanning sleep. All work
        // intervals, snoozes and presentation deadlines use the monotonic clock.
        if let date {
            if let day = workDay, date < day.start || date >= day.end { reset() }
            if workDay == nil { workDay = Calendar.current.dateInterval(of: .day, for: date) }
            if let start = suspendedAt {
                if date.timeIntervalSince(start) >= Self.longAbsence { resetAllCycles() }
                suspendedAt = nil
            }
        }
        guard suspendedAt == nil else { return }
        let interval = previousTick.map { max(0, now - $0) } ?? 0
        previousTick = now
        let wasViewingInFullScreen = isCountingInFullScreen
        let suppress = excluded || fullScreen
        if presentationSuppressed && !suppress { needsReentryGrace = true }
        presentationSuppressed = suppress
        if let end = pausedUntil, now >= end {
            pausedUntil = nil
            previouslyCounting = false
        }
        let viewing = displayAwake && !excluded && pausedUntil == nil && !resting
        isIdle = Self.isIdle(at: now, inputIdle: idle, verifiedMovementAt: verifiedMovementAt,
                             displayAwake: viewing)
        // Input silence can only pause work. Recent viewing, movement and breaks
        // keep the return grace period from counting time spent at the screen.
        if viewing || resting {
            lastNonInputActivity = now
        } else if let verifiedMovementAt {
            lastNonInputActivity = max(lastNonInputActivity ?? verifiedMovementAt, verifiedMovementAt)
        }
        if isIdle, idle >= Self.longIdleGraceAfter,
           now - (lastNonInputActivity ?? -.infinity) >= Self.longIdleGraceAfter {
            needsReentryGrace = true
        }
        let counting = !isIdle && !excluded && (!fullScreen || viewing) && pausedUntil == nil && !resting
        if counting && needsReentryGrace {
            eligibleAfter = now + Self.gracePeriod
            needsReentryGrace = false
        }
        if counting && previouslyCounting {
            backlogWait = max(0, backlogWait - interval)
            if wasViewingInFullScreen { fullScreenWork += interval }
            for reminder in Reminder.allCases where rules[reminder]?.enabled == true {
                elapsed[reminder, default: 0] += interval
            }
        }
        if counting && !fullScreen && fullScreenWork > 0 {
            // Only spread reminders that actually accumulated during a long
            // protected viewing session. Fresh reminders keep their own cadence.
            if fullScreenWork >= Self.longViewing {
                firstMinuteEndsAt = now + Self.backlogGap
                backlog = Set(Reminder.allCases.filter { $0 != .blink && timeLeft(for: $0, now: now) == 0 })
                backlogWait = 0
            }
            fullScreenWork = 0
        }
        previouslyCounting = counting
    }

    public mutating func setPause(until: TimeInterval?) {
        pausedUntil = until
        previouslyCounting = false
    }

    public mutating func reset() {
        resetAllCycles()
        previousTick = nil
        previouslyCounting = false
        lastNonInputActivity = nil
        isIdle = false
        suspendedAt = nil
        workDay = nil
        needsReentryGrace = false
        presentationSuppressed = false
        eligibleAfter = 0
    }

    private mutating func resetShortCycles() {
        finish(ReminderBatch(main: .look, included: [.look, .stand, .blink]))
        needsReentryGrace = true
    }

    private mutating func resetAllCycles() {
        elapsed.removeAll()
        snoozedUntil.removeAll()
        editedUntil.removeAll()
        skippedBlinks = 0
        waterDeferredUntil = 0
        shoulderDeferredUntilWork = nil
        fullScreenWork = 0
        firstMinuteEndsAt = 0
        backlog.removeAll()
        backlogWait = 0
        headphoneQuietUntil = 0
    }

    public mutating func finish(_ batch: ReminderBatch) {
        for reminder in batch.included {
            backlog.remove(reminder)
            elapsed[reminder] = 0
            snoozedUntil[reminder] = nil
            editedUntil[reminder] = nil
            if reminder == .blink { skippedBlinks = 0 }
            if reminder == .water { waterDeferredUntil = 0 }
            if reminder == .shoulders { shoulderDeferredUntilWork = nil }
        }
    }

    public mutating func resetStandingAfterWalking() {
        finish(ReminderBatch(main: .stand))
    }

    public mutating func resolve(_ batch: ReminderBatch, as outcome: Outcome, now: TimeInterval,
                                 origin: Origin = .scheduled) {
        guard origin == .scheduled || (origin == .manual && outcome == .completed) else { return }
        switch outcome {
        case .interrupted: return
        case .snoozed: snooze(batch, now: now)
        case .skipped, .timedOut: finish(batch)
        case .completed:
            if batch.main == .shoulders { completeShoulderBreak(now: now) }
            else { finish(batch) }
        }
    }

    public mutating func snooze(_ batch: ReminderBatch, now: TimeInterval) {
        for reminder in batch.included {
            backlog.remove(reminder)
            snoozedUntil[reminder] = now + Self.snoozeDuration
        }
    }

    public func timeLeft(for reminder: Reminder, now: TimeInterval) -> TimeInterval? {
        guard let rule = rules[reminder], rule.enabled else { return nil }
        if let end = snoozedUntil[reminder] { return max(0, end - now) }
        let threshold = reminder == .shoulders ? max(rule.seconds, shoulderDeferredUntilWork ?? 0) : rule.seconds
        return max(0, threshold - elapsed[reminder, default: 0], (editedUntil[reminder] ?? now) - now)
    }

    public func nextScreenBreak(now: TimeInterval) -> (Reminder, TimeInterval)? {
        screenBreak(stand: timeLeft(for: .stand, now: now), look: timeLeft(for: .look, now: now))
    }

    public func presentationDelay(for remaining: TimeInterval, now: TimeInterval, notBefore: TimeInterval = 0) -> TimeInterval {
        Self.delay(remaining, eligibleAfter: eligibleAfter, notBefore: notBefore, now: now)
    }

    public func nextScreenBreakProgress(now: TimeInterval, notBefore: TimeInterval = 0) -> Double? {
        snapshot(now: now).screenProgress(notBefore: notBefore)
    }

    public func next(now: TimeInterval) -> (Reminder, TimeInterval)? {
        snapshot(now: now).next
    }

    public mutating func notePresentation(_ reminder: Reminder, now: TimeInterval, entranceAt: TimeInterval? = nil) {
        eligibleAfter = max(eligibleAfter, firstMinuteEndsAt)
        if backlog.remove(reminder) != nil, !backlog.isEmpty {
            backlogWait = Self.backlogGap
        }
        if reminder == .shoulders { headphoneQuietUntil = now + Self.relatedCueWindow }
        if reminder.usesEdgeEntrance || reminder == .shoulders {
            deferNearbyWater(now: entranceAt ?? now, gap: Self.waterGapAfterHeadsUp)
        }
        let blinkWindow: TimeInterval = switch reminder {
        case .look, .stand: screenBreakWindow(Self.blinkBreakWindow, for: reminder)
        case .pelvicFloor: Reminder.pelvicFloor.presentationSeconds
        case .shoulders: Reminder.shoulders.presentationSeconds
        default: Self.waterConflictWindow
        }
        if reminder != .blink, let blink = timeLeft(for: .blink, now: now), blink <= blinkWindow {
            // With no screen reminders there is no card to carry the deferred cue.
            if skippedBlinks > 0 && nextScreenBreak(now: now) == nil { return }
            let skipped = skippedBlinks
            finish(ReminderBatch(main: .blink))
            skippedBlinks = min(2, skipped + 1)
        }
    }

    public mutating func takeBlinkCue(for reminder: Reminder) -> Bool {
        guard reminder.usesEdgeEntrance, skippedBlinks >= 2 else { return false }
        finish(ReminderBatch(main: .blink))
        return true
    }

    public func screenBreak(starting reminder: Reminder) -> ReminderBatch {
        if reminder == .stand, rules[.look]?.enabled == true {
            return ReminderBatch(main: .stand, included: [.stand, .look])
        }
        return ReminderBatch(main: reminder)
    }

    public mutating func completeScreenBreak(_ batch: ReminderBatch, elapsed: TimeInterval,
                                             eyeBreakDuration: TimeInterval, now: TimeInterval) {
        finish(ReminderBatch(main: batch.main))
        if batch.main == .stand, batch.included.contains(.look),
           rules[.look]?.enabled == true, elapsed >= eyeBreakDuration {
            finish(ReminderBatch(main: .look))
        }
        if batch.main.usesEdgeEntrance { deferNearbyShoulderReminder(now: now) }
        deferNearbyWater(now: now, gap: Self.waterGapAfterRest)
    }

    public mutating func completeShoulderBreak(now: TimeInterval) {
        finish(ReminderBatch(main: .shoulders))
        deferNearbyWater(now: now, gap: Self.waterGapAfterRest)
    }

    private mutating func deferNearbyShoulderReminder(now: TimeInterval) {
        // A screen break can postpone this round once, but never starts a new 150-minute round.
        guard shoulderDeferredUntilWork == nil, snoozedUntil[.shoulders] == nil,
              let remaining = timeLeft(for: .shoulders, now: now), remaining < Self.shoulderGapAfterRest else { return }
        let nextScreenBreak = nextScreenBreak(now: now)?.1 ?? .infinity
        let clearWindow = nextScreenBreak - Self.breakMergeWindow - Reminder.shoulders.presentationSeconds
        let gap = min(Self.shoulderGapAfterRest, clearWindow)
        if gap > remaining { shoulderDeferredUntilWork = elapsed[.shoulders, default: 0] + gap }
    }

    private mutating func deferNearbyWater(now: TimeInterval, gap: TimeInterval) {
        guard let water = timeLeft(for: .water, now: now), water <= Self.waterConflictWindow else { return }
        waterDeferredUntil = max(waterDeferredUntil, now + gap)
    }

    private func screenBreakWindow(_ length: TimeInterval, for reminder: Reminder) -> TimeInterval {
        // A short interval still leaves room for another reminder between screen breaks.
        guard let period = rules[reminder]?.seconds else { return length }
        return min(length, period - Self.roomBetweenShortBreaks)
    }
}

extension ReminderSchedule {
    /// A read-only decision for one point in time. Never carry it across a
    /// change of settings, a walk reset, a presentation or another tick.
    public struct Snapshot {
        public let now: TimeInterval
        public let next: (Reminder, TimeInterval)?
        public let screenBreak: (Reminder, TimeInterval)?
        public let standingRemaining: TimeInterval?
        public let due: ReminderBatch?
        fileprivate let screenPeriod: TimeInterval?
        fileprivate let eligibleAfter: TimeInterval
        fileprivate let canShow: Bool
        fileprivate let idleAtDesk: Bool
        fileprivate let ordinaryCueAllowed: Bool

        public func presentationDelay(for remaining: TimeInterval, notBefore: TimeInterval = 0) -> TimeInterval {
            ReminderSchedule.delay(remaining, eligibleAfter: eligibleAfter, notBefore: notBefore, now: now)
        }

        public func screenProgress(notBefore: TimeInterval = 0) -> Double? {
            guard let (_, remaining) = screenBreak, let screenPeriod else { return nil }
            let delay = presentationDelay(for: remaining, notBefore: notBefore)
            return min(1, max(0, 1 - delay / screenPeriod))
        }

        public func nextPresentation(idle: TimeInterval, allowsHeadphoneCue: Bool, testingHeadphoneCue: Bool = false,
                                     headphoneCueIsDue: @autoclosure () -> Bool) -> Presentation? {
            if let due { return .scheduled(due) }
            guard allowsHeadphoneCue, canShow, testingHeadphoneCue || ordinaryCueAllowed,
                  (idleAtDesk && idle >= ReminderSchedule.idlePauseAfter) ||
                    (next?.1 ?? .infinity) >= HeadphoneMovementReminder.presentationSeconds + ReminderSchedule.presentationGap,
                  headphoneCueIsDue() else { return nil }
            return .headphoneMovement
        }
    }

    private static func delay(_ remaining: TimeInterval, eligibleAfter: TimeInterval, notBefore: TimeInterval,
                              now: TimeInterval) -> TimeInterval {
        max(remaining, max(eligibleAfter, notBefore) - now)
    }

    // Disabled reminders are infinitely far away, never candidates for display.
    private func afterBacklog(_ reminder: Reminder, remaining: TimeInterval?) -> TimeInterval {
        guard let remaining else { return .infinity }
        return backlog.contains(reminder) ? max(remaining, backlogWait) : remaining
    }

    private func screenBreak(stand: TimeInterval?, look: TimeInterval?) -> (Reminder, TimeInterval)? {
        let standing = afterBacklog(.stand, remaining: stand)
        let eyes = afterBacklog(.look, remaining: look)
        if let stand, stand <= eyes + Self.breakMergeWindow { return (.stand, standing) }
        return eyes.isFinite ? (.look, eyes) : nil
    }

    public func snapshot(now: TimeInterval) -> Snapshot {
        let stand = timeLeft(for: .stand, now: now)
        let look = timeLeft(for: .look, now: now)
        let screen = screenBreak(stand: stand, look: look)
        func pending(_ reminder: Reminder) -> TimeInterval {
            afterBacklog(reminder, remaining: timeLeft(for: reminder, now: now))
        }
        func nearScreen(_ time: TimeInterval, within window: TimeInterval) -> Bool {
            guard let (edge, remaining) = screen else { return false }
            return remaining <= time + screenBreakWindow(window, for: edge)
        }

        // Compute dependencies once in priority order. A conflict hides a
        // candidate, but its own deadline still matters for related cues.
        let shoulderDue = pending(.shoulders)
        let shoulders = nearScreen(shoulderDue, within: Self.breakMergeWindow) ? .infinity : shoulderDue
        var water = max(pending(.water), waterDeferredUntil - now)
        if shoulders <= water + Reminder.shoulders.presentationSeconds ||
            (waterDeferredUntil == 0 && nearScreen(water, within: Self.waterConflictWindow)) {
            water = .infinity
        }
        var pelvic = pending(.pelvicFloor)
        if nearScreen(pelvic, within: PelvicPracticeTiming.duration) ||
            water <= pelvic + Reminder.pelvicFloor.presentationSeconds {
            pelvic = .infinity
        }
        var blink = pending(.blink)
        if nearScreen(blink, within: Self.blinkBreakWindow) || water <= blink + Self.waterConflictWindow ||
            pelvic <= blink + Reminder.pelvicFloor.presentationSeconds ||
            shoulders <= blink + Reminder.shoulders.presentationSeconds {
            blink = .infinity
        }

        var next = screen
        func consider(_ reminder: Reminder, _ time: TimeInterval) {
            if time < (next?.1 ?? .infinity) { next = (reminder, time) }
        }
        consider(.shoulders, shoulders)
        consider(.water, water)
        consider(.pelvicFloor, pelvic)
        consider(.blink, blink)

        let canShow = pausedUntil == nil && !presentationSuppressed && suspendedAt == nil && now >= eligibleAfter
        let due: ReminderBatch?
        if canShow, previouslyCounting, let (main, remaining) = next, remaining == 0 {
            if main == .stand, (editedUntil[.look] ?? now) <= now, let look,
               look <= (snoozedUntil[.look] == nil ? Self.breakMergeWindow : 0) {
                due = ReminderBatch(main: .stand, included: [.stand, .look])
            } else {
                due = ReminderBatch(main: main)
            }
        } else {
            due = nil
        }
        let period = screen.flatMap { reminder, _ in
            snoozedUntil[reminder] == nil ? rules[reminder]?.seconds : Self.snoozeDuration
        }
        let cueAllowed = now >= max(firstMinuteEndsAt, headphoneQuietUntil) &&
            (isIdle || shoulderDue > Self.relatedCueWindow)
        return Snapshot(now: now, next: next, screenBreak: screen, standingRemaining: stand, due: due,
                        screenPeriod: period, eligibleAfter: eligibleAfter, canShow: canShow,
                        idleAtDesk: isIdle, ordinaryCueAllowed: cueAllowed)
    }

    public func due(now: TimeInterval) -> ReminderBatch? { snapshot(now: now).due }

    public func nextPresentation(now: TimeInterval, idle: TimeInterval, allowsHeadphoneCue: Bool,
                                 testingHeadphoneCue: Bool = false,
                                 headphoneCueIsDue: @autoclosure () -> Bool) -> Presentation? {
        snapshot(now: now).nextPresentation(idle: idle, allowsHeadphoneCue: allowsHeadphoneCue,
                                           testingHeadphoneCue: testingHeadphoneCue,
                                           headphoneCueIsDue: headphoneCueIsDue())
    }
}
