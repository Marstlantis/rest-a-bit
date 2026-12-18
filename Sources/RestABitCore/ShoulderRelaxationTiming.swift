import Foundation

public enum ShoulderRelaxationTiming {
    public enum Step: String, CaseIterable, Sendable {
        case warmup, elbowCircles, sideBend, neckFlexion
        case neckExtension, cowFace, elbowPulldown, elbowOpenClose

        public var alternatesSides: Bool { self == .sideBend || self == .cowFace }

        var duration: TimeInterval { ShoulderRelaxationTiming.stepSeconds * (alternatesSides ? 2 : 1) }
    }

    public static let stepSeconds: TimeInterval = 12
    private static let steps = Step.allCases
    public static let stepCount = steps.count
    public static let duration = steps.reduce(0) { $0 + $1.duration }

    public struct Cue {
        public let step: Step
        public let number: Int
        public let remaining: TimeInterval

        public var secondSide: Bool { step.alternatesSides && remaining <= stepSeconds }
        public var switchesSideNext: Bool { step.alternatesSides && !secondSide }
        public var remainingOnSide: TimeInterval { switchesSideNext ? remaining - stepSeconds : remaining }
        public var phaseRemaining: Double { remainingOnSide / stepSeconds }
        public var secondsLeft: Int { Int(ceil(remainingOnSide)) }
    }

    public static func cue(at elapsed: TimeInterval) -> Cue {
        var offset = max(0, elapsed)
        for (index, step) in steps.enumerated() {
            if offset < step.duration {
                return Cue(step: step, number: index + 1, remaining: step.duration - offset)
            }
            offset -= step.duration
        }
        return Cue(step: .elbowOpenClose, number: stepCount, remaining: 0)
    }

    public static func nextStepStart(at elapsed: TimeInterval) -> TimeInterval? {
        let current = cue(at: elapsed)
        return current.number < stepCount ? max(0, elapsed) + current.remainingOnSide : nil
    }

    public struct Session {
        private let startedAt: TimeInterval
        public private(set) var timelineStart: TimeInterval

        public init(startedAt: TimeInterval) {
            self.startedAt = startedAt
            timelineStart = startedAt
        }

        public mutating func advance(at now: TimeInterval) -> TimeInterval? {
            guard let next = nextStepStart(at: now - timelineStart) else { return nil }
            timelineStart = now - next
            return duration - next
        }

        // Jumping ahead moves the illustration clock only. The reminder uses actual practice time.
        public func endOutcome(at now: TimeInterval) -> ReminderSchedule.Outcome {
            now - startedAt >= duration ? .completed : .snoozed
        }
    }
}
