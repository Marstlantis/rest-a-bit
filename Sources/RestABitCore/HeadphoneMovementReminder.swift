import Foundation
import simd

/// Only confirmed turns from a live, verified stream can supplement keyboard and mouse activity.
public struct HeadphoneMovementReminder {
    public static let defaultMinutes = 15
    public static let minutesRange = 1...120
    public static let cooldownSeconds: TimeInterval = 30 * 60
    public static let testSeconds: TimeInterval = 60
    public static let presentationSeconds: TimeInterval = 6
    fileprivate static let maximumGap: TimeInterval = 1.6
    private static let turnThreshold = cos(15 * Double.pi / 360)
    private static let settleThreshold = cos(11 * Double.pi / 360)

    private var orientation: SIMD4<Double>?
    private var baseline: SIMD4<Double>?
    private var lastSample: TimeInterval?
    private var sensor: Int?
    private var stillSince: TimeInterval?
    private var turnSince: TimeInterval?
    private var lastBriefTurn: TimeInterval?
    private var lastMovement: TimeInterval?
    private var lastReminder: TimeInterval?
    private var remindedInThisPeriod = false

    public init() {}

    public static func boundedMinutes(_ value: Int) -> Int {
        min(minutesRange.upperBound, max(minutesRange.lowerBound, value))
    }

    public mutating func resetStream() {
        orientation = nil
        baseline = nil
        lastSample = nil
        sensor = nil
        stillSince = nil
        turnSince = nil
        lastBriefTurn = nil
        lastMovement = nil
    }

    public mutating func receive(_ quaternion: SIMD4<Double>, sensor: Int, at time: TimeInterval) {
        let length = simd_length(quaternion)
        guard time.isFinite, length.isFinite, length > 0 else {
            resetStream()
            return
        }
        if let prior = lastSample, time <= prior { return }
        if self.sensor != sensor || !isFresh(at: time) { resetStream() }
        self.sensor = sensor
        lastSample = time
        let pose = quaternion / length

        guard let orientation, let baseline else {
            self.orientation = pose
            self.baseline = pose
            stillSince = time
            return
        }

        // q and -q are the same attitude. Align them before smoothing.
        let alignedPose = simd_dot(orientation, pose) < 0 ? -pose : pose
        let smoothed = simd_normalize(orientation * 0.67 + alignedPose * 0.33)
        self.orientation = smoothed

        let agreement = abs(simd_dot(baseline, smoothed))
        if agreement <= Self.turnThreshold, turnSince == nil {
            if let lastBriefTurn, time - lastBriefTurn <= 2 {
                recordMovement(smoothed, at: time)
                return
            }
            turnSince = time
        }
        if agreement > Self.settleThreshold, let turnSince {
            if time - turnSince >= 0.15 { lastBriefTurn = time }
            self.turnSince = nil
        } else if let turnSince, time - turnSince >= 1.2 {
            recordMovement(smoothed, at: time)
        }
    }

    private mutating func recordMovement(_ pose: SIMD4<Double>, at time: TimeInterval) {
        turnSince = nil
        lastBriefTurn = nil
        lastMovement = time
        baseline = pose
        stillSince = time
        remindedInThisPeriod = false
    }

    public func isFresh(at time: TimeInterval) -> Bool {
        lastSample.map { time >= $0 && time - $0 <= Self.maximumGap } ?? false
    }

    public func confirmedMovement(at time: TimeInterval) -> TimeInterval? {
        isFresh(at: time) ? lastMovement : nil
    }

    public func shouldRemind(at time: TimeInterval, minutes: Int = HeadphoneMovementReminder.defaultMinutes,
                             testStartedAt: TimeInterval? = nil) -> Bool {
        guard isFresh(at: time), turnSince == nil, let stillSince else { return false }
        if let testStartedAt { return time - max(stillSince, testStartedAt) >= Self.testSeconds }

        let delay = TimeInterval(Self.boundedMinutes(minutes) * 60)
        guard time - stillSince >= delay else { return false }
        guard remindedInThisPeriod, let lastReminder else { return true }
        return time - lastReminder >= max(delay, Self.cooldownSeconds)
    }

    public mutating func markReminded(at time: TimeInterval, isTest: Bool = false) {
        guard !isTest else { return }
        lastReminder = time
        remindedInThisPeriod = true
    }
}

/// Verifies that a device actually stops its wear-aware connection on removal,
/// then returns on the same sound output. Only verified routes survive a restart.
public struct HeadphoneWearGate {
    public enum Phase: Equatable { case idle, remove, putBack }

    public private(set) var isConnected = false
    public private(set) var phase = Phase.idle
    public private(set) var verifiedRoutes: Set<Data>
    private var verificationRoute: Data?
    private var expiresAt: TimeInterval = 0
    private var liveSample: (route: Data, time: TimeInterval)?

    public init(verifiedRoutes: Set<Data> = []) {
        self.verifiedRoutes = verifiedRoutes
    }

    public mutating func verify(route: Data, at time: TimeInterval) {
        guard isConnected, !verifiedRoutes.contains(route) else { return }
        verificationRoute = route
        expiresAt = time + 50
        phase = .remove
    }

    public mutating func connectionChanged(_ connected: Bool, at time: TimeInterval) {
        expire(at: time)
        if isConnected, !connected, phase == .remove { phase = .putBack }
        if isConnected != connected { clearSignal() }
        isConnected = connected
    }

    @discardableResult
    public mutating func receivedLiveSample(route: Data, at time: TimeInterval) -> Bool {
        expire(at: time)
        guard isConnected else { return false }
        liveSample = (route, time)
        guard phase == .putBack, route == verificationRoute else { return false }
        clearVerificationAttempt()
        return verifiedRoutes.insert(route).inserted
    }

    public var hasSignal: Bool { liveSample != nil }

    public func hasFreshSignal(route: Data?, at time: TimeInterval) -> Bool {
        guard isConnected, let route, let liveSample, route == liveSample.route else { return false }
        return time >= liveSample.time && time - liveSample.time <= HeadphoneMovementReminder.maximumGap
    }

    public func allowsReminder(route: Data?, at time: TimeInterval) -> Bool {
        guard phase == .idle, let route, verifiedRoutes.contains(route) else { return false }
        return hasFreshSignal(route: route, at: time)
    }

    public mutating func clearSignal() {
        liveSample = nil
    }

    /// Poll before recording a replacement sample. A gap ends the current
    /// tracking session but does not revoke verification of the device.
    @discardableResult
    public mutating func expire(at time: TimeInterval) -> Bool {
        if phase != .idle, time >= expiresAt { clearVerificationAttempt() }
        guard let liveSample, !hasFreshSignal(route: liveSample.route, at: time) else { return false }
        clearSignal()
        return true
    }

    public mutating func suspend() {
        isConnected = false
        clearSignal()
        clearVerificationAttempt()
    }

    private mutating func clearVerificationAttempt() {
        phase = .idle
        verificationRoute = nil
    }
}
