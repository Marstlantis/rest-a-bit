import XCTest
import RestABitCore

final class NudgePolicyTests: XCTestCase {
    func testDemoCanStartButDoesNotConsumeOrCarryARealReminder() {
        for reminder in [Reminder.look, .stand] {
            let scheduled = NudgePolicy(reminder, mode: .scheduled)
            XCTAssertTrue(scheduled.recordsReminder)
            XCTAssertTrue(scheduled.offersBreak)
            XCTAssertTrue(scheduled.usesEdgeEntrance)
            XCTAssertTrue(scheduled.showsBlinkCue)
            XCTAssertTrue(scheduled.autoStarts(enabled: true))
            XCTAssertFalse(scheduled.autoStarts(enabled: false))
            let demo = NudgePolicy(reminder, mode: .demo)
            XCTAssertTrue(demo.offersBreak)
            XCTAssertTrue(demo.autoStarts(enabled: false))
            XCTAssertFalse(demo.recordsReminder)
            XCTAssertFalse(demo.showsBlinkCue)
        }
    }

    func testPreviewAndFallbackCannotStartAnotherBreak() {
        for reminder in [Reminder.look, .stand, .water] {
            for mode: NudgePolicy.Mode in [.preview, .fallback(recordReminder: true), .fallback(recordReminder: false)] {
                let policy = NudgePolicy(reminder, mode: mode)
                XCTAssertFalse(policy.offersBreak)
                XCTAssertFalse(policy.autoStarts(enabled: true))
                XCTAssertFalse(policy.showsBlinkCue)
                XCTAssertEqual(policy.usesEdgeEntrance, mode == .preview && reminder != .water)
                XCTAssertEqual(policy.recordsReminder, mode == .fallback(recordReminder: true))
                if mode == .preview { XCTAssertEqual(policy.duration, 6) }
            }
        }
        let water = NudgePolicy(.water, mode: .scheduled)
        XCTAssertTrue(water.recordsReminder)
        XCTAssertFalse(water.offersBreak)
        XCTAssertFalse(water.autoStarts(enabled: true))
        XCTAssertEqual(water.duration, 12)
    }
}
