import AppKit
import OSLog
import RestABitCore

@MainActor
extension AppDelegate {
    @discardableResult
    func show(batch: ReminderBatch, origin: ReminderSchedule.Origin = .scheduled, forcedEdge: EntranceOrigin? = nil,
              mode: NudgePolicy.Mode = .scheduled, preferredScreen: NSScreen? = nil, samplePointer: CGPoint? = nil) -> Bool {
        let policy = NudgePolicy(batch.main, mode: origin == .scheduled ? mode : .preview)
        guard presentationAvailable, !policy.recordsReminder || pauseReason(refresh: true) == nil else { return false }
        let pointer = samplePointer ?? NSEvent.mouseLocation
        guard let screen = preferredScreen ?? screenAtPointer(pointer) else { return false }
        dismissHeadphoneNudge()
        if batch.main == .pelvicFloor || batch.main == .shoulders {
            return showPractice(batch.main, on: screen, origin: origin)
        }
        if batch.main == .blink {
            let style = nextVariant(preference: preferences.blinkMotion, rotating: .rotate,
                                    choices: BlinkMotion.variants, previous: previousBlinkMotion)
            previousBlinkMotion = style
            let presentation = BlinkPresentation(screen: screen, art: art, motion: !reducedMotion,
                                                 cue: .blink(style), preview: !policy.recordsReminder)
            blink = presentation
            presentation.show()
            if policy.recordsReminder {
                schedule.notePresentation(.blink, now: now)
                schedule.finish(batch)
            }
            deadline.schedule(.blink, after: Reminder.blink.presentationSeconds) { [weak self] in self?.dismissBlink() }
            return true
        }

        let safe = screen.visibleFrame
        let motion = !reducedMotion && policy.usesEdgeEntrance && art != nil
        let landing = motion ? Landing.choose(in: safe, pointer: pointer, previous: previousEdge,
                                              force: forcedEdge, using: &random) : nil
        let isWater = batch.main == .water
        let water = isWater && art != nil
            ? WaterScene(in: safe, pointer: pointer, backingScale: screen.backingScaleFactor) : nil
        let center = CGPoint(x: safe.midX, y: safe.midY)
        guard let frame = landing?.card ?? water?.callout.frame
            ?? Landing.callout(near: center, in: safe, pointer: pointer, preferred: .left, compact: isWater)?.frame
            ?? Landing.fallback(in: safe, pointer: pointer, compact: isWater) else {
            nextPresentation = now + 30
            return false
        }
        let style = nextVariant(preference: preferences.edgeMotion, rotating: .rotate,
                                choices: EdgeMotion.variants, previous: previousEdgeMotion)
        if let landing {
            previousEdge = landing.origin
            previousEdgeMotion = style
        }
        let presentation = NudgePresentation(batch: batch, screen: screen, cardFrame: frame, landing: landing, water: water,
                                             art: art, policy: policy, style: style,
                                             motion: !reducedMotion,
                                             confirm: { [weak self] in self?.confirmNudge() },
                                             postpone: { [weak self] in self?.snoozeNudge() })
        nudge = presentation
        presentation.showEntrance()
        log.info("Heads-up shown, edge: \(landing?.origin.rawValue ?? "card", privacy: .public)")
        if presentation.entranceDuration > 0 {
            deadline.schedule(.nudge, after: presentation.entranceDuration) { [weak self, weak presentation] in
                guard let self, let presentation, nudge === presentation else { return }
                reveal(presentation)
            }
        } else {
            reveal(presentation)
        }
        return true
    }

    private func nextVariant<T: Equatable>(preference: T, rotating: T, choices: [T], previous: T?) -> T {
        guard preference == rotating else { return preference }
        if let previous, let index = choices.firstIndex(of: previous) {
            return choices[(index + 1) % choices.count]
        }
        return choices.randomElement(using: &random) ?? preference
    }

    func reveal(_ presentation: NudgePresentation) {
        if presentation.policy.recordsReminder, automaticInvitationInterrupted {
            cancelPresentation(cooldown: 0)
            return
        }
        if presentation.policy.mode == .scheduled {
            // An interrupted entrance never reached the card that carries the blink.
            schedule.notePresentation(presentation.batch.main, now: now, entranceAt: presentation.entranceAt)
        }
        let showsBlink = presentation.policy.showsBlinkCue && schedule.takeBlinkCue(for: presentation.batch.main)
        presentation.showCard(animated: !reducedMotion && presentation.entranceDuration > 0, showsBlink: showsBlink)
        deadline.schedule(.nudge, after: presentation.policy.duration) { [weak self, weak presentation] in
            guard let self, let presentation, nudge === presentation else { return }
            if presentation.policy.recordsReminder, automaticInvitationInterrupted {
                cancelPresentation(cooldown: 0)
                return
            }
            if presentation.policy.recordsReminder, presentation.batch.main == .stand,
               headphoneMonitor.takeConfirmedWalk(at: now) {
                applyConfirmedWalk(at: now)
                return
            }
            if presentation.policy.autoStarts(enabled: preferences.autoStart),
               !isExcluded, presentation.frontmostPID == workspace.frontmostApplication?.processIdentifier {
                confirmNudge()
            } else {
                if presentation.policy.recordsReminder {
                    schedule.resolve(presentation.batch, as: .timedOut, now: now)
                }
                dismissNudge(animated: true)
            }
        }
    }

    @objc private func confirmNudge() {
        guard let nudge else { return }
        if nudge.policy.recordsReminder, pauseReason(refresh: true) != nil {
            cancelPresentation(cooldown: 0)
            return
        }
        let batch = nudge.batch
        if !nudge.policy.offersBreak {
            if nudge.policy.recordsReminder { schedule.resolve(batch, as: .skipped, now: now) }
            dismissNudge(animated: true)
        } else {
            let screen = nudge.screen
            dismissNudge(animated: false)
            beginRest(batch: batch, screen: screen, recordReminder: nudge.policy.recordsReminder)
        }
    }

    @objc func snoozeNudge() {
        guard let nudge, nudge.policy.offersBreak else { return }
        if nudge.policy.recordsReminder { schedule.resolve(nudge.batch, as: .snoozed, now: now) }
        dismissNudge(animated: true)
        updateStatusIcon(schedule.snapshot(now: now), suspended: false)
    }

    func dismissNudge(animated: Bool) {
        guard let presented = nudge else { return }
        deadline.cancel(.nudge)
        nudge = nil
        if presented.policy.recordsReminder { leaveReminderGap(after: now) }
        if animated && !reducedMotion {
            retreat = presented
            presented.retreat { [weak self, weak presented] in
                guard let self, retreat === presented else { return }
                retreat = nil
            }
        } else {
            presented.close()
        }
    }

    func dismissBlink() {
        guard let blink else { return }
        self.blink = nil
        deadline.cancel(.blink)
        blink.close()
        if !blink.preview { leaveReminderGap(after: now) }
    }

    @discardableResult
    func showHeadphoneNudge() -> Bool {
        guard let screen = screenAtPointer() else { return false }
        let presentation = BlinkPresentation(screen: screen, art: art, motion: !reducedMotion,
                                             cue: .movement, preview: false)
        headphoneNudge = presentation
        presentation.show()
        headphoneDeadline.schedule(.blink, after: HeadphoneMovementReminder.presentationSeconds) { [weak self] in
            guard let self else { return }
            dismissHeadphoneNudge()
            leaveReminderGap(after: now)
        }
        return true
    }

    func dismissHeadphoneNudge() {
        guard let headphoneNudge else { return }
        self.headphoneNudge = nil
        headphoneDeadline.cancel(.blink)
        headphoneNudge.close()
    }

    private var automaticInvitationInterrupted: Bool {
        let time = now
        let foreground = workspace.frontmostApplication
        guard blocks.isEmpty, pauseReason(for: foreground, refresh: true) == nil else { return true }
        let idle = inputIdleTime
        return ReminderSchedule.isIdle(at: time, inputIdle: idle,
                                       verifiedMovementAt: headphoneMonitor.confirmedMovement(at: time),
                                       displayAwake: displayAwake(for: foreground, idle: idle, fullScreen: false, at: time))
    }

    private func showPractice(_ reminder: Reminder, on screen: NSScreen, origin: ReminderSchedule.Origin) -> Bool {
        guard let practice = PracticePresentation(
            reminder: reminder, screen: screen, motion: !reducedMotion, origin: origin,
            start: { [weak self] in self?.startPractice() },
            next: { [weak self] in self?.advancePractice() },
            snooze: { [weak self] in self?.dismissPractice(.snoozed) },
            dismiss: { [weak self] in self?.dismissPractice(.skipped) }
        ) else { return false }
        activePractice = practice
        practice.show()
        if origin == .scheduled {
            let time = now
            schedule.notePresentation(reminder, now: time)
            if reminder == .shoulders, preferences.headphoneMovementReminders, !testing,
               !headphoneMonitor.isTestingCue,
               headphoneMonitor.shouldRemind(at: time, minutes: preferences.headphoneMovementMinutes) {
                headphoneMonitor.markReminded(at: time)
            }
        }
        if let seconds = origin.invitationSeconds(for: reminder) {
            deadline.schedule(.practice, after: seconds) { [weak self, weak practice] in
                guard let self, let practice, activePractice === practice, !practice.isRunning else { return }
                dismissPractice(automaticInvitationInterrupted ? .interrupted : .timedOut)
            }
        }
        return true
    }

    func startPractice() {
        guard let practice = activePractice, !practice.isRunning else { return }
        guard practice.origin != .scheduled || pauseReason(refresh: true) == nil else {
            dismissPractice()
            return
        }
        let time = now
        schedule.advance(to: time, idle: inputIdleTime, excluded: false, resting: true)
        practice.start(at: time)
        schedulePracticeEnd(practice)
    }

    func advancePractice() {
        guard let practice = activePractice, practice.isRunning else { return }
        practice.advanceStep(at: now)
        schedulePracticeEnd(practice)
    }

    private func schedulePracticeEnd(_ practice: PracticePresentation) {
        guard let delay = practice.closeDelay(at: now) else { return }
        deadline.schedule(.practice, after: delay) { [weak self] in self?.dismissPractice(.completed) }
    }

    func dismissPractice(_ outcome: ReminderSchedule.Outcome = .interrupted) {
        guard let practice = activePractice else { return }
        activePractice = nil
        deadline.cancel(.practice)
        let time = now
        if practice.isRunning {
            schedule.advance(to: time, idle: inputIdleTime, excluded: pauseReason() != nil, resting: false)
        }
        schedule.resolve(.init(main: practice.reminder), as: practice.outcome(outcome, at: time),
                         now: time, origin: practice.origin)
        if practice.origin == .scheduled || practice.isRunning { leaveReminderGap(after: time) }
        practice.close()
    }

    @objc func takeBreak() {
        if let nudge, nudge.policy.offersBreak {
            confirmNudge()
            return
        }
        if let nudge, nudge.policy.mode == .fallback(recordReminder: true), nudge.batch.main.usesEdgeEntrance {
            schedule.resolve(nudge.batch, as: .skipped, now: now)
        }
        dismissPractice()
        dismissBlink()
        dismissNudge(animated: false)
        retreat?.close()
        retreat = nil
        guard let screen = screenAtPointer() else { return }
        beginRest(batch: ReminderBatch(main: .look), screen: screen)
    }

    func beginRest(batch: ReminderBatch, screen: NSScreen, duration override: Double? = nil,
                   recordReminder: Bool = true) {
        guard rest == nil, fadingRest == nil, blocks.isEmpty, !isExcluded else { return }
        dismissHeadphoneNudge()
        let duration = override ?? Double(preferences.breakSeconds(for: batch.main))
        let restBatch = schedule.screenBreak(starting: batch.main)
        let scene = nextVariant(preference: preferences.restScene, rotating: .rotate,
                                choices: RestScene.variants, previous: previousRestScene)
        previousRestScene = scene
        let presentation = RestPresentation(batch: restBatch, screen: screen, art: art, duration: duration,
                                            scene: scene, motion: !reducedMotion) { [weak self] dismissal in
            guard let self, let rest else { return }
            switch dismissal {
            case .requested:
                endRest(animated: false)
            case .focusLost:
                if rest.timing.remaining(at: now) == 0 {
                    endRest(animated: false)
                } else {
                    cancelPresentation()
                }
            }
        }
        rest = presentation
        pendingCommit = recordReminder ? (restBatch, Double(preferences.breakSeconds(for: .look))) : nil
        let time = now
        schedule.advance(to: time, idle: inputIdleTime, excluded: false, resting: true)
        updateStatusIcon(schedule.snapshot(now: time), suspended: !recordReminder)
        presentation.show()
        let endsAt = presentation.timing.endsAt
        deadline.schedule(.rest, after: 0.10) { [weak self, weak presentation] in
            guard let self, let presentation, rest === presentation else { return }
            guard presentation.hasKeyboard else {
                log.error("Break window did not receive keyboard focus")
                endRest(animated: false, countBreak: false)
                nextPresentation = now + 30
                show(batch: batch, mode: .fallback(recordReminder: recordReminder), preferredScreen: screen)
                return
            }
            log.info("Break window became key")
            deadline.schedule(.rest, after: max(0, endsAt - now)) { [weak self] in
                self?.endRest(animated: true)
            }
        }
    }

    @objc func closeRest() { endRest(animated: false) }

    func endRest(animated: Bool, countBreak: Bool = true) {
        guard let presented = rest else { return }
        let time = now
        rest = nil
        deadline.cancel(.rest)
        schedule.advance(to: time, idle: inputIdleTime, excluded: pauseReason() != nil, resting: false)
        if countBreak, let pendingCommit {
            let elapsed = presented.timing.duration - presented.timing.remaining(at: time)
            schedule.completeScreenBreak(pendingCommit.batch, elapsed: elapsed,
                                         eyeBreakDuration: pendingCommit.eyeBreakDuration, now: time)
            leaveReminderGap(after: time)
        }
        pendingCommit = nil
        updateStatusIcon(schedule.snapshot(now: time), suspended: !countBreak || schedule.pausedUntil != nil)
        if animated {
            fadingRest = presented
            presented.close(animated: true) { [weak self, weak presented] in
                guard let self, fadingRest === presented else { return }
                fadingRest = nil
            }
        } else {
            presented.close(animated: false)
        }
        log.info("Break window dismissed")
    }

    func leaveReminderGap(after time: TimeInterval) {
        nextPresentation = max(nextPresentation, time + ReminderSchedule.presentationGap)
    }

    func cancelPresentation(cooldown: Double = 30) {
        if nudge != nil { dismissNudge(animated: false) }
        dismissHeadphoneNudge()
        dismissBlink()
        dismissPractice()
        retreat?.close()
        retreat = nil
        endRest(animated: false, countBreak: false)
        fadingRest?.close(animated: false)
        fadingRest = nil
        nextPresentation = now + cooldown
    }
}
