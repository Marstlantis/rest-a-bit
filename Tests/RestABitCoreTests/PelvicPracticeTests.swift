import XCTest
@testable import RestABitCore

final class PelvicPracticeTests: XCTestCase {
    func testEachRoundIncludesFullReleaseAndFinishesAfterTheFifthRound() {
        XCTAssertEqual(PelvicPracticeTiming.cue(elapsed: 0).phase, .prepare)
        XCTAssertEqual(PelvicPracticeTiming.cue(elapsed: 0).secondsLeft, 3)
        for round in 1...5 {
            let start = 3 + Double(round - 1) * 9
            let squeeze = PelvicPracticeTiming.cue(elapsed: start)
            let release = PelvicPracticeTiming.cue(elapsed: start + 3)
            XCTAssertEqual(squeeze.phase, .squeeze)
            XCTAssertEqual(squeeze.secondsLeft, 3)
            XCTAssertEqual(squeeze.round, round)
            XCTAssertEqual(release.phase, .release)
            XCTAssertEqual(release.secondsLeft, 6)
            XCTAssertEqual(release.round, round)
        }
        XCTAssertEqual(PelvicPracticeTiming.cue(elapsed: 47.9).phase, .release)
        let finished = PelvicPracticeTiming.cue(elapsed: 48)
        XCTAssertEqual(finished.phase, .finished)
        XCTAssertEqual(finished.round, 5)
        XCTAssertEqual(finished.secondsLeft, 0)
        XCTAssertEqual(PelvicPracticeTiming.cue(elapsed: 100), finished)
    }

    func testCountdownRingResetsOnEveryPhaseAndAgreesWithSeconds() {
        let timing = PelvicPracticeTiming.self
        XCTAssertEqual(timing.cue(elapsed: -1).phaseRemaining, 1)
        XCTAssertEqual(timing.cue(elapsed: 1.5).phaseRemaining, 0.5)
        for round in 0..<5 {
            let start = 3 + Double(round * 9)
            for (offset, seconds) in [(0.0, 3.0), (3.0, 6.0)] {
                XCTAssertEqual(timing.cue(elapsed: start + offset).phaseRemaining, 1)
                let half = timing.cue(elapsed: start + offset + seconds / 2)
                XCTAssertEqual(half.phaseRemaining, 0.5)
                XCTAssertEqual(half.secondsLeft, Int(ceil(seconds / 2)))
                let end = timing.cue(elapsed: start + offset + seconds - 0.01)
                XCTAssertLessThan(end.phaseRemaining, 0.01)
                XCTAssertEqual(end.secondsLeft, 1)
            }
        }
        XCTAssertEqual(timing.cue(elapsed: 48).phaseRemaining, 0)
    }

    func testSnoozeDelaysScheduledInvitationOnlyAndRetainsFiveMinutes() {
        var schedule = ReminderSchedule(rules: practiceOnly(minutes: 1))
        schedule.advance(to: 0, idle: 0, excluded: false, resting: false)
        schedule.advance(to: 60, idle: 0, excluded: false, resting: false)
        let batch = ReminderBatch(main: .pelvicFloor)
        schedule.resolve(batch, as: .snoozed, now: 60, origin: .manual)
        XCTAssertEqual(schedule.due(now: 60), batch)
        schedule.resolve(batch, as: .snoozed, now: 60)
        schedule.advance(to: 359, idle: 0, excluded: false, resting: false)
        XCTAssertNil(schedule.due(now: 359))
        schedule.advance(to: 360, idle: 0, excluded: false, resting: false)
        XCTAssertEqual(schedule.due(now: 360), batch)
    }

    func testPracticeDefaultsOffAndRunsBeyondTwoIntervalsWhenEnabled() {
        XCTAssertEqual(ReminderSchedule().rules[.pelvicFloor], .init(enabled: false, minutes: 120))
        var schedule = ReminderSchedule(rules: practiceOnly())
        schedule.advance(to: 0, idle: 0, excluded: false, resting: false)
        for cycle in 1...3 {
            let time = Double(cycle * 120 * 60)
            schedule.advance(to: time - 1, idle: 0, excluded: false, resting: false)
            XCTAssertNil(schedule.due(now: time - 1))
            schedule.advance(to: time, idle: 0, excluded: false, resting: false)
            XCTAssertEqual(schedule.due(now: time)?.main, .pelvicFloor)
            schedule.finish(.init(main: .pelvicFloor))
        }
    }

    func testPracticeWaitsWhenAnEyeBreakIsDueWithinItsDuration() {
        var schedule = ReminderSchedule(rules: [.look: .init(minutes: 2), .pelvicFloor: .init(minutes: 1)])
        schedule.advance(to: 0, idle: 0, excluded: false, resting: false)
        schedule.advance(to: 75, idle: 0, excluded: false, resting: false)
        XCTAssertNil(schedule.due(now: 75))
        schedule.advance(to: 120, idle: 0, excluded: false, resting: false)
        XCTAssertEqual(schedule.due(now: 120)?.main, .look)
        schedule.finish(.init(main: .look))
        XCTAssertEqual(schedule.due(now: 120)?.main, .pelvicFloor)
    }

    func testWaterDueShortlyTakesPrecedenceOverPractice() {
        var rules = practiceOnly(minutes: 1)
        rules[.water] = .init(minutes: 2)
        var schedule = ReminderSchedule(rules: rules)
        schedule.advance(to: 0, idle: 0, excluded: false, resting: false)
        schedule.advance(to: 109, idle: 0, excluded: false, resting: false)
        XCTAssertNil(schedule.due(now: 109))
        schedule.advance(to: 120, idle: 0, excluded: false, resting: false)
        XCTAssertEqual(schedule.due(now: 120)?.main, .water)
        schedule.finish(.init(main: .water))
        XCTAssertEqual(schedule.due(now: 120)?.main, .pelvicFloor)
    }

    func testPracticeConsumesOnlyAnOverlappingBlinkCue() {
        var rules = practiceOnly(minutes: 1)
        rules[.blink] = .init(minutes: 1)
        var schedule = ReminderSchedule(rules: rules)
        schedule.advance(to: 0, idle: 0, excluded: false, resting: false)
        schedule.advance(to: 60, idle: 0, excluded: false, resting: false)
        XCTAssertEqual(schedule.due(now: 60)?.main, .pelvicFloor)
        schedule.notePresentation(.pelvicFloor, now: 60)
        schedule.finish(.init(main: .pelvicFloor))
        XCTAssertEqual(schedule.timeLeft(for: .blink, now: 60), 60)
        XCTAssertNil(schedule.due(now: 60))

        rules[.blink] = .init(minutes: 2)
        schedule = ReminderSchedule(rules: rules)
        schedule.advance(to: 0, idle: 0, excluded: false, resting: false)
        schedule.advance(to: 60, idle: 0, excluded: false, resting: false)
        schedule.notePresentation(.pelvicFloor, now: 60)
        XCTAssertEqual(schedule.timeLeft(for: .blink, now: 60), 60)
    }

    func testShortEyeBreakIntervalLeavesRoomForPractice() {
        var rules = practiceOnly(minutes: 1)
        rules[.look] = .init(minutes: 1)
        var schedule = ReminderSchedule(rules: rules)
        schedule.advance(to: 0, idle: 0, excluded: false, resting: false)
        schedule.advance(to: 60, idle: 0, excluded: false, resting: false)
        XCTAssertEqual(schedule.due(now: 60)?.main, .look)
        schedule.finish(.init(main: .look))
        schedule.advance(to: 66, idle: 0, excluded: false, resting: false)
        XCTAssertEqual(schedule.due(now: 66)?.main, .pelvicFloor)
    }

    private func practiceOnly(minutes: Int = 120) -> [Reminder: ReminderRule] {
        Dictionary(uniqueKeysWithValues: Reminder.allCases.map { kind in
            (kind, ReminderRule(enabled: kind == .pelvicFloor, minutes: minutes))
        })
    }
}
