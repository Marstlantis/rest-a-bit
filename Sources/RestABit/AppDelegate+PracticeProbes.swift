#if DEBUG
import AppKit
import OSLog
import SwiftUI
import RestABitCore

@MainActor
extension AppDelegate {
    func verifyPelvicPractice(on screen: NSScreen, output: URL) async -> Bool {
        let originalLanguage = Copy.language
        let originalAppearance = NSApp.appearance
        let originalSchedule = schedule
        let originalNext = nextPresentation
        defer {
            dismissPractice()
            schedule = originalSchedule
            nextPresentation = originalNext
            NSApp.appearance = originalAppearance
            Copy.language = originalLanguage
            menuNeedsUpdate(menu)
        }
        Copy.language = .english
        menuNeedsUpdate(menu)
        let batch = ReminderBatch(main: .pelvicFloor)
        guard menu.items.contains(where: { $0.title == "Kegel Exercises…" && $0.action == #selector(openPelvicPractice) }),
              show(batch: batch, origin: .manual, preferredScreen: screen),
              let practice = activePractice, practice.reminder == .pelvicFloor, practice.debugHasPoses else { return false }
        func capture(_ label: String, after ms: Int, announcement: String? = nil) async -> Bool {
            try? await Task.sleep(for: .milliseconds(ms))
            guard practice.capture(to: output.appendingPathComponent("practice-card-\(label).png")) else { return false }
            return announcement.map { practice.debugAnnouncement?.contains($0) == true } ?? true
        }
        guard await capture("ready-english", after: 300) else { return false }
        Copy.language = .chinese
        NSApp.appearance = NSAppearance(named: .aqua)
        practice.refreshCopy()
        menuNeedsUpdate(menu)
        guard Reminder.pelvicFloor.name == "提肛",
              menu.items.contains(where: { $0.title == "提肛练习…" && $0.action == #selector(openPelvicPractice) }),
              await capture("ready", after: 270), !practice.isRunning, practice.isCompactAndNonactivating else { return false }
        startPractice()
        guard practice.isRunning, await capture("prepare", after: 400, announcement: "准备"),
              await capture("squeeze", after: 3_650, announcement: "收缩") else { return false }
        Copy.language = .english
        NSApp.appearance = NSAppearance(named: .darkAqua)
        practice.refreshCopy()
        guard await capture("squeeze-english", after: 200),
              await capture("release-english", after: 3_020, announcement: "Relax fully") else { return false }
        NSApp.appearance = NSAppearance(named: .aqua)
        Copy.language = .chinese
        practice.refreshCopy()
        guard await capture("release", after: 220, announcement: "放松") else { return false }
        practice.start(at: now - PelvicPracticeTiming.duration)
        guard await capture("finished", after: 240, announcement: "练完") else { return false }
        dismissPractice()

        makeReminderDue(.pelvicFloor)
        guard practice.isClosed, show(batch: batch, preferredScreen: screen),
              let scheduled = activePractice else { return false }
        try? await Task.sleep(for: .milliseconds(200))
        guard scheduled.capture(to: output.appendingPathComponent("practice-card-scheduled.png")) else { return false }
        startPractice()
        scheduled.start(at: now - 4.2)
        try? await Task.sleep(for: .milliseconds(240))
        guard scheduled.capture(to: output.appendingPathComponent("practice-card-scheduled-squeeze.png")) else { return false }
        scheduled.debugSnooze()
        guard scheduled.isClosed, (299...300).contains(schedule.timeLeft(for: .pelvicFloor, now: now) ?? 0),
              let still = PracticePresentation(reminder: .pelvicFloor, screen: screen, motion: false, origin: .manual,
                                                      start: {}, next: {}, snooze: {}, dismiss: {}) else { return false }
        defer { still.close() }
        still.show()
        still.start(at: now - 6.2)
        try? await Task.sleep(for: .milliseconds(180))
        return still.debugAnnouncement?.contains("放松") == true &&
            still.capture(to: output.appendingPathComponent("practice-card-reduced.png"))
    }

    func verifyPracticeOutcomes(on screen: NSScreen) -> Bool {
        let original = schedule
        let originalNext = nextPresentation
        defer {
            cancelPresentation(cooldown: 0)
            schedule = original
            nextPresentation = originalNext
        }
        let time = makeReminderDue(.pelvicFloor)
        guard let batch = schedule.due(now: time), batch.main == .pelvicFloor,
              show(batch: batch, preferredScreen: screen) else { return false }
        cancelPresentation(cooldown: 0)
        guard schedule.due(now: now) == batch else { return false }
        openPelvicPractice()
        guard activePractice?.origin == .manual else { return false }
        dismissPractice(.skipped)
        guard schedule.due(now: now) == batch else { return false }
        openPelvicPractice()
        startPractice()
        guard let practice = activePractice, practice.isRunning else { return false }
        practice.start(at: now - PelvicPracticeTiming.duration - 0.1)
        dismissPractice(.skipped)
        guard schedule.timeLeft(for: .pelvicFloor, now: now) == 60, activePractice == nil else { return false }

        schedule = ReminderSchedule(rules: [.shoulders: .init(minutes: 1)])
        schedule.advance(to: time - 59, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time, idle: 0, excluded: false, resting: false)
        let shoulders = ReminderBatch(main: .shoulders)
        guard show(batch: shoulders, origin: .manual, preferredScreen: screen) else { return false }
        startPractice()
        for _ in 0..<9 { advancePractice() }
        guard activePractice?.debugStep(at: now) == .elbowOpenClose else { return false }
        dismissPractice(.completed)
        guard schedule.timeLeft(for: .shoulders, now: now) == 1,
              show(batch: shoulders, origin: .manual, preferredScreen: screen) else { return false }
        startPractice()
        activePractice?.start(at: now - ShoulderRelaxationTiming.duration - 0.1)
        dismissPractice(.completed)
        return schedule.timeLeft(for: .shoulders, now: now) == 60
    }

    func verifyShoulders(on screen: NSScreen, output: URL) async -> Bool {
        let originalLanguage = preferences.language
        let originalAppearance = NSApp.appearance
        let originalSchedule = schedule
        let originalNextPresentation = nextPresentation
        let foreground = workspace.frontmostApplication?.processIdentifier
        defer {
            dismissPractice()
            schedule = originalSchedule
            nextPresentation = originalNextPresentation
            preferences.language = originalLanguage
            NSApp.appearance = originalAppearance
        }
        preferences.language = .chinese
        NSApp.appearance = NSAppearance(named: .aqua)
        guard show(batch: ReminderBatch(main: .shoulders), origin: .preview, preferredScreen: screen),
              let practice = activePractice, practice.reminder == .shoulders else { return false }
        try? await Task.sleep(for: .milliseconds(330))
        let placement = practice.isCompactAndNonactivating
        let waited = !practice.isRunning && workspace.frontmostApplication?.processIdentifier == foreground
        let invitation = practice.capture(to: output.appendingPathComponent("shoulders-invitation.png"))
        startPractice()
        guard practice.isRunning, practice.debugStep(at: now) == .warmup else { return false }
        advancePractice()
        guard practice.debugStep(at: now) == .elbowCircles else { return false }
        var phases = true
        var stepStart: TimeInterval = 0
        for step in ShoulderRelaxationTiming.Step.allCases {
            practice.start(at: now - stepStart - 1)
            try? await Task.sleep(for: .milliseconds(290))
            let firstImage = output.appendingPathComponent("shoulders-\(step.rawValue).png")
            phases = practice.debugStep(at: now) == step
                && practice.debugHasDisplayedPose(step)
                && practice.capture(to: firstImage) && phases
            if step == .elbowOpenClose {
                practice.start(at: now - stepStart - 4)
                try? await Task.sleep(for: .milliseconds(260))
                phases = practice.capture(to: output.appendingPathComponent("shoulders-elbow-closed.png")) && phases
            }
            if step.alternatesSides {
                let first = step == .sideBend ? "向左侧弯" : "左臂在上"
                let second = step == .sideBend ? "向右侧弯" : "右臂在上"
                phases = practice.debugAnnouncement?.contains(first) == true && phases
                advancePractice()
                try? await Task.sleep(for: .milliseconds(290))
                let secondImage = output.appendingPathComponent("shoulders-\(step.rawValue)-second.png")
                phases = practice.debugStep(at: now) == step && practice.debugAnnouncement?.contains(second) == true
                    && practice.capture(to: secondImage)
                    && practice.verifiesMirror(first: firstImage, second: secondImage) && phases
            }
            stepStart += ShoulderRelaxationTiming.cue(at: stepStart).remaining
        }
        practice.start(at: now - 35.35)
        try? await Task.sleep(for: .milliseconds(1_080))
        let secondSide = practice.debugAnnouncement?.contains("向右侧弯") == true
            && practice.capture(to: output.appendingPathComponent("shoulders-switched-side.png"))
        practice.start(at: now - ShoulderRelaxationTiming.duration - 0.2)
        try? await Task.sleep(for: .milliseconds(180))
        let finished = practice.debugAnnouncement == "本轮结束" &&
            practice.outcome(.skipped, at: now) == .completed &&
            practice.capture(to: output.appendingPathComponent("shoulders-finished.png"))
        preferences.language = .english
        NSApp.appearance = NSAppearance(named: .darkAqua)
        practice.start(at: now - 86)
        try? await Task.sleep(for: .milliseconds(290))
        let dark = practice.debugAnnouncement?.contains("Right arm on top") == true
            && practice.capture(to: output.appendingPathComponent("shoulders-dark.png"))
        dismissPractice(.skipped)
        try? await Task.sleep(for: .milliseconds(300))
        guard placement && waited && invitation && phases && secondSide && finished && dark && practice.debugHasAllPoses
            && activePractice == nil else { return false }

        let time = makeReminderDue(.shoulders)
        nextPresentation = 0
        guard let batch = schedule.due(now: time), batch.main == .shoulders,
              show(batch: batch, preferredScreen: screen),
              let scheduled = activePractice, scheduled.origin == .scheduled, !scheduled.isRunning else { return false }
        try? await Task.sleep(for: .milliseconds(320))
        let scheduledCard = scheduled.capture(to: output.appendingPathComponent("shoulders-scheduled.png"))
        dismissPractice(.snoozed)
        try? await Task.sleep(for: .milliseconds(300))
        let snoozed = schedule.timeLeft(for: .shoulders, now: now)
        return scheduledCard && (299...300).contains(snoozed ?? 0) && activePractice == nil
    }
}
#endif
