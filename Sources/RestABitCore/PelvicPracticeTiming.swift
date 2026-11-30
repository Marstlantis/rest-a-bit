import Foundation

public enum PelvicPracticeTiming {
    public enum Phase: Equatable { case prepare, squeeze, release, finished }

    public struct Cue: Equatable {
        public let phase: Phase
        public let round: Int
        public let secondsLeft: Int
        public let progress: Double
    }

    public static let rounds = 5
    public static let prepareSeconds: TimeInterval = 3
    public static let squeezeSeconds: TimeInterval = 3
    public static let releaseSeconds: TimeInterval = 6
    public static let cycleSeconds = squeezeSeconds + releaseSeconds
    public static let exerciseSeconds = cycleSeconds * Double(rounds)
    public static let duration = prepareSeconds + exerciseSeconds

    public static let foxFrameCount = 29
    public static let foxInvitationDelay: TimeInterval = 0.56
    public static let foxInvitationDuration: TimeInterval = 1.98

    public static func foxInvitationKeyframes() -> [(time: TimeInterval, frame: Int)] {
        [(0, 0)] + foxCycle(squeezeAt: 0, squeezeLength: 0.88, releaseAt: 0.98, releaseLength: 0.88)
    }

    public static func foxExerciseKeyframes() -> [(time: TimeInterval, frame: Int)] {
        [(0, 0)] + (0..<rounds).flatMap { round in
            let squeezeAt = Double(round) * cycleSeconds
            return foxCycle(squeezeAt: squeezeAt, squeezeLength: 0.90,
                            releaseAt: squeezeAt + squeezeSeconds, releaseLength: 0.94)
        }
    }

    private static func foxCycle(squeezeAt: TimeInterval, squeezeLength: TimeInterval,
                                 releaseAt: TimeInterval, releaseLength: TimeInterval) -> [(time: TimeInterval, frame: Int)] {
        let squeezed = (1...17).map { index in
            (time: squeezeAt + squeezeLength * Double(index) / 17, frame: index)
        }
        let relaxed = (1...12).map { index in
            (time: releaseAt + releaseLength * Double(index) / 12, frame: index == 12 ? 0 : 17 + index)
        }
        return squeezed + relaxed
    }

    public static func cue(elapsed: TimeInterval) -> Cue {
        let elapsed = max(0, elapsed)
        if elapsed < prepareSeconds {
            return Cue(phase: .prepare, round: 0, secondsLeft: Int(ceil(prepareSeconds - elapsed)), progress: 0)
        }
        let practice = elapsed - prepareSeconds
        if practice >= exerciseSeconds {
            return Cue(phase: .finished, round: rounds, secondsLeft: 0, progress: 1)
        }
        let round = Int(practice / cycleSeconds) + 1
        let position = practice.truncatingRemainder(dividingBy: cycleSeconds)
        let squeezing = position < squeezeSeconds
        let endsAt = squeezing ? squeezeSeconds : cycleSeconds
        return Cue(phase: squeezing ? .squeeze : .release, round: round,
                   secondsLeft: Int(ceil(endsAt - position)), progress: practice / exerciseSeconds)
    }
}
