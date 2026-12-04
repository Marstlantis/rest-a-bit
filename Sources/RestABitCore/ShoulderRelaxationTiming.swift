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

    public static func cue(at elapsed: TimeInterval) -> (step: Step, number: Int, remaining: TimeInterval) {
        var offset = max(0, elapsed)
        for (index, step) in steps.enumerated() {
            if offset < step.duration { return (step, index + 1, step.duration - offset) }
            offset -= step.duration
        }
        return (.elbowOpenClose, stepCount, 0)
    }

    public static func nextStepStart(at elapsed: TimeInterval) -> TimeInterval? {
        let current = cue(at: elapsed)
        return current.number < stepCount ? max(0, elapsed) + current.remaining : nil
    }
}
