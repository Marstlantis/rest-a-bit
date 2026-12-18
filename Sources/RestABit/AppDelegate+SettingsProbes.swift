#if DEBUG
import AppKit
import OSLog
import SwiftUI
import RestABitCore

@MainActor
extension AppDelegate {
    private func verifyRunningAppMenu(in host: NSView, fixtureID: String) async -> Bool {
        let originalExclusions = preferences.excluded
        defer { preferences.excluded = originalExclusions }
        preferences.excluded = []
        try? await Task.sleep(for: .milliseconds(120))
        guard let button = ProbeCapture.view(with: .init("addExcludedApplication"), in: host) as? NSPopUpButton,
              let runningMenu = button.item(at: 1)?.submenu, button.item(at: 2)?.action != nil else { return false }
        let cancelTracking: @MainActor @Sendable () -> Void = { runningMenu.cancelTrackingWithoutAnimation() }
        let dismissMenu = Timer(timeInterval: 0.12, repeats: false) { _ in
            MainActor.assumeIsolated(cancelTracking)
        }
        RunLoop.main.add(dismissMenu, forMode: .eventTracking)
        runningMenu.popUp(positioning: nil, at: .zero, in: button)
        dismissMenu.invalidate()
        guard runningMenu.items.count == 1, let item = runningMenu.item(at: 0),
              let candidate = item.representedObject as? ExcludedApp, candidate.id == fixtureID,
              item.isEnabled, item.image != nil else { return false }
        runningMenu.performActionForItem(at: 0)
        try? await Task.sleep(for: .milliseconds(150))
        guard preferences.excluded == [candidate], runningExcludedAppCandidates().isEmpty else { return false }
        preferences.excluded = []
        return runningExcludedAppCandidates().map(\.id) == [fixtureID]
    }

    func verifySettings(output: URL) async -> [String] {
        var lines: [String] = []
        openSettings()
        try? await Task.sleep(for: .milliseconds(250))
        let settingsCaptured = settings?.contentView.map {
            ProbeCapture.view($0, to: output.appendingPathComponent("settings.png"))
        } ?? false
        lines.append("Settings rendered: \(settingsCaptured)")
        lines.append("AirPods Pro icon and compatibility details open: \(await verifyAirPodsSettingsButton(output: output))")
        let expectedTitle = Copy.chinese ? "歇哈嘛设置" : "Rest a Bit Settings"
        lines.append("Settings title matches: \(settings?.title == expectedTitle) [\(expectedTitle)]")
        if let window = settings, let host = window.contentView {
            let fixtureURL = output.appendingPathComponent("Fixture.app")
            let sheet = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 180, height: 80),
                                 styleMask: [.titled], backing: .buffered, defer: false)
            window.beginSheet(sheet, completionHandler: nil)
            try? await Task.sleep(for: .milliseconds(100))
            window.endSheet(sheet)
            addExcludedAppAfterSheet(fixtureURL)
            addExcludedAppAfterSheet(fixtureURL)
            try? await Task.sleep(for: .milliseconds(350))
            let expectedID = Bundle(url: fixtureURL)?.bundleIdentifier
            let updated = expectedID != nil && preferences.excluded.count == 1 &&
                preferences.excluded.first?.id == expectedID && window.attachedSheet == nil
            var captured = false
            var runningMenuVerified = false
            if let scroll = ProbeCapture.scrollView(in: host), let document = scroll.documentView {
                let origin = scroll.contentView.bounds.origin
                let bottom = document.isFlipped ? max(0, document.frame.height - scroll.contentView.bounds.height) : 0
                scroll.contentView.scroll(to: CGPoint(x: origin.x, y: bottom))
                scroll.reflectScrolledClipView(scroll.contentView)
                try? await Task.sleep(for: .milliseconds(150))
                captured = ProbeCapture.view(host, to: output.appendingPathComponent("settings-excluded.png"))
                if let expectedID {
                    runningMenuVerified = await verifyRunningAppMenu(in: host, fixtureID: expectedID)
                }
                scroll.contentView.scroll(to: origin)
                scroll.reflectScrolledClipView(scroll.contentView)
            }
            lines.append("Excluded app appears after sheet closes without reopening settings: \(updated && captured)")
            lines.append("Running app menu adds the fixture and filters existing exclusions: \(runningMenuVerified)")
            let syntheticHelper = fixtureURL.appendingPathComponent("Contents/Frameworks/Fixture Helper.app", isDirectory: true)
            let identity = ForegroundIdentity(bundleIdentifier: "example.invalid.helper", locations: [syntheticHelper])
            let unrelated = ForegroundIdentity(bundleIdentifier: "example.invalid.helper", locations: [])
            let iconAndMatching = preferences.excluded.first.map { exclusion in
                let olderExclusion = ExcludedApp(id: exclusion.id, name: exclusion.name)
                return exclusion.applicationIcon != nil && identity.matches(exclusion)
                    && identity.matches(olderExclusion) && !unrelated.matches(exclusion)
            } ?? false
            lines.append("Excluded icon and nested helper matching verified: \(iconAndMatching)")
        }
        settings?.setContentSize(NSSize(width: 480, height: settings?.contentView?.frame.height ?? 660))
        preferences.excluded.append(ExcludedApp(
            id: "local.restabit.demo-long-name",
            name: "Sample Application with an Unusually Long Name for Checking English Settings Layout at the Minimum Window Width"
        ))
        for language in [AppLanguage.english, .chinese] {
            preferences.language = language
            try? await Task.sleep(for: .milliseconds(150))
            let title = language == .chinese ? "歇哈嘛设置" : "Rest a Bit Settings"
            let quit = language == .chinese ? "退出歇哈嘛" : "Quit Rest a Bit"
            let logo = language == .chinese ? "歇哈嘛" : "Rest a Bit"
            let verified = settings?.title == title && menu.items.last?.title == quit
                && item?.button?.image?.accessibilityDescription == logo && item?.button?.toolTip != Copy.name
            let captured = settings?.contentView.map {
                ProbeCapture.view($0, to: output.appendingPathComponent("settings-\(language.rawValue).png"))
            } ?? false
            lines.append("Live language \(language.rawValue) updated: \(verified && captured)")
        }
        preferences.language = .system
        let originalAppearance = NSApp.appearance
        NSApp.appearance = NSAppearance(named: .darkAqua)
        preferences.showMenuBarProgress = true
        try? await Task.sleep(for: .milliseconds(150))
        let darkProgressSettings = settings?.contentView.map {
            ProbeCapture.view($0, to: output.appendingPathComponent("settings-progress-dark.png"))
        } ?? false
        lines.append("Enabled menu-bar progress settings rendered in dark mode: \(darkProgressSettings)")
        preferences.showMenuBarProgress = false
        NSApp.appearance = originalAppearance
        let settingsFrame = settings?.frame
        settings?.close()
        let released = settings == nil
        openSettings()
        lines.append("Closed settings rebuilds at the same position: \(released && settings?.frame == settingsFrame)")
        settings?.close()
        var aboutRendered = true
        for language in [AppLanguage.chinese, .english] {
            preferences.language = language
            let title = language == .chinese ? "关于歇哈嘛" : "About Rest a Bit"
            guard let menuItem = menu.items.first(where: { $0.title == title }), let action = menuItem.action,
                  NSApp.sendAction(action, to: menuItem.target, from: menuItem), let aboutWindow else {
                aboutRendered = false
                break
            }
            try? await Task.sleep(for: .milliseconds(150))
            let captured = aboutWindow.contentView.map {
                ProbeCapture.view($0, to: output.appendingPathComponent("about-\(language.rawValue).png"))
            } ?? false
            aboutRendered = aboutRendered && aboutWindow.title == title && aboutWindow.isVisible && captured
        }
        aboutWindow?.close()
        lines.append("About opens from the menu, updates language and closes: \(aboutRendered && aboutWindow == nil)")
        lines.append("AirPods test reports monitoring pause and clears the message on retry: \(await verifyAirPodsTestInterruption(output: output))")
        return lines
    }
}
#endif
