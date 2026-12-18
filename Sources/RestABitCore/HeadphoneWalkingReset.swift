import Foundation

public struct HeadphoneWalkingReset {
    public enum Observation { case confidentWalk, uncertainWalk, other }

    private static let minimumWalk: TimeInterval = 10
    private static let classificationGrace: TimeInterval = 3
    private static let completedWalkLifetime: TimeInterval = 3
    private let sessionStart: TimeInterval
    private var latestStart: TimeInterval?
    private var walk: (start: TimeInterval, received: TimeInterval)?
    private var completedAt: TimeInterval?
    private var credited = false

    public init(sessionStart: TimeInterval = 0) {
        self.sessionStart = sessionStart
    }

    public var hasConfirmedCurrentWalk: Bool { credited && walk != nil }

    @discardableResult
    public mutating func observe(_ observation: Observation, at time: TimeInterval,
                                 reportedStart: TimeInterval? = nil) -> Bool {
        // Activity changes may be delivered in a burst. Measure both ends on the
        // activity timeline and never credit time before the verified session.
        let reported = reportedStart ?? time
        if let latestStart, reported < latestStart { return false }
        let start = min(time, max(sessionStart, reported))
        latestStart = min(time, reported)
        if observation == .confidentWalk {
            if walk == nil { walk = (start, time) }
        } else {
            if qualifies(at: start) {
                completedAt = time
                credited = true
            }
            walk = nil
            if observation == .other { credited = false }
        }
        return true
    }

    public mutating func takeConfirmedWalk(at time: TimeInterval) -> Bool {
        if let completedAt {
            guard time >= completedAt else { return false }
            self.completedAt = nil
            if time - completedAt <= Self.completedWalkLifetime { return true }
        }
        guard let walk, qualifies(at: time) else { return false }
        // A second activity timestamp can prove the interval immediately. An
        // open-ended classification needs time for a delayed stop to arrive.
        let threshold = walk.start + Self.minimumWalk
        guard (latestStart ?? walk.start) >= threshold ||
                time >= max(threshold, walk.received) + Self.classificationGrace else { return false }
        credited = true
        return true
    }

    private func qualifies(at time: TimeInterval) -> Bool {
        guard !credited, let walk else { return false }
        return time - walk.start >= Self.minimumWalk
    }
}
