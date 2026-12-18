import RestABitCore
import XCTest

final class HeadphoneWalkingResetTests: XCTestCase {
    func testLateStopInvalidatesShortWalkEvenWhenPolledEverySecond() {
        for arrival in [104.0, 119.0] {
            var walk = HeadphoneWalkingReset(sessionStart: 95)
            walk.observe(.confidentWalk, at: arrival, reportedStart: 100)
            let stop = max(112, arrival + 2)
            for tick in stride(from: arrival, to: stop, by: 1) {
                XCTAssertFalse(walk.takeConfirmedWalk(at: tick))
            }
            walk.observe(.other, at: stop, reportedStart: 108)
            XCTAssertFalse(walk.takeConfirmedWalk(at: stop + 1))
        }
    }

    func testKnownTenSecondsNeedNoAdditionalWait() {
        for end in [HeadphoneWalkingReset.Observation.other, .confidentWalk] {
            var walk = HeadphoneWalkingReset()
            walk.observe(.confidentWalk, at: 101, reportedStart: 100)
            walk.observe(end, at: 111, reportedStart: 110)
            XCTAssertTrue(walk.takeConfirmedWalk(at: 111))
            XCTAssertFalse(walk.takeConfirmedWalk(at: 115))
        }
    }

    func testDelayedClassificationUsesBothActivityBoundaries() {
        var movement = HeadphoneWalkingReset(sessionStart: 95)
        movement.observe(.confidentWalk, at: 104, reportedStart: 100)
        movement.observe(.other, at: 112, reportedStart: 111)
        XCTAssertTrue(movement.takeConfirmedWalk(at: 113))
        XCTAssertFalse(movement.takeConfirmedWalk(at: 114))

        movement.observe(.confidentWalk, at: 120, reportedStart: 120)
        movement.observe(.other, at: 134, reportedStart: 128)
        XCTAssertFalse(movement.takeConfirmedWalk(at: 134))
    }

    func testClassificationCannotUseTimeBeforeVerificationOrReorderTheStream() {
        var movement = HeadphoneWalkingReset(sessionStart: 200)
        movement.observe(.confidentWalk, at: 200, reportedStart: 160)
        XCTAssertFalse(movement.takeConfirmedWalk(at: 209))
        XCTAssertFalse(movement.takeConfirmedWalk(at: 210))
        XCTAssertTrue(movement.takeConfirmedWalk(at: 213))
        movement.observe(.other, at: 214, reportedStart: 212)
        XCTAssertFalse(movement.observe(.confidentWalk, at: 215, reportedStart: 207))
        XCTAssertFalse(movement.takeConfirmedWalk(at: 228))
    }

    func testTickTakenBeforeTheCompletionCallbackDoesNotConsumeIt() {
        var movement = HeadphoneWalkingReset()
        movement.observe(.confidentWalk, at: 110, reportedStart: 109)
        movement.observe(.other, at: 121, reportedStart: 120)
        XCTAssertFalse(movement.takeConfirmedWalk(at: 120.99))
        XCTAssertTrue(movement.takeConfirmedWalk(at: 122))
    }

    func testBriefClassificationsDoNotAddUpToAConfirmedWalk() {
        var movement = HeadphoneWalkingReset()
        movement.observe(.confidentWalk, at: 100)
        movement.observe(.other, at: 105)
        movement.observe(.confidentWalk, at: 106)
        movement.observe(.other, at: 112)
        XCTAssertFalse(movement.takeConfirmedWalk(at: 112))
    }

    func testSustainedWalkIsCreditedOnceEvenWithRepeatedUpdates() {
        var movement = HeadphoneWalkingReset()
        movement.observe(.confidentWalk, at: 100)
        movement.observe(.confidentWalk, at: 105)
        XCTAssertFalse(movement.takeConfirmedWalk(at: 109.9))
        XCTAssertFalse(movement.takeConfirmedWalk(at: 110))
        XCTAssertFalse(movement.takeConfirmedWalk(at: 112.99))
        XCTAssertTrue(movement.takeConfirmedWalk(at: 113))
        movement.observe(.confidentWalk, at: 120)
        XCTAssertFalse(movement.takeConfirmedWalk(at: 130))
        movement.observe(.other, at: 131)
        XCTAssertFalse(movement.takeConfirmedWalk(at: 132))
        movement.observe(.confidentWalk, at: 140)
        XCTAssertFalse(movement.takeConfirmedWalk(at: 150))
        XCTAssertTrue(movement.takeConfirmedWalk(at: 153))
    }

    func testCompletedWalkCanBeCreditedOnNextTickAndThenExpires() {
        var movement = HeadphoneWalkingReset()
        movement.observe(.confidentWalk, at: 100)
        movement.observe(.other, at: 110.2)
        XCTAssertTrue(movement.takeConfirmedWalk(at: 111))
        XCTAssertFalse(movement.takeConfirmedWalk(at: 112))
        movement.observe(.confidentWalk, at: 120)
        movement.observe(.other, at: 131)
        XCTAssertFalse(movement.takeConfirmedWalk(at: 135))
    }

    func testConfidenceDipBoundsTheConfirmationWindowWithoutCreditingSameWalkTwice() {
        var movement = HeadphoneWalkingReset()
        movement.observe(.confidentWalk, at: 100)
        movement.observe(.uncertainWalk, at: 105)
        movement.observe(.confidentWalk, at: 106)
        XCTAssertFalse(movement.takeConfirmedWalk(at: 110))
        XCTAssertFalse(movement.takeConfirmedWalk(at: 116))
        movement.observe(.uncertainWalk, at: 117)
        XCTAssertTrue(movement.takeConfirmedWalk(at: 117))
        movement.observe(.confidentWalk, at: 118)
        XCTAssertTrue(movement.hasConfirmedCurrentWalk)
        XCTAssertFalse(movement.takeConfirmedWalk(at: 130))
        movement.observe(.other, at: 131)
        XCTAssertFalse(movement.hasConfirmedCurrentWalk)
    }

    func testLostConnectionDiscardsTheCandidateAndPendingConfirmation() {
        var movement = HeadphoneWalkingReset()
        movement.observe(.confidentWalk, at: 100)
        movement.observe(.other, at: 110.2)
        movement = HeadphoneWalkingReset()
        XCTAssertFalse(movement.takeConfirmedWalk(at: 111))
        movement.observe(.confidentWalk, at: 112)
        XCTAssertFalse(movement.takeConfirmedWalk(at: 120))
    }
}
