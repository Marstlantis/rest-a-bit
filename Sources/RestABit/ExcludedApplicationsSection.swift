import AppKit
import SwiftUI

struct ExcludedApplicationsSection: View {
    @ObservedObject var preferences: Preferences
    let runningApps: () -> [ExcludedApp]
    let addRunningApp: (ExcludedApp) -> Void
    let chooseApp: () -> Void

    var body: some View {
        Section {
            if preferences.excluded.isEmpty {
                Text(Copy.text("尚未添加应用", "No apps added"))
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(preferences.excluded) { app in
                        HStack(spacing: 8) {
                            ExcludedAppIcon(app: app)
                            Text(app.name)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 12)
                            Button {
                                preferences.excluded = preferences.excluded.filter { $0.id != app.id }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Copy.text("移除 \(app.name)", "Remove \(app.name)"))
                        }
                        .frame(minHeight: 24)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } header: {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(Copy.text("排除应用", "Excluded Apps"))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    AddExcludedApplicationMenu(
                        title: Copy.text("添加应用", "Add App"),
                        runningTitle: Copy.text("正在运行", "Running Apps"),
                        chooseTitle: Copy.text("选择应用…", "Choose App…"),
                        emptyTitle: Copy.text("没有可添加的运行中应用", "No running apps to add"),
                        runningApps: runningApps, addRunningApp: addRunningApp, chooseApp: chooseApp
                    )
                    .fixedSize()
                }
                Text(Copy.text("在这些应用中暂停提醒，切出后至少等 30 秒。",
                               "Reminders pause in these apps. They resume at least 30 sec after you switch away."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct AddExcludedApplicationMenu: NSViewRepresentable {
    let title: String
    let runningTitle: String
    let chooseTitle: String
    let emptyTitle: String
    let runningApps: () -> [ExcludedApp]
    let addRunningApp: (ExcludedApp) -> Void
    let chooseApp: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: true)
        button.identifier = NSUserInterfaceItemIdentifier("addExcludedApplication")
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        button.autoenablesItems = false
        button.addItems(withTitles: [title, runningTitle, chooseTitle])
        button.item(at: 0)?.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
        button.item(at: 1)?.submenu = context.coordinator.runningMenu
        button.item(at: 2)?.action = #selector(Coordinator.chooseApplication)
        button.item(at: 2)?.target = context.coordinator
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.configuration = self
        let changed = button.item(at: 0)?.title != title
        button.item(at: 0)?.title = title
        button.item(at: 1)?.title = runningTitle
        button.item(at: 2)?.title = chooseTitle
        button.setAccessibilityLabel(title)
        if changed {
            button.synchronizeTitleAndSelectedItem()
            button.invalidateIntrinsicContentSize()
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSMenuDelegate {
        let runningMenu = NSMenu()
        var configuration: AddExcludedApplicationMenu

        init(_ configuration: AddExcludedApplicationMenu) {
            self.configuration = configuration
            super.init()
            runningMenu.autoenablesItems = false
            runningMenu.delegate = self
            runningMenu.addItem(withTitle: configuration.emptyTitle, action: nil, keyEquivalent: "").isEnabled = false
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            for app in configuration.runningApps() {
                let item = menu.addItem(withTitle: app.name, action: #selector(addApplication(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = app
                if let icon = app.applicationIcon?.copy() as? NSImage {
                    icon.size = NSSize(width: 16, height: 16)
                    item.image = icon
                }
            }
            if menu.items.isEmpty {
                menu.addItem(withTitle: configuration.emptyTitle, action: nil, keyEquivalent: "").isEnabled = false
            }
        }

        @objc func addApplication(_ item: NSMenuItem) {
            guard let app = item.representedObject as? ExcludedApp else { return }
            let add = configuration.addRunningApp
            DispatchQueue.main.async { add(app) }
        }

        @objc func chooseApplication() {
            let choose = configuration.chooseApp
            DispatchQueue.main.async { choose() }
        }
    }
}

private struct ExcludedAppIcon: View {
    let app: ExcludedApp
    @State private var icon: NSImage?

    var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)
            } else {
                Image(systemName: "app")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
        .task(id: app) { icon = app.applicationIcon }
    }
}
