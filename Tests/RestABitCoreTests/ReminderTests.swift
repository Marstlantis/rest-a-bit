import XCTest
import RestABitCore

final class ReminderTests: XCTestCase {
    func testDueShoulderGuideTakesPrecedenceOverAirPodsWithoutCheckingTheSensor() {
        var schedule = ReminderSchedule(rules: [.shoulders: ReminderRule(minutes: 1)])
        advance(&schedule, 0)
        advance(&schedule, 60)

        func headphoneCueIsDue() -> Bool {
            XCTFail("A scheduled reminder already has priority")
            return true
        }

        XCTAssertEqual(schedule.nextPresentation(now: 60, idle: 0, allowsHeadphoneCue: true,
                                                 headphoneCueIsDue: headphoneCueIsDue()),
                       .scheduled(ReminderBatch(main: .shoulders)))
    }

    func testAirPodsCueLeavesEightSecondsForScheduledReminders() {
        var schedule = ReminderSchedule(rules: [.blink: ReminderRule(minutes: 1)])
        advance(&schedule, 0)
        advance(&schedule, 51)
        XCTAssertEqual(schedule.nextPresentation(now: 51, idle: 0, allowsHeadphoneCue: true,
                                                 headphoneCueIsDue: true), .headphoneMovement)
        advance(&schedule, 52)
        XCTAssertNil(schedule.nextPresentation(now: 52, idle: 0, allowsHeadphoneCue: true, headphoneCueIsDue: true))
        advance(&schedule, 53, idle: ReminderSchedule.idlePauseAfter)
        XCTAssertEqual(schedule.nextPresentation(now: 53, idle: ReminderSchedule.idlePauseAfter,
                                                 allowsHeadphoneCue: true, headphoneCueIsDue: true), .headphoneMovement)
    }

    func testAirPodsCueWaitsWhilePausedOrExcluded() {
        var schedule = ReminderSchedule()
        schedule.setPause(until: 1_800)
        XCTAssertNil(schedule.nextPresentation(now: 0, idle: 0, allowsHeadphoneCue: true, headphoneCueIsDue: true))
        schedule.setPause(until: nil)
        advance(&schedule, 1, excluded: true)
        XCTAssertNil(schedule.nextPresentation(now: 1, idle: 0, allowsHeadphoneCue: true, headphoneCueIsDue: true))
    }

    func testScreenBreakDefaults() {
        let schedule = ReminderSchedule()
        XCTAssertEqual(schedule.timeLeft(for: .look, now: 0), 1_200)
        XCTAssertEqual(schedule.timeLeft(for: .stand, now: 0), 1_800)
        XCTAssertEqual(Reminder.look.presentationSeconds, 20)
        XCTAssertEqual(Reminder.stand.presentationSeconds, 300)
        XCTAssertNil(schedule.timeLeft(for: .shoulders, now: 0))
        let shoulders = ReminderSchedule(rules: [.shoulders: ReminderRule(minutes: Reminder.shoulders.defaultMinutes)])
        XCTAssertEqual(shoulders.timeLeft(for: .shoulders, now: 0), 9_000)
    }

    func testShoulderReminderWaitsTwoWorkingMinutesAfterCoincidentStandingBreak() {
        var schedule = ReminderSchedule(rules: [
            .look: ReminderRule(enabled: false, minutes: 20),
            .water: ReminderRule(enabled: false, minutes: 40),
            .blink: ReminderRule(enabled: false, minutes: 10),
            .shoulders: ReminderRule(minutes: 150)
        ])
        advance(&schedule, 0)
        advance(&schedule, 9_000)
        XCTAssertEqual(schedule.due(now: 9_000)?.main, .stand)
        let standing = schedule.screenBreak(starting: .stand)
        advance(&schedule, 9_000, resting: true)
        advance(&schedule, 9_300, resting: true)
        schedule.completeScreenBreak(standing, elapsed: 300, eyeBreakDuration: 20, now: 9_300)
        XCTAssertEqual(schedule.timeLeft(for: .shoulders, now: 9_300), 120)
        advance(&schedule, 9_300)
        advance(&schedule, 9_419)
        XCTAssertNil(schedule.due(now: 9_419))
        advance(&schedule, 9_420)
        XCTAssertEqual(schedule.due(now: 9_420)?.main, .shoulders)
    }

    func testShortScreenBreakIntervalsShortenShoulderDeferralWithoutExtendingItTwice() throws {
        var schedule = ReminderSchedule(rules: [
            .stand: ReminderRule(minutes: 1),
            .look: ReminderRule(enabled: false, minutes: 20),
            .water: ReminderRule(enabled: false, minutes: 40),
            .blink: ReminderRule(enabled: false, minutes: 10),
            .shoulders: ReminderRule(minutes: 150)
        ])
        advance(&schedule, 0)
        advance(&schedule, 9_000)
        let standing = try XCTUnwrap(schedule.due(now: 9_000))
        XCTAssertEqual(standing.main, .stand)
        schedule.completeScreenBreak(standing, elapsed: 30, eyeBreakDuration: 20, now: 9_000)
        let gap = try XCTUnwrap(schedule.timeLeft(for: .shoulders, now: 9_000))
        XCTAssertGreaterThan(gap, 0)
        XCTAssertLessThan(gap, 30)
        advance(&schedule, 9_003)
        advance(&schedule, 9_003, resting: true)
        schedule.completeScreenBreak(standing, elapsed: 30, eyeBreakDuration: 20, now: 9_033)
        XCTAssertEqual(schedule.timeLeft(for: .shoulders, now: 9_033), gap - 3)
        advance(&schedule, 9_033)
        advance(&schedule, 9_033 + gap - 3)
        XCTAssertEqual(schedule.due(now: 9_033 + gap - 3)?.main, .shoulders)
    }

    func testShoulderReminderLeadsWaterAndBlinkAndWaterRemainsDueAfterward() {
        var schedule = ReminderSchedule(rules: [
            .stand: ReminderRule(enabled: false, minutes: 30),
            .look: ReminderRule(enabled: false, minutes: 20),
            .water: ReminderRule(enabled: false, minutes: 40),
            .shoulders: ReminderRule(minutes: 150)
        ])
        advance(&schedule, 0)
        advance(&schedule, 8_930)
        schedule.update(ReminderRule(minutes: 1), for: .water)
        advance(&schedule, 8_990)
        XCTAssertNil(schedule.due(now: 8_990))
        advance(&schedule, 9_000)
        XCTAssertEqual(schedule.due(now: 9_000)?.main, .shoulders)
        schedule.notePresentation(.shoulders, now: 9_000)
        XCTAssertEqual(schedule.timeLeft(for: .blink, now: 9_000), 600)
        advance(&schedule, 9_000, resting: true)
        advance(&schedule, 9_120, resting: true)
        schedule.completeShoulderBreak(now: 9_120)
        XCTAssertEqual(schedule.timeLeft(for: .water, now: 9_120), 0)
        advance(&schedule, 9_120)
        advance(&schedule, 9_144)
        XCTAssertNil(schedule.due(now: 9_144))
        advance(&schedule, 9_145)
        XCTAssertEqual(schedule.due(now: 9_145)?.main, .water)
    }

    func testShoulderGuideGivesEachSideTwelveSecondsWithinTwoMinutes() {
        let guide = ShoulderRelaxationTiming.self
        XCTAssertEqual(guide.duration, 120)
        XCTAssertEqual(guide.stepCount, 8)
        XCTAssertEqual(guide.cue(at: 11.99).step, .warmup)
        XCTAssertEqual(guide.cue(at: 12).step, .elbowCircles)
        XCTAssertEqual(guide.cue(at: 24).step, .sideBend)
        XCTAssertEqual(guide.cue(at: 24).remaining, 24)
        XCTAssertEqual(guide.cue(at: 36).remaining, 12)
        XCTAssertEqual(guide.cue(at: 48).step, .neckFlexion)
        XCTAssertEqual(guide.cue(at: 72).step, .cowFace)
        XCTAssertEqual(guide.cue(at: 72).remaining, 24)
        XCTAssertEqual(guide.cue(at: 84).remaining, 12)
        XCTAssertEqual(guide.cue(at: 96).step, .elbowPulldown)
        XCTAssertEqual(guide.cue(at: 119).number, 8)
        XCTAssertEqual(guide.cue(at: 120).remaining, 0)
    }

    func testShoulderGuideNextStartsTheFullNextStep() throws {
        let guide = ShoulderRelaxationTiming.self
        let next = try XCTUnwrap(guide.nextStepStart(at: 7))
        XCTAssertEqual(next, 12)
        XCTAssertEqual(guide.cue(at: next).remaining, 12)
        XCTAssertEqual(guide.nextStepStart(at: 28), 48)
        XCTAssertNil(guide.nextStepStart(at: 108))
    }

    func testCompletingEyeBreakDoesNotResetWaterOrStanding() throws {
        var schedule = ReminderSchedule(rules: [
            .stand: ReminderRule(minutes: 60),
            .blink: ReminderRule(enabled: false, minutes: 10)
        ])
        advance(&schedule, 0)
        advance(&schedule, 1_200)
        let first = try XCTUnwrap(schedule.due(now: 1_200))
        XCTAssertEqual(first, ReminderBatch(main: .look))
        schedule.completeScreenBreak(first, elapsed: 20, eyeBreakDuration: 20, now: 1_200)
        advance(&schedule, 1_220, resting: true)
        advance(&schedule, 1_221)
        advance(&schedule, 2_421)
        let second = try XCTUnwrap(schedule.due(now: 2_421))
        XCTAssertEqual(second, ReminderBatch(main: .look))
        schedule.completeScreenBreak(second, elapsed: 20, eyeBreakDuration: 20, now: 2_421)
        XCTAssertEqual(schedule.timeLeft(for: .stand, now: 2_421), 1_200)
        XCTAssertEqual(schedule.timeLeft(for: .water, now: 2_421), 0)
    }

    func testStandingAlsoRestartsEyeTimerWhenEnoughTimeWasTaken() {
        var schedule = ReminderSchedule(rules: [.look: ReminderRule(minutes: 31)])
        advance(&schedule, 0)
        advance(&schedule, 1_800)
        XCTAssertEqual(schedule.due(now: 1_800), ReminderBatch(main: .stand))
        XCTAssertEqual(schedule.timeLeft(for: .look, now: 1_800), 60)
        let rest = schedule.screenBreak(starting: .stand)
        XCTAssertEqual(rest, ReminderBatch(main: .stand, included: [.stand, .look]))
        advance(&schedule, 1_835, resting: true)
        schedule.completeScreenBreak(rest, elapsed: 35, eyeBreakDuration: 35, now: 1_835)
        XCTAssertEqual(schedule.timeLeft(for: .look, now: 1_835), 1_860)
        XCTAssertEqual(schedule.timeLeft(for: .stand, now: 1_835), 1_800)
        XCTAssertEqual(schedule.timeLeft(for: .water, now: 1_835), 600)
    }

    func testShortStandingBreakKeepsThePendingEyeReminder() {
        var schedule = ReminderSchedule(rules: [.look: ReminderRule(minutes: 30)])
        advance(&schedule, 0)
        advance(&schedule, 1_800)
        let rest = schedule.screenBreak(starting: .stand)
        advance(&schedule, 1_820, resting: true)
        schedule.completeScreenBreak(rest, elapsed: 20, eyeBreakDuration: 35, now: 1_820)
        XCTAssertEqual(schedule.timeLeft(for: .look, now: 1_820), 0)
        XCTAssertEqual(schedule.timeLeft(for: .stand, now: 1_820), 1_800)
        advance(&schedule, 1_821)
        XCTAssertEqual(schedule.due(now: 1_821), ReminderBatch(main: .look))
    }

    func testStandingBreakOmitsDisabledEyeBreak() {
        let schedule = ReminderSchedule(rules: [.look: ReminderRule(enabled: false, minutes: 20)])
        XCTAssertEqual(schedule.screenBreak(starting: .stand), ReminderBatch(main: .stand))
    }

    func testLongStandingBreakPreservesOtherRemindersUntilIdleAfterTheBreak() {
        var schedule = ReminderSchedule()
        advance(&schedule, 0)
        advance(&schedule, 1_800)
        let rest = schedule.screenBreak(starting: .stand)
        advance(&schedule, 1_800, resting: true)
        advance(&schedule, 2_399, idle: 599, resting: true)
        XCTAssertEqual(schedule.timeLeft(for: .water, now: 2_399), 600)
        advance(&schedule, 2_400, idle: 600, resting: true)
        XCTAssertEqual(schedule.timeLeft(for: .water, now: 2_400), 600)
        advance(&schedule, 2_520, idle: 720)
        schedule.completeScreenBreak(rest, elapsed: 720, eyeBreakDuration: 20, now: 2_520)
        XCTAssertEqual(schedule.timeLeft(for: .water, now: 2_520), 600)
        XCTAssertEqual(schedule.timeLeft(for: .look, now: 2_520), 1_200)
        advance(&schedule, 3_119, idle: 1_319)
        XCTAssertEqual(schedule.timeLeft(for: .water, now: 3_119), 600)
        advance(&schedule, 3_120, idle: 1_320)
        XCTAssertEqual(schedule.timeLeft(for: .water, now: 3_120), 2_400)
    }

    func testInputAfterStandingBreakClearsTheIdleCredit() {
        var schedule = ReminderSchedule()
        advance(&schedule, 0)
        advance(&schedule, 1_800)
        advance(&schedule, 1_800, resting: true)
        advance(&schedule, 2_520, idle: 720)
        advance(&schedule, 2_521, idle: 0.5)
        advance(&schedule, 2_522, idle: 1.5)
        advance(&schedule, 3_119, idle: 598.5)
        XCTAssertEqual(schedule.timeLeft(for: .water, now: 3_119), 599)
        advance(&schedule, 3_121, idle: 600.5)
        XCTAssertEqual(schedule.timeLeft(for: .water, now: 3_121), 2_400)
    }

    func testStandingAndEyeBreakMergeWithoutConsumingWater() throws {
        var schedule = ReminderSchedule(rules: [
            .look: ReminderRule(minutes: 1),
            .water: ReminderRule(minutes: 1),
            .stand: ReminderRule(minutes: 1)
        ])
        advance(&schedule, 0)
        advance(&schedule, 60)
        let batch = try XCTUnwrap(schedule.due(now: 60))
        XCTAssertEqual(batch, ReminderBatch(main: .stand, included: [.stand, .look]))
        schedule.notePresentation(batch.main, now: 60)
        schedule.finish(batch)
        XCTAssertEqual(schedule.timeLeft(for: .water, now: 60), 0)
        advance(&schedule, 99)
        XCTAssertNil(schedule.due(now: 99))
        advance(&schedule, 100)
        XCTAssertEqual(schedule.due(now: 100), ReminderBatch(main: .water))
    }

    func testHigherPriorityBreakDoesNotStartEarly() {
        var schedule = ReminderSchedule(rules: [.look: ReminderRule(minutes: 1), .stand: ReminderRule(minutes: 2)])
        advance(&schedule, 0)
        advance(&schedule, 60)
        XCTAssertEqual(schedule.due(now: 60), ReminderBatch(main: .look))
        advance(&schedule, 90)
        XCTAssertNil(schedule.due(now: 90))
        XCTAssertEqual(schedule.next(now: 90)?.0, .stand)
        advance(&schedule, 120)
        XCTAssertEqual(schedule.due(now: 120), ReminderBatch(main: .stand, included: [.stand, .look]))
    }

    func testOverdueWaterGetsItsOwnReminderAfterTheFullScreenRest() throws {
        var schedule = ReminderSchedule(rules: [.look: ReminderRule(minutes: 1), .water: ReminderRule(minutes: 1)])
        advance(&schedule, 0)
        advance(&schedule, 60)
        let batch = try XCTUnwrap(schedule.due(now: 60))
        XCTAssertEqual(batch, ReminderBatch(main: .look))
        schedule.notePresentation(batch.main, now: 60)
        advance(&schedule, 61, resting: true)
        advance(&schedule, 102, resting: true)
        schedule.completeScreenBreak(batch, elapsed: 41, eyeBreakDuration: 20, now: 102)
        advance(&schedule, 103)
        advance(&schedule, 126)
        XCTAssertNil(schedule.due(now: 126))
        advance(&schedule, 127)
        XCTAssertEqual(schedule.due(now: 127), ReminderBatch(main: .water))
    }

    func testSnoozingKeepsFiveMinutesAndDoesNotJoinEarly() throws {
        var schedule = ReminderSchedule(rules: [
            .look: ReminderRule(minutes: 1),
            .water: ReminderRule(minutes: 4),
            .stand: ReminderRule(enabled: false, minutes: 60)
        ])
        advance(&schedule, 0)
        advance(&schedule, 60)
        schedule.snooze(try XCTUnwrap(schedule.due(now: 60)), now: 60)
        advance(&schedule, 70)
        XCTAssertNil(schedule.due(now: 70), "The old heads-up deadline does not make a break due")
        advance(&schedule, 240)
        XCTAssertEqual(schedule.due(now: 240), ReminderBatch(main: .water))
        schedule.finish(ReminderBatch(main: .water))
        advance(&schedule, 360)
        XCTAssertEqual(schedule.due(now: 360), ReminderBatch(main: .look))
    }

    func testExclusionFreezesCountersAndAddsGracePeriod() {
        var schedule = shortSchedule()
        advance(&schedule, 0)
        advance(&schedule, 59)
        advance(&schedule, 59, excluded: true)
        advance(&schedule, 180, excluded: true)
        advance(&schedule, 181)
        advance(&schedule, 182)
        XCTAssertNil(schedule.due(now: 182))
        XCTAssertNil(schedule.due(now: 210))
        XCTAssertEqual(schedule.due(now: 211), ReminderBatch(main: .look))
    }

    func testPresentationDelayIncludesGracePeriodAndCooldown() {
        var schedule = shortSchedule()
        advance(&schedule, 0)
        advance(&schedule, 60)
        advance(&schedule, 61, excluded: true)
        advance(&schedule, 62)
        XCTAssertEqual(schedule.presentationDelay(for: 0, now: 62), 30)
        XCTAssertEqual(schedule.nextScreenBreakProgress(now: 62), 0.5)
        XCTAssertEqual(schedule.presentationDelay(for: 45, now: 62), 45)
        XCTAssertEqual(schedule.presentationDelay(for: 0, now: 62, notBefore: 100), 38)
        advance(&schedule, 91)
        XCTAssertEqual(schedule.presentationDelay(for: 0, now: 91), 1)
        XCTAssertNil(schedule.due(now: 91))
        advance(&schedule, 92)
        XCTAssertEqual(schedule.presentationDelay(for: 0, now: 92), 0)
        XCTAssertEqual(schedule.due(now: 92), ReminderBatch(main: .look))
    }

    func testBriefIdlePreservesScreenBreakProgressAndDoesNotPresentWhileIdle() {
        var schedule = shortSchedule()
        advance(&schedule, 0)
        advance(&schedule, 59)
        advance(&schedule, 119, idle: 120)
        advance(&schedule, 299, idle: 300)
        XCTAssertEqual(schedule.nextScreenBreak(now: 299)?.1, 1)
        XCTAssertNil(schedule.due(now: 299))

        advance(&schedule, 300)
        XCTAssertNil(schedule.due(now: 300))
        advance(&schedule, 301)
        XCTAssertEqual(schedule.due(now: 301), ReminderBatch(main: .look))
    }

    func testLongIdleAndWakeClearOverdueReminders() {
        var schedule = shortSchedule()
        advance(&schedule, 0)
        advance(&schedule, 59)
        advance(&schedule, 600, idle: 600)
        advance(&schedule, 601)
        XCTAssertEqual(schedule.timeLeft(for: .look, now: 601), 60)
        advance(&schedule, 661)
        XCTAssertNotNil(schedule.due(now: 661))
        schedule.reset()
        advance(&schedule, 2_500)
        XCTAssertEqual(schedule.timeLeft(for: .look, now: 2_500), 60)
    }

    func testPauseDoesNotCountTimeUntilResumed() {
        var schedule = shortSchedule()
        advance(&schedule, 0)
        advance(&schedule, 50)
        schedule.setPause(until: 1_850)
        advance(&schedule, 1_849)
        XCTAssertNil(schedule.due(now: 1_849))
        advance(&schedule, 1_850)
        XCTAssertEqual(schedule.timeLeft(for: .look, now: 1_850), 10)
        advance(&schedule, 1_860)
        XCTAssertEqual(schedule.due(now: 1_860), ReminderBatch(main: .look))
    }

    func testBlinkIsEnabledAtTenMinutesForExistingPreferences() {
        var schedule = ReminderSchedule(rules: [.look: ReminderRule(minutes: 25)])
        XCTAssertEqual(schedule.rules[.blink], ReminderRule(minutes: 10))
        advance(&schedule, 0)
        advance(&schedule, 599)
        XCTAssertNil(schedule.due(now: 599))
        advance(&schedule, 600)
        XCTAssertEqual(schedule.due(now: 600), ReminderBatch(main: .blink))
        schedule.finish(ReminderBatch(main: .blink))
        XCTAssertEqual(schedule.timeLeft(for: .look, now: 600), 900)
    }

    func testBlinkWaitsForUpcomingEdgeReminderWithoutStartingItEarly() {
        var schedule = ReminderSchedule(rules: [
            .blink: ReminderRule(minutes: 1), .look: ReminderRule(minutes: 3)
        ])
        advance(&schedule, 0)
        advance(&schedule, 60)
        XCTAssertNil(schedule.due(now: 60))
        XCTAssertEqual(schedule.next(now: 60)?.0, .look)
        XCTAssertEqual(schedule.next(now: 60)?.1, 120)

        advance(&schedule, 180)
        XCTAssertEqual(schedule.due(now: 180), ReminderBatch(main: .look))
    }

    func testSimultaneousBlinkIsSkippedWhenStandingReminderAppears() throws {
        var schedule = ReminderSchedule(rules: [
            .blink: ReminderRule(minutes: 2), .stand: ReminderRule(minutes: 2)
        ])
        advance(&schedule, 0)
        advance(&schedule, 120)
        let batch = try XCTUnwrap(schedule.due(now: 120))
        XCTAssertEqual(batch, ReminderBatch(main: .stand))

        schedule.notePresentation(batch.main, now: 120)
        schedule.finish(batch)
        XCTAssertEqual(schedule.timeLeft(for: .blink, now: 120), 120)
        XCTAssertNil(schedule.due(now: 120))
    }

    func testEdgeReminderSkipsUpcomingBlinkInItsWindow() throws {
        var schedule = ReminderSchedule(rules: [
            .blink: ReminderRule(minutes: 3), .look: ReminderRule(minutes: 2)
        ])
        advance(&schedule, 0)
        advance(&schedule, 120)
        let batch = try XCTUnwrap(schedule.due(now: 120))
        XCTAssertEqual(batch, ReminderBatch(main: .look))
        XCTAssertEqual(schedule.timeLeft(for: .blink, now: 120), 60)

        schedule.notePresentation(batch.main, now: 120)
        XCTAssertEqual(schedule.timeLeft(for: .blink, now: 120), 180)
    }

    func testEdgeReminderKeepsBlinkOutsideItsWindow() {
        var schedule = ReminderSchedule(rules: [.look: ReminderRule(minutes: 2)])
        advance(&schedule, 0)
        advance(&schedule, 120)
        schedule.notePresentation(.look, now: 120)
        XCTAssertEqual(schedule.timeLeft(for: .blink, now: 120), 480)
    }

    func testWaterOutranksBlinkAndSkipsTheNearbyBlink() {
        var schedule = ReminderSchedule(rules: [
            .blink: ReminderRule(minutes: 1), .water: ReminderRule(minutes: 1)
        ])
        advance(&schedule, 0)
        advance(&schedule, 60)
        let batch = ReminderBatch(main: .water)
        XCTAssertEqual(schedule.due(now: 60), batch)
        schedule.notePresentation(.water, now: 60)
        schedule.finish(batch)
        XCTAssertEqual(schedule.timeLeft(for: .blink, now: 60), 60)
        XCTAssertNil(schedule.due(now: 60))
    }

    func testMenuBarProgressTracksOnlyTheNextScreenBreak() {
        var schedule = ReminderSchedule(rules: [.look: ReminderRule(minutes: 20)])
        advance(&schedule, 0)
        XCTAssertEqual(schedule.nextScreenBreakProgress(now: 0), 0)
        advance(&schedule, 600)
        XCTAssertEqual(schedule.next(now: 600)?.0, .blink)
        XCTAssertEqual(schedule.nextScreenBreakProgress(now: 600), 0.5)
        advance(&schedule, 1_200)
        XCTAssertEqual(schedule.nextScreenBreakProgress(now: 1_200), 1)
        schedule.finish(ReminderBatch(main: .look))
        XCTAssertEqual(schedule.nextScreenBreak(now: 1_200)?.0, .stand)
        XCTAssertEqual(schedule.nextScreenBreakProgress(now: 1_200) ?? -1, 2.0 / 3, accuracy: 0.0001)
    }

    func testMenuBarProgressUsesTheFiveMinuteSnoozeDuration() {
        var schedule = shortSchedule()
        advance(&schedule, 0)
        advance(&schedule, 60)
        schedule.snooze(ReminderBatch(main: .look), now: 60)
        XCTAssertEqual(schedule.nextScreenBreakProgress(now: 60), 0)
        XCTAssertEqual(schedule.nextScreenBreakProgress(now: 210), 0.5)
        XCTAssertEqual(schedule.nextScreenBreakProgress(now: 360), 1)
        schedule.update(ReminderRule(enabled: false, minutes: 1), for: .look)
        XCTAssertNil(schedule.nextScreenBreakProgress(now: 360))
    }

    private func shortSchedule() -> ReminderSchedule {
        ReminderSchedule(rules: [
            .look: ReminderRule(minutes: 1),
            .water: ReminderRule(enabled: false, minutes: 40),
            .stand: ReminderRule(enabled: false, minutes: 60)
        ])
    }

    private func advance(_ schedule: inout ReminderSchedule, _ time: Double, idle: Double = 0,
                         excluded: Bool = false, resting: Bool = false) {
        schedule.advance(to: time, idle: idle, excluded: excluded, resting: resting)
    }
}
