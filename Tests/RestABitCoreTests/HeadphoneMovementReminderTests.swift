import XCTest
import RestABitCore

final class HeadphoneMovementReminderTests: XCTestCase {
    func testExpiryIsObservedBeforeAResumedSampleCanReplaceTheOldSignal() {
        let route = Data([8])
        var gate = HeadphoneWearGate(verifiedRoutes: [route])
        gate.connectionChanged(true, at: 0)
        gate.receivedLiveSample(route: route, at: 0)
        gate.expire(at: 1.6)
        XCTAssertTrue(gate.allowsReminder(route: route, at: 1.6))
        gate.receivedLiveSample(route: route, at: 1.6)
        gate.expire(at: 13.1)
        XCTAssertFalse(gate.hasSignal)
        XCTAssertFalse(gate.allowsReminder(route: route, at: 13.1))
        gate.receivedLiveSample(route: route, at: 13.1)
        XCTAssertTrue(gate.allowsReminder(route: route, at: 13.1))
    }

    func testVerifiedStillStreamCanRemindAtFifteenMinutesAndExpiresWithSignalLoss() {
        var reminder = HeadphoneMovementReminder()
        for tick in 0..<4_500 {
            reminder.receive(pose(0), sensor: 1, at: Double(tick) / 5)
        }
        XCTAssertFalse(reminder.shouldRemind(at: 899.8))
        reminder.receive(pose(0), sensor: 1, at: 900)
        XCTAssertTrue(reminder.shouldRemind(at: 900))
        XCTAssertFalse(reminder.isFresh(at: 902))
        XCTAssertFalse(reminder.shouldRemind(at: 902))
    }

    func testCustomIntervalAndConservativeRepeatDuringTheSameStillPeriod() {
        var reminder = HeadphoneMovementReminder()
        feed(&reminder, through: 479.8)
        XCTAssertFalse(reminder.shouldRemind(at: 479.8, minutes: 8))
        feed(&reminder, from: 480, through: 480)
        XCTAssertTrue(reminder.shouldRemind(at: 480, minutes: 8))
        XCTAssertFalse(reminder.shouldRemind(at: 480, minutes: 9))
        reminder.markReminded(at: 480)
        feed(&reminder, from: 480.2, through: 2_279.8)
        XCTAssertFalse(reminder.shouldRemind(at: 2_279.8, minutes: 8))
        feed(&reminder, from: 2_280, through: 2_280)
        XCTAssertTrue(reminder.shouldRemind(at: 2_280, minutes: 8))
        XCTAssertEqual(HeadphoneMovementReminder.boundedMinutes(0), 1)
        XCTAssertEqual(HeadphoneMovementReminder.boundedMinutes(200), 120)
    }

    func testSustainedMovementRearmsAtTheConfiguredIntervalWithoutThirtyMinuteWait() {
        var reminder = HeadphoneMovementReminder()
        feed(&reminder, through: 60)
        XCTAssertTrue(reminder.shouldRemind(at: 60, minutes: 1))
        reminder.markReminded(at: 60)

        feed(&reminder, from: 60.2, through: 65, offset: 24)
        XCTAssertFalse(reminder.shouldRemind(at: 65, minutes: 1))
        feed(&reminder, from: 65.2, through: 125, offset: 24)
        XCTAssertTrue(reminder.shouldRemind(at: 125, minutes: 1))
    }

    func testTwoBriefWideTurnsResetOldCueWithoutRequiringASustainedTurn() {
        var reminder = HeadphoneMovementReminder()
        for tick in 0...300 {
            reminder.receive(pose(0), sensor: 1, at: Double(tick) / 5)
        }
        XCTAssertTrue(reminder.shouldRemind(at: 60, minutes: 1))
        reminder.markReminded(at: 60)
        reminder.receive(pose(70), sensor: 1, at: 60.2)
        for tick in 302...305 {
            reminder.receive(pose(0), sensor: 1, at: Double(tick) / 5)
        }
        reminder.receive(pose(-70), sensor: 1, at: 61.2)
        for tick in 307...605 {
            reminder.receive(pose(-20), sensor: 1, at: Double(tick) / 5)
        }
        XCTAssertFalse(reminder.shouldRemind(at: 121, minutes: 1))
        reminder.receive(pose(-20), sensor: 1, at: 121.2)
        XCTAssertTrue(reminder.shouldRemind(at: 121.2, minutes: 1))
    }

    func testExplicitTestUsesItsOwnMinuteAndStillRequiresAFreshStream() {
        var reminder = HeadphoneMovementReminder()
        feed(&reminder, through: 60)
        reminder.markReminded(at: 60)
        feed(&reminder, from: 60.2, through: 129.8)
        XCTAssertFalse(reminder.shouldRemind(at: 129.8, minutes: 1, testStartedAt: 70))
        feed(&reminder, from: 130, through: 130)
        XCTAssertFalse(reminder.shouldRemind(at: 130, minutes: 1))
        XCTAssertTrue(reminder.shouldRemind(at: 130, minutes: 15, testStartedAt: 70))
        XCTAssertFalse(reminder.shouldRemind(at: 132, minutes: 15, testStartedAt: 70))
    }

    func testTestCueNeitherCreatesNorExtendsTheRealCooldown() {
        var reminder = HeadphoneMovementReminder()
        feed(&reminder, through: 60)
        XCTAssertTrue(reminder.shouldRemind(at: 60, testStartedAt: 0))
        reminder.markReminded(at: 60, isTest: true)
        feed(&reminder, from: 60.2, through: 900)
        XCTAssertTrue(reminder.shouldRemind(at: 900))
        reminder.markReminded(at: 900)
        feed(&reminder, from: 900.2, through: 1_020)
        reminder.markReminded(at: 1_020, isTest: true)
        feed(&reminder, from: 1_020.2, through: 2_699.8)
        XCTAssertFalse(reminder.shouldRemind(at: 2_699.8))
        feed(&reminder, from: 2_700, through: 2_700)
        XCTAssertTrue(reminder.shouldRemind(at: 2_700))
    }

    func testOnlyConfirmedTurnsOnAFreshStreamProvideActivity() throws {
        var reminder = HeadphoneMovementReminder()
        feed(&reminder, through: 180)
        XCTAssertNil(reminder.confirmedMovement(at: 180))
        reminder.receive(pose(35), sensor: 1, at: 180.2)
        feed(&reminder, from: 180.4, through: 184)
        XCTAssertNil(reminder.confirmedMovement(at: 184))
        feed(&reminder, from: 184.2, through: 189, offset: 24)
        let turn = try XCTUnwrap(reminder.confirmedMovement(at: 189))
        XCTAssertTrue((184...189).contains(turn))
        feed(&reminder, from: 189.2, through: 200, offset: 24)
        XCTAssertEqual(reminder.confirmedMovement(at: 200), turn)
        XCTAssertNil(reminder.confirmedMovement(at: 202))
        reminder.receive(pose(24), sensor: 2, at: 203)
        XCTAssertNil(reminder.confirmedMovement(at: 203))
    }

    func testSustainedTurnRestartsWindowAndTransientSpikeDoesNot() {
        var withTurn = HeadphoneMovementReminder()
        feed(&withTurn, through: 897)
        feed(&withTurn, from: 897.2, through: 905, offset: 22)
        XCTAssertFalse(withTurn.shouldRemind(at: 905))
        feed(&withTurn, from: 905.2, through: 1_805, offset: 22)
        XCTAssertTrue(withTurn.shouldRemind(at: 1_805))

        var withSpike = HeadphoneMovementReminder()
        feed(&withSpike, through: 896)
        withSpike.receive(pose(35), sensor: 1, at: 896.2)
        feed(&withSpike, from: 896.4, through: 901)
        XCTAssertTrue(withSpike.shouldRemind(at: 901))
    }

    func testChangingEarbudsOrLosingSamplesDropsAnyPendingCue() {
        var switched = HeadphoneMovementReminder()
        feed(&switched, through: 1_201)
        XCTAssertTrue(switched.shouldRemind(at: 1_201))
        switched.receive(pose(0), sensor: 2, at: 1_201.2)
        XCTAssertFalse(switched.shouldRemind(at: 1_201.2))

        var reconnected = HeadphoneMovementReminder()
        feed(&reconnected, through: 1_201)
        reconnected.receive(pose(0), sensor: 1, at: 1_210)
        feed(&reconnected, from: 1_210.2, through: 1_230)
        XCTAssertFalse(reconnected.shouldRemind(at: 1_230))
    }

    func testCooldownSurvivesReconnectAndQuaternionSignsDoNotCountAsMovement() {
        var reminder = HeadphoneMovementReminder()
        feed(&reminder, through: 1_201, alternateSigns: true)
        XCTAssertTrue(reminder.shouldRemind(at: 1_201))
        reminder.markReminded(at: 1_201)
        reminder.resetStream()
        feed(&reminder, from: 1_205, through: 2_410, alternateSigns: true)
        XCTAssertFalse(reminder.shouldRemind(at: 2_410))
        feed(&reminder, from: 2_410.2, through: 3_002, alternateSigns: true)
        XCTAssertTrue(reminder.shouldRemind(at: 3_002))
    }

    func testWearVerificationRequiresDisconnectAndLiveReturnOnSameRoute() {
        let route = Data([10])
        let otherRoute = Data([20])
        var gate = HeadphoneWearGate()
        gate.connectionChanged(true, at: 0)
        XCTAssertFalse(gate.allowsReminder(route: route, at: 0))
        gate.verify(route: route, at: 1)
        gate.receivedLiveSample(route: route, at: 2)
        XCTAssertEqual(gate.phase, .remove)
        XCTAssertFalse(gate.allowsReminder(route: route, at: 2))

        gate.connectionChanged(false, at: 3)
        XCTAssertEqual(gate.phase, .putBack)
        gate.connectionChanged(true, at: 4)
        XCTAssertFalse(gate.receivedLiveSample(route: otherRoute, at: 4.2))
        XCTAssertFalse(gate.allowsReminder(route: otherRoute, at: 4.2))
        XCTAssertTrue(gate.receivedLiveSample(route: route, at: 5))
        XCTAssertTrue(gate.allowsReminder(route: route, at: 5))
        XCTAssertFalse(gate.allowsReminder(route: nil, at: 5))
        XCTAssertFalse(gate.allowsReminder(route: otherRoute, at: 5))
        gate.connectionChanged(false, at: 6)
        XCTAssertFalse(gate.allowsReminder(route: route, at: 6))
    }

    func testExpiredVerificationCannotBeCompletedByLateReconnect() {
        let route = Data([10])
        var gate = HeadphoneWearGate()
        gate.connectionChanged(true, at: 1)
        gate.verify(route: route, at: 2)
        gate.connectionChanged(false, at: 3)
        gate.connectionChanged(true, at: 55)
        gate.receivedLiveSample(route: route, at: 56)
        XCTAssertEqual(gate.phase, .idle)
        XCTAssertTrue(gate.verifiedRoutes.isEmpty)
        XCTAssertFalse(gate.allowsReminder(route: route, at: 56))
    }

    func testReopenedGateResumesOnlyForLiveSamplesFromPreviouslyVerifiedHeadphones() {
        let route = Data([10])
        let secondVerifiedRoute = Data([20])
        let unknownRoute = Data([30])
        var gate = HeadphoneWearGate(verifiedRoutes: [route, secondVerifiedRoute])

        XCTAssertFalse(gate.allowsReminder(route: route, at: 0))
        gate.connectionChanged(true, at: 20)
        XCTAssertFalse(gate.allowsReminder(route: route, at: 20))
        gate.receivedLiveSample(route: route, at: 20.2)
        XCTAssertTrue(gate.allowsReminder(route: route, at: 20.2))
        XCTAssertFalse(gate.allowsReminder(route: secondVerifiedRoute, at: 20.2))
        XCTAssertFalse(gate.allowsReminder(route: route, at: 22))

        gate.receivedLiveSample(route: unknownRoute, at: 22)
        XCTAssertFalse(gate.allowsReminder(route: unknownRoute, at: 22))
        XCTAssertFalse(gate.allowsReminder(route: route, at: 22))
        gate.suspend()
        gate.connectionChanged(true, at: 30)
        XCTAssertFalse(gate.allowsReminder(route: secondVerifiedRoute, at: 30))
        gate.receivedLiveSample(route: secondVerifiedRoute, at: 30.2)
        XCTAssertTrue(gate.allowsReminder(route: secondVerifiedRoute, at: 30.2))
    }

    private func feed(_ reminder: inout HeadphoneMovementReminder, from start: Double = 0, through end: Double,
                      offset: Double = 0, alternateSigns: Bool = false) {
        for tick in Int((start * 5).rounded())...Int((end * 5).rounded()) {
            let time = Double(tick) / 5
            let yaw = offset + 2.8 * sin(time * .pi / 9)
            let sign: Double = alternateSigns && tick.isMultiple(of: 2) ? -1 : 1
            reminder.receive(pose(yaw) * sign, sensor: 1, at: time)
        }
    }

    private func pose(_ angle: Double) -> SIMD4<Double> {
        let radians = angle * .pi / 360
        return SIMD4(0, 0, sin(radians), cos(radians))
    }
}
