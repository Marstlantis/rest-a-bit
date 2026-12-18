import AppKit
import SwiftUI
import RestABitCore

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var loginAtStartup: LoginAtStartup
    let headphoneMonitor: HeadphoneMotionMonitor
    let runningApps: () -> [ExcludedApp]
    let addRunningApp: (ExcludedApp) -> Void
    let chooseApp: () -> Void
    let previewShoulders: () -> Void

    var body: some View {
        Form {
            Section {
                pickerRow(Copy.text("语言", "Language"), icon: "globe", selection: $preferences.language, label: \.title)
                row(Copy.text("登录时启动", "Launch at login"), icon: "power") {
                    Toggle(Copy.text("登录时启动", "Launch at login"), isOn: Binding {
                        loginAtStartup.isRequested
                    } set: { value in
                        loginAtStartup.setRequested(value)
                    })
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                if loginAtStartup.needsApproval {
                    Button(Copy.text("打开系统登录项…", "Open Login Items…")) {
                        loginAtStartup.openLoginItems()
                    }
                    .padding(.leading, 30)
                }
                menuBarProgressRow
            } footer: {
                if let message = loginAtStartup.message {
                    Text(message)
                }
            }

            Section {
                ForEach(Reminder.allCases.filter { $0 != .shoulders }, id: \.self) { reminder in
                    reminderRow(reminder)
                }

                row(Copy.text("全屏时暂停提醒", "Pause in full screen"), icon: "arrow.up.left.and.arrow.down.right") {
                    Toggle(Copy.text("全屏时暂停提醒", "Pause in full screen"), isOn: $preferences.pauseForFullScreen)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                row(Copy.text("自动开始休息", "Start breaks automatically"),
                    detail: Copy.text("远眺和站立", "Eye and standing breaks"), icon: "timer") {
                    Toggle(Copy.text("自动开始休息", "Start breaks automatically"), isOn: $preferences.autoStart)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
            } header: {
                Text(Copy.text("提醒", "Reminders"))
            }

            Section {
                pickerRow(Copy.text("入场动作", "Entrance animation"), icon: "arrow.turn.down.right", selection: $preferences.edgeMotion, label: \.title)
                pickerRow(Copy.text("眨眼动作", "Blink animation"), icon: "eye", selection: $preferences.blinkMotion, label: \.title)
                pickerRow(Copy.text("休息插画", "Break illustration"), icon: "photo", selection: $preferences.restScene, label: \.title)
            } header: {
                Text(Copy.text("动画和插画", "Animations and illustrations"))
            }

            Section {
                let shoulderMinutes = preferences.rules[.shoulders]?.minutes ?? Reminder.shoulders.defaultMinutes
                row(Reminder.shoulders.name,
                    detail: Copy.text("每 \(shoulderMinutes) 分钟有效工作时间提醒拉伸。\n佩戴兼容 AirPods 时，可另开活动提醒。",
                                      "An illustrated break every \(shoulderMinutes) minutes of active work.\nCompatible AirPods can add a separate movement cue."),
                    icon: Reminder.shoulders.icon) {
                    AirPodsSettingsButton(enabled: $preferences.headphoneMovementReminders,
                                          minutes: $preferences.headphoneMovementMinutes,
                                          monitor: headphoneMonitor)
                    Button(Copy.text("试做", "Try it"), action: previewShoulders)
                    Toggle(Reminder.shoulders.name, isOn: binding(for: .shoulders, \.enabled))
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
            } header: {
                Text(Copy.text("实验功能", "Experimental features"))
            }

            ExcludedApplicationsSection(preferences: preferences, runningApps: runningApps,
                                        addRunningApp: addRunningApp, chooseApp: chooseApp)
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginAtStartup.refresh()
        }
        .frame(minWidth: 480, idealWidth: 510, minHeight: 425, idealHeight: 654)
    }

    private func reminderRow(_ reminder: Reminder) -> some View {
        let rule = preferences.rules[reminder] ?? reminder.defaultRule
        return HStack(spacing: 8) {
            ReminderGlyph(reminder: reminder)
                .foregroundStyle(.secondary)
            Text(reminder.name)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            if reminder.usesEdgeEntrance {
                BreakDurationButton(reminder: reminder, preferences: preferences)
            }
            Text(Copy.text("每 \(rule.minutes) 分钟", "Every \(rule.minutes) min"))
                .monospacedDigit()
                .foregroundStyle(rule.enabled ? Color.primary : Color.secondary)
                .frame(width: 96, alignment: .trailing)
            Stepper(value: binding(for: reminder, \.minutes), in: ReminderRule.minutesRange) {
                Text(Copy.text("\(reminder.name)提醒间隔", "Interval for \(reminder.name)"))
            }
            .labelsHidden()
            .frame(width: 24, alignment: .trailing)
            .disabled(!rule.enabled)
            .accessibilityValue(Copy.text("\(rule.minutes) 分钟",
                                          rule.minutes == 1 ? "1 minute" : "\(rule.minutes) minutes"))
            Toggle(reminder.name, isOn: binding(for: reminder, \.enabled))
                .toggleStyle(.switch)
                .labelsHidden()
                .frame(width: 44, alignment: .trailing)
        }
        .frame(minHeight: 24)
    }

    private func pickerRow<Option: Hashable & CaseIterable>(_ title: String, icon: String,
                                                           selection: Binding<Option>, label: KeyPath<Option, String>) -> some View
        where Option.AllCases: RandomAccessCollection {
        row(title, icon: icon) {
            Picker(title, selection: selection) {
                ForEach(Option.allCases, id: \.self) { Text($0[keyPath: label]).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    private var menuBarProgressRow: some View {
        let title = Copy.text("菜单栏休息进度", "Menu bar progress")
        let detail = Copy.text("狐狸随下一次远眺或站立的倒计时填色。", "Counts down to an eye or standing break.")
        return row(title, detail: detail) {
            Image(nsImage: StatusIcon.image(accessibilityLabel: "", fill: 0.5))
                .renderingMode(.template)
                .foregroundStyle(.primary)
        } content: {
            Toggle(title, isOn: $preferences.showMenuBarProgress)
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityHint(detail)
        }
    }

    private func row<Content: View>(_ title: String, detail: String? = nil, icon: String,
                                    @ViewBuilder content: () -> Content) -> some View {
        row(title, detail: detail) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
        } content: {
            content()
        }
    }

    private func row<Symbol: View, Content: View>(_ title: String, detail: String? = nil,
                                                  @ViewBuilder symbol: () -> Symbol,
                                                  @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            symbol()
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            content()
        }
        .frame(minHeight: 24)
    }

    private func binding<Value>(for reminder: Reminder, _ keyPath: WritableKeyPath<ReminderRule, Value>) -> Binding<Value> {
        Binding {
            (preferences.rules[reminder] ?? reminder.defaultRule)[keyPath: keyPath]
        } set: { value in
            preferences.rules[reminder, default: reminder.defaultRule][keyPath: keyPath] = value
        }
    }
}
