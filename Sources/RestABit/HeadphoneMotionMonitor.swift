import CoreAudio
import CoreMotion
import CryptoKit
import SwiftUI
import RestABitCore

@MainActor
final class HeadphoneMotionMonitor: NSObject, ObservableObject, CMHeadphoneMotionManagerDelegate {
    enum Status { case off, suspended, waiting, permission, denied, needsVerification, remove, putBack, ready }
    enum TestInterruption { case paused, signalLost, outputChanged, permissionLost }

    @Published private(set) var status = Status.off
    @Published private(set) var walkingStatus = WalkingStatus.disabled
    @Published private(set) var lastWalkReset: Date?
    @Published private var testStartedAt: TimeInterval?
    @Published private(set) var testInterruption: TestInterruption?
    var isTestingCue: Bool { testStartedAt != nil }
    var signalLost: (() -> Void)?

    private let preferences: Preferences
    private lazy var walkingMonitor: (any HeadphoneWalkingListening)? = {
        if #available(macOS 15.0, *) { return HeadphoneWalkingMonitor() }
        return nil
    }()
    private var manager: CMHeadphoneMotionManager?
    private var timer: Timer?
    private var gate: HeadphoneWearGate
    private var movement = HeadphoneMovementReminder()
    private var hasConnectionEvent = false
    private var output: Data?
    private var checkOutputAfter: TimeInterval = 0
    private var lastTimestamp: TimeInterval?

    init(preferences: Preferences) {
        self.preferences = preferences
        gate = HeadphoneWearGate(verifiedRoutes: preferences.verifiedHeadphoneRoutes)
        super.init()
    }

    func configure(enabled: Bool, availableAtDesk: Bool) {
        guard enabled, availableAtDesk else {
            if enabled {
                interruptTest(.paused)
            } else {
                if testStartedAt != nil { testStartedAt = nil }
                if testInterruption != nil { testInterruption = nil }
                if lastWalkReset != nil { lastWalkReset = nil }
            }
            if manager != nil {
                setSampling(false)
                manager?.delegate = nil
                manager?.stopDeviceMotionUpdates()
                manager?.stopConnectionStatusUpdates()
                manager = nil
                lastTimestamp = nil
                clearMotion()
            }
            gate.suspend()
            updateStatus(enabled ? .suspended : .off)
            return
        }
        if manager != nil {
            // The application tick already runs once a second while the Mac is active.
            if timer == nil { poll() }
            return
        }
        updateStatus(.waiting)
        let manager = CMHeadphoneMotionManager()
        hasConnectionEvent = false
        self.manager = manager
        manager.delegate = self
        manager.startConnectionStatusUpdates()
        poll()
    }

    private func setSampling(_ sampling: Bool) {
        guard sampling else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        self.timer = timer
        timer.tolerance = 0.04
        RunLoop.main.add(timer, forMode: .common)
    }

    func verifyWear() {
        let time = ProcessInfo.processInfo.systemUptime
        guard status == .needsVerification, let route = Self.soundOutput(),
              gate.hasFreshSignal(route: route, at: time) else { return }
        clearMotion()
        gate.verify(route: route, at: time)
        updateStatus(.remove)
    }

    func shouldRemind(at time: TimeInterval, minutes: Int) -> Bool {
        guard status == .ready, manager?.isDeviceMotionAvailable == true,
              CMHeadphoneMotionManager.authorizationStatus() == .authorized,
              movement.shouldRemind(at: time, minutes: minutes, testStartedAt: testStartedAt) else { return false }
        return gate.allowsReminder(route: Self.soundOutput(), at: time)
    }

    func confirmedMovement(at time: TimeInterval) -> TimeInterval? {
        guard status == .ready, gate.allowsReminder(route: output, at: time) else { return nil }
        return movement.confirmedMovement(at: time)
    }

    func takeConfirmedWalk(at time: TimeInterval) -> Bool {
        guard status == .ready, preferences.rules[.stand]?.enabled == true,
              gate.allowsReminder(route: output, at: time),
              walkingMonitor?.takeConfirmedWalk(at: time) == true else { return false }
        // The output can change between scheduled route checks. Discard this
        // session's classification before it can appear as a successful reset.
        guard gate.allowsReminder(route: Self.soundOutput(), at: time) else {
            clearMotion(interruption: .outputChanged)
            checkOutputAfter = 0
            updateStatus(.waiting)
            return false
        }
        return true
    }

    func recordWalkReset() { lastWalkReset = Date() }

    func startCueTest() {
        let time = ProcessInfo.processInfo.systemUptime
        guard testStartedAt == nil, status == .ready, manager?.isDeviceMotionAvailable == true,
              CMHeadphoneMotionManager.authorizationStatus() == .authorized, movement.isFresh(at: time),
              gate.allowsReminder(route: Self.soundOutput(), at: time) else { return }
        beginTest(at: time)
    }

    private func beginTest(at time: TimeInterval) {
        if testInterruption != nil { testInterruption = nil }
        testStartedAt = time
    }

    private func interruptTest(_ reason: TestInterruption) {
        guard testStartedAt != nil else { return }
        testStartedAt = nil
        testInterruption = reason
    }

    #if DEBUG
    func beginSyntheticCueTest() { beginTest(at: ProcessInfo.processInfo.systemUptime) }
    func showSyntheticWalkingStatus(_ state: WalkingStatus) {
        guard manager == nil else { return }
        status = .ready
        walkingStatus = state
    }
    #endif

    func markReminded(at time: TimeInterval) {
        movement.markReminded(at: time, isTest: isTestingCue)
        if testStartedAt != nil { testStartedAt = nil }
    }

    nonisolated func headphoneMotionManagerDidConnect(_ sender: CMHeadphoneMotionManager) {
        Task { @MainActor [weak self, weak sender] in
            guard let self, let sender, manager === sender else { return }
            connectionChanged(true)
        }
    }

    nonisolated func headphoneMotionManagerDidDisconnect(_ sender: CMHeadphoneMotionManager) {
        Task { @MainActor [weak self, weak sender] in
            guard let self, let sender, manager === sender else { return }
            connectionChanged(false)
        }
    }

    private func connectionChanged(_ connected: Bool) {
        guard !hasConnectionEvent || gate.isConnected != connected else { return }
        hasConnectionEvent = true
        clearMotion()
        checkOutputAfter = 0
        gate.connectionChanged(connected, at: ProcessInfo.processInfo.systemUptime)
        if !connected { manager?.stopDeviceMotionUpdates() }
        poll()
    }

    private func poll() {
        guard let manager else { return }
        let time = ProcessInfo.processInfo.systemUptime
        let permission = CMHeadphoneMotionManager.authorizationStatus()
        if permission == .denied || permission == .restricted {
            setSampling(false)
            if manager.isDeviceMotionActive { manager.stopDeviceMotionUpdates() }
            clearMotion(interruption: .permissionLost)
            updateStatus(.denied)
            return
        }

        if time >= checkOutputAfter {
            let route = Self.soundOutput()
            if output != route {
                output = route
                clearMotion(interruption: .outputChanged)
            }
            checkOutputAfter = time + 1
        }

        let canStream = output != nil && manager.isDeviceMotionAvailable && (gate.isConnected || !hasConnectionEvent)
        if canStream {
            if !manager.isDeviceMotionActive { manager.startDeviceMotionUpdates() }
        } else if manager.isDeviceMotionActive {
            manager.stopDeviceMotionUpdates()
            clearMotion()
        }
        let sample = canStream && gate.isConnected && permission == .authorized ? manager.deviceMotion : nil
        if acceptSample(timestamp: sample?.timestamp, at: time), let sample {
            let q = sample.attitude.quaternion
            movement.receive(SIMD4(q.x, q.y, q.z, q.w), sensor: sample.sensorLocation.rawValue, at: time)
        }
        setSampling(canStream && gate.isConnected && permission == .authorized && manager.isDeviceMotionActive)

        let hasFreshSignal = gate.hasFreshSignal(route: output, at: time)
        if gate.phase == .remove { updateStatus(.remove) }
        else if gate.phase == .putBack { updateStatus(.putBack) }
        else if manager.isDeviceMotionActive && permission == .notDetermined { updateStatus(.permission) }
        else if !hasFreshSignal { updateStatus(.waiting) }
        else { updateStatus(gate.allowsReminder(route: output, at: time) ? .ready : .needsVerification) }

        if status == .ready, preferences.rules[.stand]?.enabled == true {
            walkingMonitor?.start()
            let state = walkingMonitor?.status ?? .unavailable
            if walkingStatus != state { walkingStatus = state }
        } else {
            walkingMonitor?.stop()
            if walkingStatus != .disabled { walkingStatus = .disabled }
        }
    }

    private func acceptSample(timestamp: TimeInterval?, at time: TimeInterval) -> Bool {
        // Expire before replacing the last live sample, including after a blocked main run loop.
        if gate.expire(at: time) { clearMotion(expired: true) }
        guard let output, let timestamp, timestamp.isFinite, timestamp > (lastTimestamp ?? -.infinity) else {
            return false
        }
        lastTimestamp = timestamp
        if gate.receivedLiveSample(route: output, at: time) {
            preferences.verifiedHeadphoneRoutes = gate.verifiedRoutes
        }
        return gate.allowsReminder(route: output, at: time)
    }

    private func clearMotion(interruption: TestInterruption = .signalLost, expired: Bool = false) {
        let hadSignal = expired || gate.hasSignal
        walkingMonitor?.stop()
        gate.clearSignal()
        interruptTest(interruption)
        movement.resetStream()
        if hadSignal { signalLost?() }
    }

    private func updateStatus(_ status: Status) {
        if self.status != status { self.status = status }
    }

    #if DEBUG
    static func verifySignalGap() -> Bool {
        final class Walk: HeadphoneWalkingListening {
            let status = WalkingStatus.walking
            var tracking = HeadphoneWalkingReset()
            func start() {}
            func stop() { tracking = HeadphoneWalkingReset() }
            func takeConfirmedWalk(at time: TimeInterval) -> Bool { tracking.takeConfirmedWalk(at: time) }
        }
        let route = Data([42])
        let monitor = HeadphoneMotionMonitor(preferences: Preferences(defaults: nil))
        let walk = Walk()
        monitor.walkingMonitor = walk
        monitor.output = route
        monitor.gate = HeadphoneWearGate(verifiedRoutes: [route])
        monitor.gate.connectionChanged(true, at: 0)
        var losses = 0
        monitor.signalLost = { losses += 1 }
        walk.tracking.observe(.confidentWalk, at: 0)
        for t in 0...5 {
            guard monitor.acceptSample(timestamp: Double(t), at: Double(t)) else { return false }
        }
        monitor.beginTest(at: 5)
        guard losses == 0, monitor.acceptSample(timestamp: 13.1, at: 13.1), losses == 1,
              monitor.testInterruption == .signalLost, !walk.takeConfirmedWalk(at: 13.1) else { return false }
        walk.tracking.observe(.confidentWalk, at: 14)
        for t in 14...27 {
            guard monitor.acceptSample(timestamp: Double(t), at: Double(t)) else { return false }
        }
        return losses == 1 && walk.takeConfirmedWalk(at: 27) && !walk.takeConfirmedWalk(at: 28)
    }
    #endif

    private static func soundOutput() -> Data? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var output = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &output) == noErr,
              output != kAudioObjectUnknown else { return nil }

        // A built-in speaker or virtual output is not the headphone being verified.
        address.mSelector = kAudioDevicePropertyTransportType
        var transport: UInt32 = 0
        guard AudioObjectGetPropertyData(output, &address, 0, nil, &size, &transport) == noErr else { return nil }
        guard [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE,
               kAudioDeviceTransportTypeUSB].contains(transport) else { return nil }

        // HAL object IDs can change on reconnect. Hash the stable UID before saving anything.
        address.mSelector = kAudioDevicePropertyDeviceUID
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(output, &address, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        let identifier = uid.takeRetainedValue() as String
        return Data(SHA256.hash(data: Data(identifier.utf8)))
    }
}
