import AppKit
import RestABitCore

@MainActor
extension AppDelegate {
    func registerSystemEvents() {
        let events: [Notification.Name] = [
            NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
            NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.accessibilityDisplayOptionsDidChangeNotification
        ]
        for event in events {
            workspace.notificationCenter.addObserver(self, selector: #selector(systemChanged(_:)), name: event, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(systemChanged(_:)),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(systemChanged(_:)),
                                                               name: Notification.Name(name), object: nil)
        }
    }

    @objc private func systemChanged(_ note: Notification) {
        item?.button?.toolTip = nil
        let wasBlocked = !blocks.isEmpty
        switch note.name {
        case NSWorkspace.willSleepNotification: blocks.insert(.sleep)
        case NSWorkspace.didWakeNotification: blocks.remove(.sleep)
        case NSWorkspace.screensDidSleepNotification: blocks.insert(.displaySleep)
        case NSWorkspace.screensDidWakeNotification: blocks.remove(.displaySleep)
        case NSWorkspace.sessionDidResignActiveNotification: blocks.insert(.inactiveSession)
        case NSWorkspace.sessionDidBecomeActiveNotification: blocks.remove(.inactiveSession)
        case Notification.Name("com.apple.screenIsLocked"): blocks.insert(.lock)
        case Notification.Name("com.apple.screenIsUnlocked"): blocks.remove(.lock)
        case NSWorkspace.didActivateApplicationNotification:
            let activated = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let foreground = activated ?? workspace.frontmostApplication
            foregroundProtection.invalidateFullScreen()
            if rest != nil && rest?.frontmostPID != foreground?.processIdentifier {
                cancelPresentation()
            }
            tick(activatedApplication: foreground)
            return
        case NSWorkspace.activeSpaceDidChangeNotification, NSApplication.didChangeScreenParametersNotification:
            foregroundProtection.invalidateFullScreen()
            cancelPresentation()
            tick()
            return
        default:
            cancelPresentation()
            return
        }
        if !wasBlocked && !blocks.isEmpty {
            cancelPresentation(cooldown: 0)
            schedule.suspend(at: Date())
            headphoneMonitor.configure(enabled: preferences.headphoneMovementReminders && !testing,
                                       availableAtDesk: false)
        } else if wasBlocked && blocks.isEmpty {
            tick()
        }
    }
}
