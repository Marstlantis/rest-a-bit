import Foundation

public enum Reminder: String, CaseIterable, Codable, Hashable {
    case look, water, stand, blink, pelvicFloor, shoulders

    public var defaultMinutes: Int {
        switch self {
        case .look: 20
        case .water: 40
        case .stand: 30
        case .blink: 10
        case .pelvicFloor: 120
        case .shoulders: 150
        }
    }

    public var presentationSeconds: Double {
        switch self {
        case .look: 20
        case .water: 12
        case .stand: 300
        case .blink: 3.4
        case .pelvicFloor: 12
        case .shoulders: 12
        }
    }

    public var defaultRule: ReminderRule {
        ReminderRule(enabled: self != .pelvicFloor && self != .shoulders, minutes: defaultMinutes)
    }

    public var usesEdgeEntrance: Bool { self == .look || self == .stand }

    static let priority: [Reminder] = [.stand, .look, .shoulders, .water, .pelvicFloor, .blink]
}

public struct ReminderRule: Codable, Equatable {
    public var enabled: Bool
    public var minutes: Int

    public init(enabled: Bool = true, minutes: Int) {
        self.enabled = enabled
        self.minutes = minutes
    }

    var seconds: TimeInterval { Double(max(1, min(minutes, 240))) * 60 }
}

public struct ReminderBatch: Equatable {
    public let main: Reminder
    public let included: [Reminder]

    public init(main: Reminder, included: [Reminder]? = nil) {
        self.main = main
        self.included = included ?? [main]
    }
}

public struct ReminderSchedule {
    public enum Presentation: Equatable {
        case scheduled(ReminderBatch)
        case headphoneMovement
    }

    private static let breakMergeWindow: TimeInterval = 30
    private static let snoozeDuration: TimeInterval = 5 * 60
    private static let blinkBreakWindow: TimeInterval = 120
    private static let waterConflictWindow: TimeInterval = 30
    private static let waterGapAfterHeadsUp: TimeInterval = 40
    private static let waterGapAfterRest: TimeInterval = 25
    private static let shoulderGapAfterRest: TimeInterval = 120
    private static let roomBetweenShortBreaks: TimeInterval = 30
    private static let headphoneCueGap: TimeInterval = 8
    public static let idlePauseAfter: TimeInterval = 120
    private static let idleResetAfter: TimeInterval = 600
    public private(set) var rules: [Reminder: ReminderRule]
    public private(set) var pausedUntil: TimeInterval?
    private var elapsed: [Reminder: TimeInterval] = [:]
    private var snoozedUntil: [Reminder: TimeInterval] = [:]
    private var previousTick: TimeInterval?
    private var previouslyCounting = false
    private var previouslyResting = false
    private var idleDuringRest: TimeInterval = 0
    private var eligibleAfter: TimeInterval = 0
    private var waterDeferredUntil: TimeInterval = 0
    private var shoulderDeferredUntilWork: TimeInterval?
    private var excluded = false

    public init(rules: [Reminder: ReminderRule] = [:]) {
        self.rules = Dictionary(uniqueKeysWithValues: Reminder.allCases.map {
            ($0, rules[$0] ?? $0.defaultRule)
        })
    }

    public mutating func update(_ rule: ReminderRule, for reminder: Reminder) {
        if rules[reminder] != rule {
            rules[reminder] = rule
            finish(ReminderBatch(main: reminder))
        }
    }

    public mutating func advance(to now: TimeInterval, idle: TimeInterval, excluded: Bool, resting: Bool) {
        let interval = previousTick.map { max(0, now - $0) } ?? 0
        previousTick = now
        // Only the current uninterrupted period without input can include rest time.
        if idle == 0 || idle < interval { idleDuringRest = 0 }
        if previouslyResting { idleDuringRest += min(interval, idle) }
        previouslyResting = resting
        if self.excluded && !excluded { eligibleAfter = now + 30 }
        self.excluded = excluded
        if let end = pausedUntil, now >= end {
            pausedUntil = nil
            previouslyCounting = false
        }
        if idle >= Self.idlePauseAfter {
            if !resting && idle - idleDuringRest >= Self.idleResetAfter {
                elapsed.removeAll()
                snoozedUntil.removeAll()
                waterDeferredUntil = 0
                shoulderDeferredUntilWork = nil
            }
            previouslyCounting = false
            return
        }
        let counting = !excluded && pausedUntil == nil && !resting
        if counting && previouslyCounting {
            for reminder in Reminder.allCases where rules[reminder]?.enabled == true {
                elapsed[reminder, default: 0] += interval
            }
        }
        previouslyCounting = counting
    }

    public mutating func setPause(until: TimeInterval?) {
        pausedUntil = until
        previouslyCounting = false
    }

    public mutating func reset() {
        elapsed.removeAll()
        snoozedUntil.removeAll()
        previousTick = nil
        previouslyCounting = false
        previouslyResting = false
        idleDuringRest = 0
        eligibleAfter = 0
        waterDeferredUntil = 0
        shoulderDeferredUntilWork = nil
    }

    public mutating func finish(_ batch: ReminderBatch) {
        for reminder in batch.included {
            elapsed[reminder] = 0
            snoozedUntil[reminder] = nil
            if reminder == .water { waterDeferredUntil = 0 }
            if reminder == .shoulders { shoulderDeferredUntilWork = nil }
        }
    }

    public mutating func snooze(_ batch: ReminderBatch, now: TimeInterval) {
        for reminder in batch.included {
            snoozedUntil[reminder] = now + Self.snoozeDuration
        }
    }

    public func timeLeft(for reminder: Reminder, now: TimeInterval) -> TimeInterval? {
        guard let rule = rules[reminder], rule.enabled else { return nil }
        if let end = snoozedUntil[reminder] { return max(0, end - now) }
        let threshold = reminder == .shoulders ? max(rule.seconds, shoulderDeferredUntilWork ?? 0) : rule.seconds
        return max(0, threshold - elapsed[reminder, default: 0])
    }

    public func nextScreenBreak(now: TimeInterval) -> (Reminder, TimeInterval)? {
        [.stand, .look].compactMap { reminder in
            readyTime(for: reminder, now: now).map { (reminder, $0) }
        }.min { $0.1 < $1.1 }
    }

    public func presentationDelay(for remaining: TimeInterval, now: TimeInterval, notBefore: TimeInterval = 0) -> TimeInterval {
        max(remaining, max(eligibleAfter, notBefore) - now)
    }

    public func nextScreenBreakProgress(now: TimeInterval, notBefore: TimeInterval = 0) -> Double? {
        guard let (reminder, remaining) = nextScreenBreak(now: now), let rule = rules[reminder] else { return nil }
        let duration = snoozedUntil[reminder] == nil ? rule.seconds : Self.snoozeDuration
        let delay = presentationDelay(for: remaining, now: now, notBefore: notBefore)
        return min(1, max(0, 1 - delay / duration))
    }

    public func next(now: TimeInterval) -> (Reminder, TimeInterval)? {
        Reminder.priority.compactMap { reminder in
            readyTime(for: reminder, now: now).map { (reminder, $0) }
        }.min { $0.1 < $1.1 }
    }

    public mutating func notePresentation(_ reminder: Reminder, now: TimeInterval) {
        if reminder.usesEdgeEntrance || reminder == .shoulders {
            deferNearbyWater(now: now, gap: Self.waterGapAfterHeadsUp)
        }
        let blinkWindow: TimeInterval = switch reminder {
        case .look, .stand: screenBreakWindow(Self.blinkBreakWindow, for: reminder)
        case .pelvicFloor: Reminder.pelvicFloor.presentationSeconds
        case .shoulders: Reminder.shoulders.presentationSeconds
        default: Self.waterConflictWindow
        }
        if reminder != .blink, let blink = timeLeft(for: .blink, now: now), blink <= blinkWindow {
            finish(ReminderBatch(main: .blink))
        }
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

    private func readyTime(for reminder: Reminder, now: TimeInterval) -> TimeInterval? {
        guard let time = timeLeft(for: reminder, now: now) else { return nil }
        switch reminder {
        case .stand:
            return time
        case .look:
            if let stand = timeLeft(for: .stand, now: now), stand <= time + Self.breakMergeWindow {
                return nil
            }
            return time
        case .water:
            let ready = max(time, waterDeferredUntil - now)
            if let shoulders = readyTime(for: .shoulders, now: now),
               shoulders <= ready + Reminder.shoulders.presentationSeconds { return nil }
            // Once a due drink has waited for one break, only another actually due break can outrank it.
            if waterDeferredUntil > 0 { return ready }
            if let edge = nextScreenBreak(now: now)?.1, edge <= time + Self.waterConflictWindow {
                return nil
            }
            return time
        case .blink:
            if let (edge, remaining) = nextScreenBreak(now: now),
               remaining <= time + screenBreakWindow(Self.blinkBreakWindow, for: edge) { return nil }
            if let water = readyTime(for: .water, now: now), water <= time + Self.waterConflictWindow { return nil }
            if let practice = readyTime(for: .pelvicFloor, now: now),
               practice <= time + Reminder.pelvicFloor.presentationSeconds { return nil }
            if let shoulders = readyTime(for: .shoulders, now: now),
               shoulders <= time + Reminder.shoulders.presentationSeconds { return nil }
            return time
        case .pelvicFloor:
            if let (edge, remaining) = nextScreenBreak(now: now),
               remaining <= time + screenBreakWindow(PelvicPracticeTiming.duration, for: edge) { return nil }
            if let water = readyTime(for: .water, now: now),
               water <= time + Reminder.pelvicFloor.presentationSeconds { return nil }
            return time
        case .shoulders:
            if let (edge, remaining) = nextScreenBreak(now: now),
               remaining <= time + screenBreakWindow(Self.breakMergeWindow, for: edge) { return nil }
            return time
        }
    }

    public func due(now: TimeInterval) -> ReminderBatch? {
        guard pausedUntil == nil, !excluded, now >= eligibleAfter, previouslyCounting,
              let (main, time) = next(now: now), time == 0 else { return nil }
        if main == .stand, let look = timeLeft(for: .look, now: now),
           look <= (snoozedUntil[.look] == nil ? Self.breakMergeWindow : 0) {
            return ReminderBatch(main: .stand, included: [.stand, .look])
        }
        return ReminderBatch(main: main)
    }

    public func nextPresentation(now: TimeInterval, idle: TimeInterval, allowsHeadphoneCue: Bool,
                                 headphoneCueIsDue: @autoclosure () -> Bool) -> Presentation? {
        if let batch = due(now: now) { return .scheduled(batch) }
        guard allowsHeadphoneCue, pausedUntil == nil, !excluded,
              idle >= Self.idlePauseAfter || (next(now: now)?.1 ?? .infinity) > Self.headphoneCueGap,
              headphoneCueIsDue() else { return nil }
        return .headphoneMovement
    }
}
