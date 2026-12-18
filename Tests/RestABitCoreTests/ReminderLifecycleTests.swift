import XCTest
import RestABitCore

final class ReminderLifecycleTests: XCTestCase {
    private func schedule(_ minutes: [Reminder: Int]) -> ReminderSchedule {
        ReminderSchedule(rules: Dictionary(uniqueKeysWithValues: Reminder.allCases.map {
            ($0, ReminderRule(enabled: minutes[$0] != nil, minutes: minutes[$0] ?? $0.defaultMinutes))
        }))
    }

    private func advance(_ schedule: inout ReminderSchedule, _ time: Double, date: Date? = nil) {
        schedule.advance(to: time, idle: 0, excluded: false, resting: false, date: date)
    }

    func testWalkingRestartsStandingAndLetsDueEyeReminderAppearByItself() throws {
        var s = schedule([.stand: 30, .look: 30, .water: 30, .shoulders: 150])
        advance(&s, 0)
        s.advance(to: 1_800, idle: 0, excluded: false, resting: false, verifiedMovementAt: 1_800)
        XCTAssertEqual(s.due(now: 1_800)?.included, [.stand, .look])
        s.resetStandingAfterWalking()
        XCTAssertEqual(s.timeLeft(for: .stand, now: 1_800), 1_800)
        XCTAssertEqual(s.timeLeft(for: .water, now: 1_800), 0)
        XCTAssertEqual(s.timeLeft(for: .shoulders, now: 1_800), 7_200)
        XCTAssertEqual(s.due(now: 1_800), ReminderBatch(main: .look))
    }

    func testMergedTimeoutRetiresBothRemindersAndLeavesWaterPending() throws {
        var s = schedule([.stand: 30, .look: 30, .water: 30])
        advance(&s, 0)
        advance(&s, 1_800)
        let batch = try XCTUnwrap(s.due(now: 1_800))
        XCTAssertEqual(batch.included, [.stand, .look])
        s.notePresentation(batch.main, now: 1_800)
        advance(&s, 1_810)
        s.resolve(batch, as: .timedOut, now: 1_810)
        advance(&s, 1_816)
        XCTAssertNil(s.due(now: 1_816))
        XCTAssertEqual(s.timeLeft(for: .look, now: 1_816), 1_794)
        XCTAssertEqual(s.timeLeft(for: .stand, now: 1_816), 1_794)
        advance(&s, 1_840)
        XCTAssertEqual(s.due(now: 1_840)?.main, .water)
    }

    func testSnoozedBatchSurvivesAnInterruptionAndTimesOutTogether() throws {
        var s = schedule([.stand: 30, .look: 30])
        advance(&s, 0)
        advance(&s, 1_800)
        let batch = try XCTUnwrap(s.due(now: 1_800))
        s.resolve(batch, as: .snoozed, now: 1_804)
        advance(&s, 2_103)
        XCTAssertNil(s.due(now: 2_103))
        advance(&s, 2_104)
        XCTAssertEqual(s.due(now: 2_104), batch)
        s.resolve(batch, as: .interrupted, now: 2_104)
        XCTAssertEqual(s.due(now: 2_104), batch)
        s.resolve(batch, as: .timedOut, now: 2_114)
        XCTAssertNil(s.due(now: 2_120))
    }

    func testPracticeOnlyCountsAnAnsweredInvitationOrACompletedManualSession() {
        for kind in [Reminder.pelvicFloor, .shoulders] {
            var due = schedule([kind: 120])
            let batch = ReminderBatch(main: kind)
            advance(&due, 0)
            advance(&due, 7_200)
            due.notePresentation(kind, now: 7_200)
            due.resolve(batch, as: .interrupted, now: 7_201)
            due.resolve(batch, as: .skipped, now: 7_202, origin: .manual)
            due.resolve(batch, as: .completed, now: 7_203, origin: .preview)
            XCTAssertEqual(due.due(now: 7_203), batch)
            for outcome in [ReminderSchedule.Outcome.skipped, .timedOut, .completed] {
                var answered = due
                answered.resolve(batch, as: outcome, now: 7_212)
                XCTAssertEqual(answered.timeLeft(for: kind, now: 7_212), 7_200)
            }
            due.resolve(batch, as: .completed, now: 7_250, origin: .manual)
            XCTAssertEqual(due.timeLeft(for: kind, now: 7_250), 7_200)
        }
    }

    func testUnansweredManualInvitationsExpireWithoutUsingARegularReminder() {
        for kind in [Reminder.shoulders, .pelvicFloor] {
            var due = schedule([kind: 1])
            advance(&due, 0)
            advance(&due, 60)
            XCTAssertEqual(ReminderSchedule.Origin.manual.invitationSeconds(for: kind), 60)
            XCTAssertEqual(ReminderSchedule.Origin.scheduled.invitationSeconds(for: kind), 12)
            XCTAssertNil(ReminderSchedule.Origin.preview.invitationSeconds(for: kind))
            due.resolve(.init(main: kind), as: .timedOut, now: 120, origin: .manual)
            XCTAssertEqual(due.due(now: 120)?.main, kind)
        }
    }

    func testReadingWithVerifiedTurnsStopsOnSignalLossAndKeepsRecentProgress() {
        var s = schedule([.water: 120, .look: 20])
        advance(&s, 0)
        for tick in 1...3_660 {
            let time = Double(tick)
            let lastTurn = Double(tick / 90 * 90)
            s.advance(to: time, idle: time, excluded: false, resting: false,
                      verifiedMovementAt: lastTurn > 0 ? lastTurn : nil)
        }
        XCTAssertFalse(s.isIdle)
        XCTAssertEqual(s.timeLeft(for: .water, now: 3_660), 3_540)
        s.advance(to: 3_661, idle: 3_661, excluded: false, resting: false)
        XCTAssertTrue(s.isIdle)
        XCTAssertNil(s.due(now: 3_661))
        XCTAssertEqual(s.timeLeft(for: .water, now: 3_661), 3_540)
        s.advance(to: 4_199, idle: 4_199, excluded: false, resting: false)
        XCTAssertEqual(s.timeLeft(for: .look, now: 4_199), 0)
        s.advance(to: 4_200, idle: 4_200, excluded: false, resting: false)
        XCTAssertEqual(s.timeLeft(for: .look, now: 4_200), 0)
        s.advance(to: 7_200, idle: 7_200, excluded: false, resting: false)
        XCTAssertEqual(s.timeLeft(for: .water, now: 7_200), 3_540)
    }

    func testShortLockAfterReadingDoesNotCountEarlierKeyboardIdleAsAbsence() throws {
        let morning = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 2, day: 3, hour: 8)))
        var s = schedule([.shoulders: 150])
        advance(&s, 0, date: morning)
        s.advance(to: 3_660, idle: 3_660, excluded: false, resting: false,
                  date: morning.addingTimeInterval(3_660), verifiedMovementAt: 3_630)
        s.suspend(at: morning.addingTimeInterval(3_660))
        s.advance(to: 3_720, idle: 3_720, excluded: false, resting: false, date: morning.addingTimeInterval(3_720))
        XCTAssertTrue(s.isIdle)
        XCTAssertEqual(s.timeLeft(for: .shoulders, now: 3_720), 5_340)
        advance(&s, 3_721, date: morning.addingTimeInterval(3_721))
        XCTAssertFalse(s.isIdle)
        XCTAssertEqual(s.timeLeft(for: .shoulders, now: 3_721), 5_340)
    }

    func testStationaryStreamExpiresForWorkAndReadingRespectsQuietWindows() {
        var s = schedule([.look: 5])
        advance(&s, 0)
        s.advance(to: 290, idle: 290, excluded: false, resting: false, verifiedMovementAt: 171)
        XCTAssertFalse(s.isIdle)
        XCTAssertNil(s.nextPresentation(now: 290, idle: 290, allowsHeadphoneCue: true, headphoneCueIsDue: true))
        s.advance(to: 291, idle: 291, excluded: false, resting: false, verifiedMovementAt: 171)
        XCTAssertTrue(s.isIdle)
        XCTAssertEqual(s.nextPresentation(now: 291, idle: 291, allowsHeadphoneCue: true,
                                          headphoneCueIsDue: true), .headphoneMovement)
        s.setPause(until: 1_000)
        s.advance(to: 310, idle: 310, excluded: false, resting: false, verifiedMovementAt: 310)
        XCTAssertNil(s.nextPresentation(now: 310, idle: 310, allowsHeadphoneCue: true, headphoneCueIsDue: true))
        s.setPause(until: nil)
        s.advance(to: 320, idle: 320, excluded: true, resting: false, verifiedMovementAt: 320)
        XCTAssertNil(s.nextPresentation(now: 320, idle: 320, allowsHeadphoneCue: true, headphoneCueIsDue: true))
        XCTAssertEqual(s.timeLeft(for: .look, now: 320), 10)
    }

    func testRepeatedCollisionsCarryBlinkOnTheSecondCardWithoutAnotherPopup() throws {
        var s = schedule([.look: 10, .blink: 10])
        advance(&s, 0)
        for cycle in 1...4 {
            let time = Double(cycle * 600)
            advance(&s, time)
            let batch = try XCTUnwrap(s.due(now: time))
            XCTAssertEqual(batch.main, .look)
            s.notePresentation(batch.main, now: time)
            XCTAssertEqual(s.takeBlinkCue(for: batch.main), cycle.isMultiple(of: 2))
            XCTAssertFalse(s.takeBlinkCue(for: batch.main))
            s.resolve(batch, as: .timedOut, now: time)
            XCTAssertNil(s.due(now: time))
        }
    }

    func testStandaloneBlinkOrDisablingBlinkClearsSkippedHistory() {
        for disable in [true, false] {
            var s = schedule([.look: 10, .blink: 10])
            advance(&s, 0)
            advance(&s, 600)
            s.notePresentation(.look, now: 600)
            if disable {
                s.update(.init(enabled: false, minutes: 10), for: .blink)
                s.update(.init(minutes: 10), for: .blink)
            } else {
                s.finish(.init(main: .blink))
            }
            advance(&s, 1_200)
            s.notePresentation(.look, now: 1_200)
            XCTAssertFalse(s.takeBlinkCue(for: .look))
        }
    }

    func testWithoutScreenBreaksRepeatedWaterConflictsStillAllowABlink() {
        var s = schedule([.water: 10, .blink: 10])
        advance(&s, 0)
        for time in [600.0, 1_200] {
            advance(&s, time)
            XCTAssertEqual(s.due(now: time)?.main, .water)
            s.notePresentation(.water, now: time)
            s.resolve(.init(main: .water), as: .timedOut, now: time)
        }
        advance(&s, 1_206)
        XCTAssertEqual(s.due(now: 1_206)?.main, .blink)
    }

    func testNestedShortLocksKeepLongProgressWithoutChargingSuspendedTime() throws {
        let morning = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 2, day: 3, hour: 8)))
        var s = schedule([.look: 20, .water: 40, .shoulders: 150, .pelvicFloor: 120])
        advance(&s, 0, date: morning)
        advance(&s, 3_600, date: morning.addingTimeInterval(3_600))
        s.suspend(at: morning.addingTimeInterval(3_600))
        s.suspend(at: morning.addingTimeInterval(3_640))
        XCTAssertNil(s.due(now: 3_650))
        advance(&s, 3_660, date: morning.addingTimeInterval(3_660))
        XCTAssertEqual(s.timeLeft(for: .look, now: 3_660), 1_200)
        XCTAssertEqual(s.timeLeft(for: .pelvicFloor, now: 3_660), 3_600)
        XCTAssertEqual(s.timeLeft(for: .shoulders, now: 3_660), 5_400)
        XCTAssertNil(s.due(now: 3_689))
        XCTAssertEqual(s.due(now: 3_690)?.main, .water)
        XCTAssertNil(s.nextPresentation(now: 3_661, idle: 0, allowsHeadphoneCue: true, headphoneCueIsDue: true))
    }

    func testHourOfSleepUsesWallTimeAndStartsAtFirstBlock() throws {
        let morning = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 2, day: 3, hour: 8)))
        var s = schedule([.water: 40, .shoulders: 150])
        advance(&s, 0, date: morning)
        advance(&s, 1_200, date: morning.addingTimeInterval(1_200))
        s.suspend(at: morning.addingTimeInterval(1_200))
        s.suspend(at: morning.addingTimeInterval(1_300))
        for seconds in [3_599.0, 3_600] {
            var resumed = s
            advance(&resumed, 1_201, date: morning.addingTimeInterval(1_200 + seconds))
            XCTAssertEqual(resumed.timeLeft(for: .water, now: 1_201), seconds < 3_600 ? 1_200 : 2_400)
            XCTAssertEqual(resumed.timeLeft(for: .shoulders, now: 1_201), seconds < 3_600 ? 7_800 : 9_000)
        }
    }

    func testReadingTimeBeforeLockDoesNotExtendTheLock() throws {
        let morning = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 2, day: 3, hour: 8)))
        var s = schedule([.water: 40, .look: 20])
        advance(&s, 0, date: morning)
        advance(&s, 900, date: morning.addingTimeInterval(900))
        s.advance(to: 4_450, idle: 3_550, excluded: false, resting: false, date: morning.addingTimeInterval(4_450))
        s.suspend(at: morning.addingTimeInterval(4_450))
        advance(&s, 4_510, date: morning.addingTimeInterval(4_510))
        XCTAssertEqual(s.timeLeft(for: .water, now: 4_510), 1_500)
        XCTAssertEqual(s.timeLeft(for: .look, now: 4_510), 1_200)
    }

    func testTwoHourMovieCountsSilentlyThenPresentsOneBreakAndSpacesOtherReminders() throws {
        var s = schedule([.look: 20, .stand: 30, .blink: 10, .water: 40, .shoulders: 120])
        advance(&s, 0)
        advance(&s, 900)
        for time in [900.0, 1_020, 1_500, 4_500, 8_100] {
            s.advance(to: time, idle: time - 900, excluded: false, resting: false,
                      fullScreen: true, displayAwake: true)
            XCTAssertTrue(s.isCountingInFullScreen)
            XCTAssertNil(s.nextPresentation(now: time, idle: time - 900,
                                            allowsHeadphoneCue: true, headphoneCueIsDue: true))
        }
        advance(&s, 8_100)
        XCTAssertEqual(s.presentationDelay(for: 0, now: 8_100), 30)
        advance(&s, 8_129)
        XCTAssertNil(s.due(now: 8_129))
        advance(&s, 8_130)
        let batch = try XCTUnwrap(s.due(now: 8_130))
        XCTAssertEqual(batch.included, [.stand, .look])
        s.notePresentation(batch.main, now: 8_130)
        s.resolve(batch, as: .timedOut, now: 8_140)
        advance(&s, 8_146)
        XCTAssertNil(s.due(now: 8_146))
        XCTAssertEqual(s.next(now: 8_146)?.1, 44)
        advance(&s, 8_190)
        XCTAssertEqual(s.due(now: 8_190)?.main, .shoulders)
        s.notePresentation(.shoulders, now: 8_190)
        advance(&s, 8_202)
        s.resolve(.init(main: .shoulders), as: .timedOut, now: 8_202)
        s.advance(to: 8_202, idle: 0, excluded: false, resting: true)
        advance(&s, 8_302)
        XCTAssertNil(s.due(now: 8_302))
        XCTAssertEqual(s.next(now: 8_302)?.1, 48)
        advance(&s, 8_350)
        XCTAssertEqual(s.due(now: 8_350)?.main, .water)
        s.resolve(.init(main: .water), as: .timedOut, now: 8_362)
        advance(&s, 8_368)
        XCTAssertNil(s.due(now: 8_368))
    }

    func testWindowedViewingContinuesThroughIdleAndFreezesOnSignalLoss() {
        var s = schedule([.stand: 30, .look: 20])
        advance(&s, 0)
        s.advance(to: 1_200, idle: 1_200, excluded: false, resting: false, displayAwake: true)
        XCTAssertEqual(s.due(now: 1_200)?.main, .look)
        XCTAssertFalse(s.isIdle)
        s.advance(to: 1_201, idle: 1_201, excluded: false, resting: false)
        XCTAssertTrue(s.isIdle)
        XCTAssertNil(s.due(now: 1_201))
        s.advance(to: 8_400, idle: 8_400, excluded: false, resting: false)
        XCTAssertEqual(s.timeLeft(for: .stand, now: 8_400), 600)
        XCTAssertEqual(s.timeLeft(for: .look, now: 8_400), 0)
        advance(&s, 8_401)
        XCTAssertNil(s.due(now: 8_401))
        advance(&s, 8_431)
        XCTAssertEqual(s.due(now: 8_431)?.main, .look)
    }

    func testLongFullScreenBacklogSpacesEachPendingInvitationByWorkingTime() throws {
        var s = schedule([.stand: 30, .look: 20, .shoulders: 150, .water: 40, .pelvicFloor: 120, .blink: 10])
        for time in [0.0, 9_000] {
            s.advance(to: time, idle: time, excluded: false, resting: false, fullScreen: true, displayAwake: true)
        }
        advance(&s, 9_000)
        for (time, expected) in [(9_030.0, Reminder.stand), (9_090, .shoulders),
                                 (9_150, .water), (9_210, .pelvicFloor)] {
            advance(&s, time - 1)
            XCTAssertNil(s.due(now: time - 1))
            advance(&s, time)
            let batch = try XCTUnwrap(s.due(now: time))
            XCTAssertEqual(batch.main, expected)
            s.notePresentation(expected, now: time)
            advance(&s, time + 12)
            s.resolve(batch, as: .timedOut, now: time + 12)
        }
        XCTAssertNil(s.due(now: 9_222))
    }

    func testHeadphoneCueYieldsToImminentShouldersWithoutLosingTheGuide() {
        var s = schedule([.shoulders: 150])
        advance(&s, 0)
        advance(&s, 8_939)
        XCTAssertEqual(s.nextPresentation(now: 8_939, idle: 0, allowsHeadphoneCue: true,
                                          headphoneCueIsDue: true), .headphoneMovement)
        advance(&s, 8_986)
        XCTAssertNil(s.nextPresentation(now: 8_986, idle: 0, allowsHeadphoneCue: true, headphoneCueIsDue: true))
        XCTAssertEqual(s.nextPresentation(now: 8_986, idle: 0, allowsHeadphoneCue: true,
                                          testingHeadphoneCue: true, headphoneCueIsDue: true), .headphoneMovement)
        var idle = s
        idle.advance(to: 8_987, idle: 120, excluded: false, resting: false)
        XCTAssertEqual(idle.nextPresentation(now: 8_987, idle: 120, allowsHeadphoneCue: true,
                                              headphoneCueIsDue: true), .headphoneMovement)
        advance(&s, 9_000)
        XCTAssertEqual(s.due(now: 9_000)?.main, .shoulders)
        s.notePresentation(.shoulders, now: 9_000)
        s.resolve(.init(main: .shoulders), as: .skipped, now: 9_001)
        advance(&s, 9_008)
        XCTAssertNil(s.nextPresentation(now: 9_008, idle: 0, allowsHeadphoneCue: true, headphoneCueIsDue: true))
    }

    func testScreenBreakDoesNotHideAnImminentShoulderInvitationFromHeadphones() throws {
        for edge in [Reminder.look, .stand] {
            var s = schedule([edge: 150, .shoulders: 150])
            advance(&s, 0)
            advance(&s, 8_939)
            XCTAssertEqual(s.nextPresentation(now: 8_939, idle: 0, allowsHeadphoneCue: true,
                                              headphoneCueIsDue: true), .headphoneMovement)
            for t in [8_940.0, 8_980] {
                advance(&s, t)
                XCTAssertNil(s.nextPresentation(now: t, idle: 0, allowsHeadphoneCue: true, headphoneCueIsDue: true))
                XCTAssertEqual(s.nextPresentation(now: t, idle: 0, allowsHeadphoneCue: true,
                                                  testingHeadphoneCue: true, headphoneCueIsDue: true), .headphoneMovement)
            }
            advance(&s, 9_000)
            let batch = try XCTUnwrap(s.due(now: 9_000))
            XCTAssertEqual(batch.main, edge)
            s.notePresentation(edge, now: 9_000)
            advance(&s, 9_010)
            s.resolve(batch, as: .timedOut, now: 9_010)
            advance(&s, 9_016)
            XCTAssertEqual(s.due(now: 9_016)?.main, .shoulders)
        }
    }

    func testPostponedShouldersDoNotReserveAnEarlyHeadphoneWindow() {
        var s = schedule([.shoulders: 1])
        advance(&s, 0)
        advance(&s, 60)
        s.snooze(.init(main: .shoulders), now: 60)
        advance(&s, 299)
        XCTAssertEqual(s.nextPresentation(now: 299, idle: 0, allowsHeadphoneCue: true,
                                          headphoneCueIsDue: true), .headphoneMovement)
        advance(&s, 300)
        XCTAssertNil(s.nextPresentation(now: 300, idle: 0, allowsHeadphoneCue: true, headphoneCueIsDue: true))
    }

    func testSnapshotReflectsEachMutationEvenAtTheSameInstant() {
        var s = schedule([.look: 5, .stand: 5, .water: 6])
        advance(&s, 0)
        advance(&s, 300)
        let before = s.snapshot(now: 300)
        XCTAssertEqual(before.due?.included, [.stand, .look])
        XCTAssertEqual(before.standingRemaining, 0)
        XCTAssertEqual(before.screenProgress(), 1)

        s.resetStandingAfterWalking()
        let walked = s.snapshot(now: 300)
        XCTAssertEqual(walked.due?.main, .look)
        XCTAssertEqual(walked.standingRemaining, 300)
        XCTAssertEqual(walked.screenBreak?.0, .look)
        s.snooze(.init(main: .look), now: 300)
        let snoozed = s.snapshot(now: 300)
        XCTAssertNil(snoozed.due)
        XCTAssertEqual(snoozed.next?.0, .water)
        XCTAssertEqual(snoozed.screenBreak?.1, 300)
        XCTAssertEqual(snoozed.screenProgress(), 0)
        XCTAssertEqual(before.due?.main, .stand)
    }

    func testShoulderWindowRespectsWorkingTimeDeferralAfterRest() throws {
        var s = schedule([.look: 20, .shoulders: 150])
        advance(&s, 0)
        advance(&s, 9_000)
        let batch = try XCTUnwrap(s.due(now: 9_000))
        s.completeScreenBreak(batch, elapsed: 20, eyeBreakDuration: 20, now: 9_000)
        XCTAssertEqual(s.timeLeft(for: .shoulders, now: 9_000), 120)
        advance(&s, 9_059)
        XCTAssertEqual(s.nextPresentation(now: 9_059, idle: 0, allowsHeadphoneCue: true,
                                          headphoneCueIsDue: true), .headphoneMovement)
        advance(&s, 9_060)
        XCTAssertNil(s.nextPresentation(now: 9_060, idle: 0, allowsHeadphoneCue: true, headphoneCueIsDue: true))
    }

    func testFreshInvitationCannotDoubleUpInFirstMinuteBackFromMovie() throws {
        var s = schedule([.look: 20, .pelvicFloor: 120])
        for time in [0.0, 7_150] {
            s.advance(to: time, idle: time, excluded: false, resting: false, fullScreen: true, displayAwake: true)
        }
        advance(&s, 7_150)
        advance(&s, 7_180)
        let first = try XCTUnwrap(s.due(now: 7_180))
        XCTAssertEqual(first.main, .look)
        s.notePresentation(first.main, now: 7_180)
        advance(&s, 7_190)
        s.resolve(first, as: .timedOut, now: 7_190)
        advance(&s, 7_200)
        XCTAssertNil(s.due(now: 7_200))
        advance(&s, 7_210)
        XCTAssertEqual(s.due(now: 7_210)?.main, .pelvicFloor)
    }

    func testShortFullScreenDoesNotExtendOrdinaryWaterDelay() throws {
        var s = schedule([.look: 1, .water: 1])
        for time in [0.0, 60] {
            s.advance(to: time, idle: 0, excluded: false, resting: false, fullScreen: true, displayAwake: true)
        }
        advance(&s, 60)
        advance(&s, 90)
        let first = try XCTUnwrap(s.due(now: 90))
        advance(&s, 92)
        s.notePresentation(first.main, now: 92, entranceAt: 90)
        advance(&s, 102)
        s.resolve(first, as: .timedOut, now: 102)
        advance(&s, 129)
        XCTAssertNil(s.due(now: 129))
        advance(&s, 130)
        XCTAssertEqual(s.due(now: 130)?.main, .water)
    }

    func testUnconfirmedViewingPreservesProgressAndExplicitPausesOverrideDisplayActivity() {
        var s = schedule([.stand: 30, .look: 20, .water: 40])
        advance(&s, 0)
        advance(&s, 900)
        s.advance(to: 900, idle: 0, excluded: false, resting: false, fullScreen: true)
        s.advance(to: 8_100, idle: 7_200, excluded: false, resting: false, fullScreen: true)
        XCTAssertFalse(s.isCountingInFullScreen)
        s.advance(to: 8_200, idle: 0, excluded: true, resting: false, fullScreen: true, displayAwake: true)
        s.advance(to: 8_500, idle: 0, excluded: true, resting: false, displayAwake: true)
        s.setPause(until: 9_000)
        s.advance(to: 8_900, idle: 400, excluded: false, resting: false, displayAwake: true)
        s.advance(to: 9_000, idle: 0, excluded: false, resting: true, displayAwake: true)
        s.advance(to: 9_600, idle: 600, excluded: false, resting: true, displayAwake: true)
        advance(&s, 9_601)
        XCTAssertEqual(s.timeLeft(for: .look, now: 9_601), 300)
        XCTAssertEqual(s.timeLeft(for: .stand, now: 9_601), 900)
        XCTAssertEqual(s.timeLeft(for: .water, now: 9_601), 1_500)
        XCTAssertEqual(s.presentationDelay(for: 0, now: 9_601), 30)
    }

    func testMidnightClearsOldProgressAndSnoozesEvenAfterABriefLock() throws {
        let midnight = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 2, day: 4)))
        for lock in [true, false] {
            var s = schedule([.water: 40, .shoulders: 150])
            advance(&s, 0, date: midnight.addingTimeInterval(-9_060))
            advance(&s, 9_000, date: midnight.addingTimeInterval(-60))
            s.snooze(.init(main: .shoulders), now: 9_000)
            if lock { s.suspend(at: midnight.addingTimeInterval(-60)) }
            advance(&s, 9_060, date: midnight)
            XCTAssertEqual(s.timeLeft(for: .water, now: 9_060), 2_400)
            XCTAssertEqual(s.timeLeft(for: .shoulders, now: 9_060), 9_000)
        }
    }
}
