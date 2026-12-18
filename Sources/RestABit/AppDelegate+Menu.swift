import AppKit
import RestABitCore

@MainActor
extension AppDelegate: NSMenuDelegate {
    func updateStatusLabel() {
        item?.button?.setAccessibilityLabel(Copy.name)
        updateStatusIcon(schedule.snapshot(now: now), suspended: true, force: true)
    }

    func updateStatusHover(_ snapshot: ReminderSchedule.Snapshot, suspended: Bool) {
        guard !statusMenuIsOpen, blocks.isEmpty, let button = item?.button else { return }
        var title = statusHoverTitle(snapshot, suspended: suspended)
        if preferences.headphoneMovementReminders { title += "\n" + headphoneMonitor.statusLine }
        // Keep AppKit's tooltip registration intact while the text is the same.
        if button.toolTip != title { button.toolTip = title }
    }

    private var fullScreenStatus: String {
        schedule.isCountingInFullScreen
            ? Copy.text("全屏中，继续计时，暂缓提醒", "Full screen · Timers running, alerts held")
            : Copy.text("全屏中，提醒已暂停", "Paused in full screen")
    }

    private func statusHoverTitle(_ snapshot: ReminderSchedule.Snapshot, suspended: Bool) -> String {
        if rest != nil || isPracticing {
            return Copy.text("休息中", "On a break")
        }
        if schedule.isCountingInFullScreen { return fullScreenStatus }
        if suspended {
            if schedule.isIdle && schedule.pausedUntil == nil {
                return Copy.text("空闲中，定时提醒已暂停", "Timed reminders paused while idle")
            }
            return Copy.text("提醒已暂停", "Reminders paused")
        }
        guard let (reminder, remaining) = snapshot.screenBreak else {
            return Copy.text("休息提醒已关闭", "Break reminders off")
        }
        let action = reminder == .stand ? "站起来" : "远眺"
        let actionEnglish = reminder == .stand ? "Stand up" : "Look away"
        let delay = snapshot.presentationDelay(for: remaining, notBefore: nextPresentation)
        if delay == 0 { return Copy.text("该\(action)啦", "\(actionEnglish) now") }
        let countdown = reminderCountdown(delay)
        return Copy.text("\(countdown)后\(action)", "\(actionEnglish) in \(countdown)")
    }

    private func reminderCountdown(_ delay: TimeInterval) -> String {
        if delay == 0 { return Copy.text("现在", "Now") }
        if delay < 60 {
            let seconds = Int(ceil(delay))
            return Copy.text("\(seconds) 秒", "\(seconds) sec")
        }
        let minutes = Int(ceil(delay / 60))
        return Copy.text("\(minutes) 分钟", "\(minutes) min")
    }

    func updateStatusIcon(_ snapshot: ReminderSchedule.Snapshot, suspended: Bool, force: Bool = false) {
        guard let button = item?.button else { return }
        let step: Int?
        if preferences.showMenuBarProgress, let progress = snapshot.screenProgress(notBefore: nextPresentation) {
            let showingNudge = nudge.map { $0.policy.recordsReminder && $0.batch.main.usesEdgeEntrance } ?? false
            let showingRest = rest != nil && pendingCommit != nil
            let fill = showingNudge || showingRest ? 1 : progress
            let current = Int((fill * Double(StatusIcon.fillSteps)).rounded(.down))
            step = suspended ? statusFillStep ?? current : current
        } else {
            step = nil
        }
        guard force || statusFillStep != step || button.image == nil else { return }
        statusFillStep = step
        let fill = step.map { CGFloat($0) / CGFloat(StatusIcon.fillSteps) }
        button.image = StatusIcon.image(accessibilityLabel: Copy.name, fill: fill)
    }

    @objc func pause() {
        schedule.setPause(until: now + 30 * 60)
        cancelPresentation(cooldown: 0)
        tick()
    }

    @objc private func resume() {
        schedule.setPause(until: nil)
        nextPresentation = now
        tick()
    }

    @objc private func preview() { show(batch: ReminderBatch(main: .look), origin: .preview) }

    @objc private func previewBlink() { show(batch: ReminderBatch(main: .blink), origin: .preview) }

    @objc private func previewWater() { show(batch: ReminderBatch(main: .water), origin: .preview) }

    @objc func openPelvicPractice() {
        show(batch: ReminderBatch(main: .pelvicFloor), origin: .manual)
    }

    @objc private func previewRest() {
        guard presentationAvailable, let screen = screenAtPointer() else { return }
        beginRest(batch: ReminderBatch(main: .look), screen: screen, recordReminder: false)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func refreshStandingCountdown(_ remaining: TimeInterval?) {
        guard standingCountdownItem.menu === menu, let remaining else { return }
        let seconds = Int(ceil(remaining))
        let countdown = String(format: "%d:%02d", seconds / 60, seconds % 60)
        let title = Copy.text("站立倒计时 · \(countdown)", "Stand up · \(countdown)")
        if standingCountdownItem.title != title { standingCountdownItem.title = title }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        menu.removeAllItems()
        let protection = pauseReason()
        let time = now
        let snapshot = schedule.snapshot(now: time)
        let status: String
        if let paused = schedule.pausedUntil {
            let minutes = max(1, Int(ceil((paused - time) / 60)))
            status = Copy.text("已暂停 · \(minutes) 分钟", "Paused · \(minutes) min")
        } else if protection == .excluded {
            status = Copy.text("已为当前应用暂停", "Paused in this app")
        } else if protection == .fullScreen {
            status = fullScreenStatus
        } else if rest != nil || isPracticing {
            status = Copy.text("休息中", "On a break")
        } else if schedule.isIdle {
            status = Copy.text("空闲中，定时提醒已暂停", "Timed reminders paused while idle")
        } else if let (reminder, remaining) = snapshot.next {
            let delay = snapshot.presentationDelay(for: remaining, notBefore: nextPresentation)
            let countdown = reminderCountdown(delay)
            status = Copy.text("下次提醒 · \(reminder.name) · \(countdown)", "Next · \(reminder.name) · \(countdown)")
        } else {
            status = Copy.text("定时提醒已关闭", "Timed reminders off")
        }
        menu.addItem(withTitle: status, action: nil, keyEquivalent: "")
        if schedule.pausedUntil == nil, protection == nil, !schedule.isIdle, rest == nil, !isPracticing,
           let next = snapshot.next, !next.0.usesEdgeEntrance,
           let (reminder, remaining) = snapshot.screenBreak {
            let delay = snapshot.presentationDelay(for: remaining, notBefore: nextPresentation)
            let countdown = reminderCountdown(delay)
            menu.addItem(withTitle: Copy.text("下次休息 · \(reminder.name) · \(countdown)",
                                            "Next break · \(reminder.name) · \(countdown)"),
                         action: nil, keyEquivalent: "")
        }
        if preferences.headphoneMovementReminders {
            menu.addItem(withTitle: headphoneMonitor.statusLine, action: nil, keyEquivalent: "")
            if schedule.rules[.stand]?.enabled == true {
                menu.addItem(standingCountdownItem)
                refreshStandingCountdown(snapshot.standingRemaining)
            }
        }
        menu.addItem(.separator())
        if rest != nil {
            add(Copy.text("结束休息", "End Break"), #selector(closeRest))
        } else {
            add(Copy.text("现在休息", "Take a Break"), #selector(takeBreak))
            if let nudge, nudge.policy.offersBreak {
                add(Copy.text("稍后 5 分钟", "Snooze for 5 Min"), #selector(snoozeNudge))
            }
        }
        add(Copy.text("预览狐狸", "Preview Fox"), #selector(preview))
        add(Copy.text("预览眨眼提醒", "Preview Blink"), #selector(previewBlink))
        add(Copy.text("预览喝水提醒", "Preview Water"), #selector(previewWater))
        add(Copy.text("预览休息插画", "Preview Break"), #selector(previewRest))
        add(Copy.text("提肛练习…", "Kegel Exercises…"), #selector(openPelvicPractice))
        if schedule.pausedUntil != nil {
            add(Copy.text("继续提醒", "Resume Reminders"), #selector(resume))
        } else {
            add(Copy.text("暂停 30 分钟", "Pause for 30 Min"), #selector(pause))
        }
        menu.addItem(.separator())
        add(Copy.text("设置…", "Settings…"), #selector(openSettings), key: ",")
        #if DEBUG
        let debugItem = NSMenuItem(title: Copy.text("开发预览", "Developer Preview"), action: nil, keyEquivalent: "")
        let debug = NSMenu()
        for edge in EntranceOrigin.allCases {
            let item = NSMenuItem(title: edge.previewTitle,
                                  action: #selector(previewEdge(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = edge.rawValue
            debug.addItem(item)
        }
        let seeded = NSMenuItem(title: Copy.text("重置随机种子 42", "Reset Seed to 42"), action: #selector(reseed), keyEquivalent: "")
        seeded.target = self
        debug.addItem(seeded)
        let quick = NSMenuItem(title: Copy.text("5 秒后预览完整流程", "Preview Full Flow in 5 Seconds"),
                               action: #selector(quickPreview), keyEquivalent: "")
        quick.target = self
        debug.addItem(quick)
        debugItem.submenu = debug
        menu.addItem(debugItem)
        #endif
        add(AboutView.title, #selector(openAbout))
        add(Copy.quitTitle, #selector(quit), key: "q")
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        statusMenuIsOpen = true
        item?.button?.toolTip = nil
    }

    func menuDidClose(_ menu: NSMenu) {
        if menu === self.menu { statusMenuIsOpen = false }
    }

    private func add(_ title: String, _ action: Selector, key: String = "") {
        menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
    }

    #if DEBUG
    @objc func reseed() {
        random = SeededRandom(seed: 42)
        previousEdge = nil
        previousEdgeMotion = nil
        previousBlinkMotion = nil
        previousRestScene = nil
    }

    @objc private func previewEdge(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let edge = EntranceOrigin(rawValue: name) else { return }
        dismissNudge(animated: false)
        show(batch: ReminderBatch(main: .look), origin: .preview, forcedEdge: edge)
    }

    @objc private func quickPreview() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, presentationAvailable, !isExcluded else { return }
            show(batch: ReminderBatch(main: .look), mode: .demo)
        }
    }
    #endif
}
