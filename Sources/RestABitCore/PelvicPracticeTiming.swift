import Foundation

public enum PelvicPracticeTiming {
    public enum Phase: Equatable { case prepare, squeeze, release, finished }

    public struct Cue: Equatable {
        public let phase: Phase
        public let round: Int
        public let secondsLeft: Int
        public let phaseRemaining: Double
    }

    public static let rounds = 5
    public static let prepareSeconds: TimeInterval = 3
    public static let squeezeSeconds: TimeInterval = 3
    public static let releaseSeconds: TimeInterval = 6
    public static let cycleSeconds = squeezeSeconds + releaseSeconds
    public static let exerciseSeconds = cycleSeconds * Double(rounds)
    public static let duration = prepareSeconds + exerciseSeconds

    public static func cue(elapsed: TimeInterval) -> Cue {
        let elapsed = max(0, elapsed)
        if elapsed < prepareSeconds {
            return Cue(phase: .prepare, round: 0, secondsLeft: Int(ceil(prepareSeconds - elapsed)),
                       phaseRemaining: 1 - elapsed / prepareSeconds)
        }
        let practice = elapsed - prepareSeconds
        if practice >= exerciseSeconds {
            return Cue(phase: .finished, round: rounds, secondsLeft: 0, phaseRemaining: 0)
        }
        let round = Int(practice / cycleSeconds) + 1
        let position = practice.truncatingRemainder(dividingBy: cycleSeconds)
        let squeezing = position < squeezeSeconds
        let remaining = (squeezing ? squeezeSeconds : cycleSeconds) - position
        return Cue(phase: squeezing ? .squeeze : .release, round: round,
                   secondsLeft: Int(ceil(remaining)),
                   phaseRemaining: remaining / (squeezing ? squeezeSeconds : releaseSeconds))
    }
}
