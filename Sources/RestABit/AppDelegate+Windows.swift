import AppKit
import SwiftUI
import RestABitCore

@MainActor
extension AppDelegate: NSWindowDelegate {
    func refreshWindowLanguage() {
        settings?.title = Copy.settingsTitle
        if let aboutWindow, let host = aboutWindow.contentView as? NSHostingView<AboutView> {
            aboutWindow.title = AboutView.title
            host.rootView = AboutView(chinese: Copy.chinese)
            aboutWindow.setContentSize(host.fittingSize)
        }
    }

    @objc func openAbout() {
        if aboutWindow == nil {
            let host = NSHostingView(rootView: AboutView(chinese: Copy.chinese))
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = AboutView.title
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = host
            window.center()
            aboutWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        aboutWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func openSettings() {
        loginAtStartup.refresh()
        if settings == nil {
            let screenHeight = NSScreen.main?.visibleFrame.height ?? 820
            let height = max(425, min(790, screenHeight - 42))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 510, height: height),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = Copy.settingsTitle
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = NSHostingView(rootView: SettingsView(
                preferences: preferences, loginAtStartup: loginAtStartup,
                headphoneMonitor: headphoneMonitor,
                runningApps: { [weak self] in self?.runningExcludedAppCandidates() ?? [] },
                addRunningApp: { [weak self] in self?.applyExcludedApp($0) },
                chooseApp: { [weak self] in self?.addExcludedApp() },
                previewShoulders: { [weak self, weak window] in
                    self?.show(batch: ReminderBatch(main: .shoulders), origin: .manual, preferredScreen: window?.screen)
                }
            ))
            if let settingsFrame, NSScreen.screens.contains(where: { $0.visibleFrame.intersects(settingsFrame) }) {
                window.setFrame(settingsFrame, display: false)
            } else {
                window.center()
            }
            settings = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === aboutWindow { aboutWindow = nil }
        guard window === settings else { return }
        settingsFrame = window.frame
        settings = nil
    }

    private func addExcludedApp() {
        guard let settings, settings.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.applicationBundle]
        panel.prompt = Copy.text("添加", "Add")
        panel.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
        panel.beginSheetModal(for: settings) { [weak self] result in
            guard result == .OK, let url = panel.url else { return }
            self?.addExcludedAppAfterSheet(url)
        }
    }

    func addExcludedAppAfterSheet(_ url: URL) {
        // Deliver the change after AppKit finishes updating the sheet and its parent.
        DispatchQueue.main.async { [weak self] in self?.applyExcludedApp(url) }
    }

    func runningExcludedAppCandidates() -> [ExcludedApp] {
        #if DEBUG
        if testing {
            let fixture = probeFixturePID.flatMap { NSRunningApplication(processIdentifier: $0) }
            return ExcludedApp.runningCandidates(in: [fixture].compactMap { $0 }, excluding: preferences.excluded)
        }
        #endif
        return ExcludedApp.runningCandidates(in: workspace.runningApplications, excluding: preferences.excluded)
    }

    func applyExcludedApp(_ url: URL) {
        let canonical = url.resolvingSymlinksInPath().standardizedFileURL
        guard let bundle = Bundle(url: canonical), let id = bundle.bundleIdentifier else { return }
        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? canonical.deletingPathExtension().lastPathComponent
        applyExcludedApp(ExcludedApp(id: id, name: name, bundlePath: canonical.path))
    }

    private func applyExcludedApp(_ app: ExcludedApp) {
        if let index = preferences.excluded.firstIndex(where: { $0.id.caseInsensitiveCompare(app.id) == .orderedSame }) {
            if preferences.excluded[index] != app {
                preferences.excluded[index] = app
            }
        } else {
            preferences.excluded = preferences.excluded + [app]
        }
    }
}
