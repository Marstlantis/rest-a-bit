import CoreMotion
import Foundation
import RestABitCore

enum WalkingStatus: Equatable {
    case disabled, unavailable, permission, waitingForHeadphones, waitingForData
    case listening, uncertain, walking, confirmed, retrying
}

// The existing motion monitor also runs on macOS 14.
@MainActor
protocol HeadphoneWalkingListening: AnyObject {
    var status: WalkingStatus { get }
    func start()
    func stop()
    func takeConfirmedWalk(at time: TimeInterval) -> Bool
}

@available(macOS 15.0, *)
@MainActor
final class HeadphoneWalkingMonitor: HeadphoneWalkingListening {
    private let manager = CMHeadphoneActivityManager()
    private(set) var status = WalkingStatus.waitingForHeadphones
    private var retryAfter: TimeInterval = 0
    private var statusSession: UUID?
    private var activitySession: UUID?
    private var walking = HeadphoneWalkingReset()

    func start() {
        guard ProcessInfo.processInfo.systemUptime >= retryAfter else { return }
        let permission = CMHeadphoneActivityManager.authorizationStatus()
        guard permission != .denied, permission != .restricted else {
            stop()
            status = .permission
            return
        }
        guard statusSession == nil else { return }
        guard manager.isActivityAvailable, manager.isStatusAvailable else {
            status = .unavailable
            return
        }
        let session = UUID()
        statusSession = session
        status = .waitingForHeadphones
        manager.startStatusUpdates(to: .main) { [weak self] status, error in
            MainActor.assumeIsolated {
                guard let self, self.statusSession == session else { return }
                if error != nil { self.retry() }
                else if status == .connected { self.startActivity() }
                else {
                    self.stopActivity()
                    self.status = .waitingForHeadphones
                }
            }
        }
    }

    func stop() {
        retryAfter = 0
        status = .waitingForHeadphones
        guard statusSession != nil else { return }
        statusSession = nil
        stopActivity()
        manager.stopStatusUpdates()
    }

    private func retry() {
        stop()
        status = .retrying
        retryAfter = ProcessInfo.processInfo.systemUptime + 5
    }

    func takeConfirmedWalk(at time: TimeInterval) -> Bool {
        guard activitySession != nil, manager.isActivityActive,
              CMHeadphoneActivityManager.authorizationStatus() == .authorized else { return false }
        guard walking.takeConfirmedWalk(at: time) else { return false }
        if walking.hasConfirmedCurrentWalk { status = .confirmed }
        return true
    }

    private func startActivity() {
        guard activitySession == nil else { return }
        let session = UUID()
        let startDate = Date()
        let startTime = ProcessInfo.processInfo.systemUptime
        walking = HeadphoneWalkingReset(sessionStart: startTime)
        activitySession = session
        status = .waitingForData
        manager.startActivityUpdates(to: .main) { [weak self] activity, error in
            MainActor.assumeIsolated {
                guard let self, self.activitySession == session else { return }
                guard error == nil, let activity else {
                    self.retry()
                    return
                }
                let activityStart = startTime + activity.startDate.timeIntervalSince(startDate)
                let observation: HeadphoneWalkingReset.Observation
                if activity.walking {
                    let reliable = activity.confidence == .high || activity.confidence == .medium
                    observation = reliable && !activity.stationary && !activity.unknown && !activity.running
                        ? .confidentWalk : .uncertainWalk
                } else {
                    observation = .other
                }
                guard self.walking.observe(observation, at: ProcessInfo.processInfo.systemUptime,
                                           reportedStart: activityStart) else { return }
                switch observation {
                case .confidentWalk: self.status = self.walking.hasConfirmedCurrentWalk ? .confirmed : .walking
                case .uncertainWalk: self.status = .uncertain
                case .other: self.status = .listening
                }
            }
        }
    }

    private func stopActivity() {
        guard activitySession != nil else { return }
        activitySession = nil
        walking = HeadphoneWalkingReset()
        manager.stopActivityUpdates()
    }
}
