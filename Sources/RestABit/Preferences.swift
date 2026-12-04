import AppKit
import SwiftUI
import RestABitCore

struct ExcludedApp: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let bundlePath: String?

    init(id: String, name: String, bundlePath: String? = nil) {
        self.id = id
        self.name = name
        self.bundlePath = bundlePath
    }
}

final class Preferences: ObservableObject {
    static let breakDurationRange = 1...3_600

    @Published var rules: [Reminder: ReminderRule] { didSet { save(); changed?() } }
    @Published private var breakDurations: [Reminder: Int] { didSet { save() } }
    @Published var excluded: [ExcludedApp] { didSet { save(); changed?() } }
    @Published var autoStart: Bool { didSet { save(); changed?() } }
    @Published var pauseForFullScreen: Bool { didSet { save(); changed?() } }
    @Published var showMenuBarProgress: Bool { didSet { save(); changed?() } }
    @Published var headphoneMovementReminders: Bool { didSet { save(); changed?() } }
    @Published var headphoneMovementMinutes: Int { didSet { save(); changed?() } }
    @Published var edgeMotion: EdgeMotion { didSet { save(); changed?() } }
    @Published var blinkMotion: BlinkMotion { didSet { save(); changed?() } }
    @Published var restScene: RestScene { didSet { save(); changed?() } }
    @Published var language: AppLanguage { didSet { save(); changed?() } }
    var changed: (() -> Void)?

    private let defaults: UserDefaults?
    private static let key = "RestABitPreferences.v1"
    private static let recoveryBackupKey = "RestABitPreferences.v1.recoveryBackup"
    private static let verifiedHeadphoneRoutesKey = "RestABitVerifiedHeadphoneRoutes.v1"
    private static let previousDomain = "local.foxpause.app"
    private static let previousKey = "FoxPausePreferences.v1"
    private static let shoulderIntervalMigrationVersion = 1

    private struct Stored: Codable {
        var rules: [Reminder: ReminderRule]
        var excluded: [ExcludedApp]
        var autoStart: Bool
        var pauseForFullScreen: Bool? = nil
        var showMenuBarProgress: Bool? = nil
        var edgeMotion: EdgeMotion? = nil
        var blinkMotion: BlinkMotion? = nil
        var restScene: RestScene? = nil
        var language: AppLanguage? = nil
        var pelvicRule: ReminderRule? = nil
        var breakDurations: [Reminder: Int]? = nil
        var shoulderRule: ReminderRule? = nil
        var headphoneMovementReminders: Bool? = nil
        var headphoneMovementMinutes: Int? = nil
        var shoulderIntervalMigrationVersion: Int? = nil
    }

    init(defaults: UserDefaults? = .standard, previousDomain: String = Preferences.previousDomain) {
        self.defaults = defaults
        let current = defaults?.data(forKey: Self.key)
        let data: Data?
        if current == nil, defaults != nil {
            data = UserDefaults(suiteName: previousDomain)?.data(forKey: Self.previousKey)
        } else {
            data = current
        }
        let stored = data.flatMap { Self.decodeStored($0, defaults: defaults) }
        var savedRules = stored?.rules ?? [:]
        if let pelvicRule = stored?.pelvicRule { savedRules[.pelvicFloor] = pelvicRule }
        let shoulderRule = stored?.shoulderRule ?? savedRules[.shoulders]
        let usesOldShoulderInterval = shoulderRule?.minutes == 30
            && (stored?.shoulderIntervalMigrationVersion ?? 0) < Self.shoulderIntervalMigrationVersion
        if let shoulderRule {
            savedRules[.shoulders] = usesOldShoulderInterval
                ? ReminderRule(enabled: shoulderRule.enabled, minutes: Reminder.shoulders.defaultMinutes)
                : shoulderRule
        }
        rules = ReminderSchedule(rules: savedRules).rules
        breakDurations = (stored?.breakDurations ?? [:]).filter {
            $0.key.usesEdgeEntrance && Self.breakDurationRange.contains($0.value)
        }
        excluded = stored?.excluded ?? []
        autoStart = stored?.autoStart ?? false
        pauseForFullScreen = stored?.pauseForFullScreen ?? true
        showMenuBarProgress = stored?.showMenuBarProgress ?? false
        headphoneMovementReminders = stored?.headphoneMovementReminders ?? false
        headphoneMovementMinutes = HeadphoneMovementReminder.boundedMinutes(
            stored?.headphoneMovementMinutes ?? HeadphoneMovementReminder.defaultMinutes)
        edgeMotion = stored?.edgeMotion ?? .rotate
        blinkMotion = stored?.blinkMotion ?? .rotate
        restScene = stored?.restScene ?? .rotate
        language = stored?.language ?? .system
        if usesOldShoulderInterval || (current == nil && stored != nil) { save() }
    }

    private static func decodeStored(_ data: Data, defaults: UserDefaults?) -> Stored? {
        let decoder = JSONDecoder()
        if let intact = try? decoder.decode(Stored.self, from: data) { return intact }

        // Preserve the last unreadable record before a later settings change rewrites it.
        if let defaults, defaults.data(forKey: recoveryBackupKey) != data {
            defaults.set(data, forKey: recoveryBackupKey)
        }
        guard let fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }

        func decode<Value: Decodable>(_ value: Any?, as type: Value.Type = Value.self) -> Value? {
            guard let value, let fragment = try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed)
            else { return nil }
            return try? decoder.decode(type, from: fragment)
        }

        func reminderValues<Value: Decodable>(_ field: String, as type: Value.Type) -> [Reminder: Value]? {
            if let intact = decode(fields[field], as: [Reminder: Value].self) { return intact }
            // Codable stores dictionaries with Reminder keys as alternating keys and values.
            guard let pairs = fields[field] as? [Any] else { return nil }
            var recovered: [Reminder: Value] = [:]
            // An orphaned key at the end does not invalidate the preceding complete pairs.
            for index in stride(from: 0, to: pairs.count - 1, by: 2) {
                if let reminder = decode(pairs[index], as: Reminder.self),
                   let value = decode(pairs[index + 1], as: type) {
                    recovered[reminder] = value
                }
            }
            return recovered
        }

        let exclusions = (fields["excluded"] as? [Any])?.compactMap { decode($0, as: ExcludedApp.self) } ?? []
        return Stored(rules: reminderValues("rules", as: ReminderRule.self) ?? [:],
                      excluded: exclusions, autoStart: decode(fields["autoStart"]) ?? false,
                      pauseForFullScreen: decode(fields["pauseForFullScreen"]),
                      showMenuBarProgress: decode(fields["showMenuBarProgress"]),
                      edgeMotion: decode(fields["edgeMotion"]), blinkMotion: decode(fields["blinkMotion"]),
                      restScene: decode(fields["restScene"]), language: decode(fields["language"]),
                      pelvicRule: decode(fields["pelvicRule"]), breakDurations: reminderValues("breakDurations", as: Int.self),
                      shoulderRule: decode(fields["shoulderRule"]),
                      headphoneMovementReminders: decode(fields["headphoneMovementReminders"]),
                      headphoneMovementMinutes: decode(fields["headphoneMovementMinutes"]),
                      shoulderIntervalMigrationVersion: decode(fields["shoulderIntervalMigrationVersion"]))
    }

    func breakSeconds(for reminder: Reminder) -> Int {
        breakDurations[reminder] ?? Int(reminder.presentationSeconds)
    }

    var verifiedHeadphoneRoutes: Set<Data> {
        get { Set(defaults?.array(forKey: Self.verifiedHeadphoneRoutesKey) as? [Data] ?? []) }
        set { defaults?.set(Array(newValue), forKey: Self.verifiedHeadphoneRoutesKey) }
    }

    func setBreakSeconds(_ seconds: Int, for reminder: Reminder) {
        guard reminder.usesEdgeEntrance, Self.breakDurationRange.contains(seconds),
              seconds != breakSeconds(for: reminder) else { return }
        breakDurations[reminder] = seconds == Int(reminder.presentationSeconds) ? nil : seconds
    }

    private func save() {
        // Older builds still decode the original reminder keys when users roll back.
        let stored = Stored(rules: rules.filter { $0.key != .pelvicFloor && $0.key != .shoulders },
                            excluded: excluded, autoStart: autoStart,
                            pauseForFullScreen: pauseForFullScreen, showMenuBarProgress: showMenuBarProgress,
                            edgeMotion: edgeMotion, blinkMotion: blinkMotion, restScene: restScene, language: language,
                            pelvicRule: rules[.pelvicFloor], breakDurations: breakDurations.isEmpty ? nil : breakDurations,
                            shoulderRule: rules[.shoulders], headphoneMovementReminders: headphoneMovementReminders,
                            headphoneMovementMinutes: headphoneMovementMinutes,
                            shoulderIntervalMigrationVersion: Self.shoulderIntervalMigrationVersion)
        if let data = try? JSONEncoder().encode(stored) { defaults?.set(data, forKey: Self.key) }
    }
    #if DEBUG
    static func verifyMigration() -> Bool {
        let domain = "local.restabit.probe." + UUID().uuidString
        let previous = domain + ".previous"
        guard let fresh = UserDefaults(suiteName: domain),
              let legacy = UserDefaults(suiteName: previous) else { return false }
        defer {
            fresh.removePersistentDomain(forName: domain)
            legacy.removePersistentDomain(forName: previous)
        }

        let excluded = [ExcludedApp(id: "example.invalid.editor", name: "Synthetic Editor")]
        let rule = ReminderRule(enabled: false, minutes: 37)
        let storedStanding = ReminderRule(minutes: 60)
        let old = Stored(rules: [.look: rule, .stand: storedStanding], excluded: excluded, autoStart: true)
        guard let encoded = try? JSONEncoder().encode(old) else { return false }
        legacy.set(encoded, forKey: previousKey)
        let migrated = Preferences(defaults: fresh, previousDomain: previous)
        guard migrated.rules[.look] == rule,
              migrated.rules[.stand] == storedStanding,
              migrated.breakSeconds(for: .look) == 20, migrated.breakSeconds(for: .stand) == 300,
              migrated.rules[.blink] == ReminderRule(minutes: 10),
              migrated.rules[.pelvicFloor] == .init(enabled: false, minutes: 120),
              migrated.rules[.shoulders] == Reminder.shoulders.defaultRule, !migrated.headphoneMovementReminders,
              migrated.headphoneMovementMinutes == 15, migrated.verifiedHeadphoneRoutes.isEmpty,
              migrated.excluded == excluded, migrated.autoStart, migrated.pauseForFullScreen, !migrated.showMenuBarProgress,
              fresh.data(forKey: key) != nil,
              legacy.data(forKey: previousKey) == encoded else { return false }

        guard migrated.edgeMotion == .rotate, migrated.blinkMotion == .rotate, migrated.restScene == .rotate, migrated.language == .system else { return false }
        migrated.autoStart = false
        migrated.pauseForFullScreen = false
        migrated.showMenuBarProgress = true
        migrated.edgeMotion = .peek
        migrated.blinkMotion = .sway
        migrated.restScene = .shore
        migrated.language = .english
        let practiceRule = ReminderRule(minutes: 180)
        migrated.rules[.pelvicFloor] = practiceRule
        migrated.rules[.shoulders] = ReminderRule(minutes: Reminder.shoulders.defaultMinutes)
        migrated.headphoneMovementReminders = true
        migrated.headphoneMovementMinutes = 27
        let verifiedRoute = Data(repeating: 14, count: 32)
        migrated.verifiedHeadphoneRoutes = [verifiedRoute]
        migrated.setBreakSeconds(32, for: .look)
        migrated.setBreakSeconds(145, for: .stand)
        migrated.setBreakSeconds(0, for: .look)
        guard let saved = fresh.data(forKey: key),
              var oldPracticeSettings = (try? JSONSerialization.jsonObject(with: saved)) as? [String: Any]
        else { return false }
        oldPracticeSettings["practiceReminders"] = ["date": 0, "count": 2]
        guard let oldPracticeData = try? JSONSerialization.data(withJSONObject: oldPracticeSettings) else { return false }
        fresh.set(oldPracticeData, forKey: key)
        let reopened = Preferences(defaults: fresh, previousDomain: previous)
        let persists = !reopened.autoStart && !reopened.pauseForFullScreen && reopened.showMenuBarProgress
            && reopened.rules[.pelvicFloor] == practiceRule
            && reopened.rules[.shoulders] == ReminderRule(minutes: Reminder.shoulders.defaultMinutes)
            && reopened.headphoneMovementReminders
            && reopened.headphoneMovementMinutes == 27
            && reopened.verifiedHeadphoneRoutes == [verifiedRoute]
            && reopened.rules[.look] == rule && reopened.excluded == excluded
            && reopened.breakSeconds(for: .look) == 32 && reopened.breakSeconds(for: .stand) == 145
            && reopened.edgeMotion == .peek && reopened.blinkMotion == .sway && reopened.restScene == .shore && reopened.language == .english
        var oldShoulderSettings = old
        oldShoulderSettings.shoulderRule = ReminderRule(minutes: 30)
        guard let oldShoulderData = try? JSONEncoder().encode(oldShoulderSettings) else { return false }
        fresh.set(oldShoulderData, forKey: key)
        let expected = ReminderRule(minutes: Reminder.shoulders.defaultMinutes)
        let upgraded = Preferences(defaults: fresh, previousDomain: previous)
        let savedUpgrade = fresh.data(forKey: key).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
        guard persists, upgraded.rules[.shoulders] == expected, savedUpgrade?.shoulderRule == expected,
              savedUpgrade?.shoulderIntervalMigrationVersion == Self.shoulderIntervalMigrationVersion else { return false }
        let explicitRule = ReminderRule(minutes: 30)
        upgraded.rules[.shoulders] = explicitRule
        return Preferences(defaults: fresh, previousDomain: previous).rules[.shoulders] == explicitRule
    }
    static func verifyRecovery() -> Bool {
        let domain = "local.restabit.recovery." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: domain) else { return false }
        defer { defaults.removePersistentDomain(forName: domain) }

        func reopenPreferences() -> Preferences {
            Preferences(defaults: defaults, previousDomain: domain + ".legacy")
        }

        let original = reopenPreferences()
        let rule = ReminderRule(enabled: false, minutes: 47)
        let shoulderRule = ReminderRule(minutes: 30)
        let excluded = ExcludedApp(id: "example.invalid.editor", name: "Synthetic Editor")
        original.rules[.look] = rule
        original.rules[.shoulders] = shoulderRule
        original.excluded = [excluded]
        original.setBreakSeconds(33, for: .look)
        original.setBreakSeconds(125, for: .stand)
        guard let data = defaults.data(forKey: key),
              var fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rules = fields["rules"] as? [Any] else { return false }
        fields["rules"] = rules + ["water"]
        fields["breakDurations"] = ["look", "bad-value", "stand", 125, "water"]
        guard let corrupted = try? JSONSerialization.data(withJSONObject: fields) else { return false }
        defaults.set(corrupted, forKey: key)
        let recovered = reopenPreferences()
        recovered.showMenuBarProgress = true
        let reopened = reopenPreferences()
        guard reopened.rules[.look] == rule, reopened.excluded == [excluded], reopened.breakSeconds(for: .look) == 20,
              reopened.breakSeconds(for: .stand) == 125, reopened.showMenuBarProgress,
              reopened.rules[.shoulders] == shoulderRule,
              defaults.data(forKey: recoveryBackupKey) == corrupted else { return false }

        let unreadable = Data("invalid JSON".utf8)
        defaults.set(unreadable, forKey: key)
        let fallback = reopenPreferences()
        fallback.language = .english
        return defaults.data(forKey: recoveryBackupKey) == unreadable &&
            reopenPreferences().language == .english
    }
    #endif

}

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
                row(Copy.text("语言", "Language"), icon: "globe") {
                    Picker(Copy.text("语言", "Language"), selection: $preferences.language) {
                        ForEach(AppLanguage.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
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
                    let rule = preferences.rules[reminder] ?? reminder.defaultRule
                    HStack(spacing: 8) {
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
                        Stepper(value: binding(for: reminder, \.minutes), in: 1...240) {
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
                row(Copy.text("入场动作", "Entrance animation"), icon: "arrow.turn.down.right") {
                    Picker(Copy.text("入场动作", "Entrance animation"), selection: $preferences.edgeMotion) {
                        ForEach(EdgeMotion.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                row(Copy.text("眨眼动作", "Blink animation"), icon: "eye") {
                    Picker(Copy.text("眨眼动作", "Blink animation"), selection: $preferences.blinkMotion) {
                        ForEach(BlinkMotion.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                row(Copy.text("休息插画", "Break illustration"), icon: "photo") {
                    Picker(Copy.text("休息插画", "Break illustration"), selection: $preferences.restScene) {
                        ForEach(RestScene.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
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

private struct BreakDurationButton: View {
    let reminder: Reminder
    @ObservedObject var preferences: Preferences
    @State private var showingEditor = false

    private var title: String {
        reminder == .look ? Copy.text("远眺时长", "Eye break duration") : Copy.text("站立时长", "Standing break duration")
    }

    private func durationLabel(_ seconds: Int) -> String {
        let minutes = seconds / 60
        let remainder = seconds % 60
        if minutes == 0 { return Copy.text("\(remainder) 秒", "\(remainder) sec") }
        if remainder == 0 { return Copy.text("\(minutes) 分钟", "\(minutes) min") }
        return Copy.text("\(minutes) 分 \(remainder) 秒", "\(minutes) min \(remainder) sec")
    }

    var body: some View {
        let current = preferences.breakSeconds(for: reminder)
        let duration = durationLabel(current)
        Button {
            showingEditor = true
        } label: {
            Text(Copy.text("休息 \(duration)", "Rest \(duration)"))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(width: 96)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .accessibilityLabel(title)
        .accessibilityValue(duration)
        .help(title)
        .popover(isPresented: $showingEditor, arrowEdge: .bottom) {
            BreakDurationEditor(title: title, current: current, defaultSeconds: Int(reminder.presentationSeconds)) { seconds in
                preferences.setBreakSeconds(seconds, for: reminder)
                showingEditor = false
            }
        }
    }
}

private struct BreakDurationEditor: View {
    let title: String
    let defaultSeconds: Int
    let commit: (Int) -> Void
    @State private var input: String
    @FocusState private var editingDuration: Bool

    init(title: String, current: Int, defaultSeconds: Int, commit: @escaping (Int) -> Void) {
        self.title = title
        self.defaultSeconds = defaultSeconds
        self.commit = commit
        _input = State(initialValue: String(current))
    }

    private var seconds: Int? {
        let normalized = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: .widthInsensitive, locale: nil)
        guard let value = Int(normalized), Preferences.breakDurationRange.contains(value) else { return nil }
        return value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            HStack(spacing: 8) {
                TextField("", text: $input)
                    .accessibilityLabel(title)
                    .textFieldStyle(.roundedBorder)
                    .monospacedDigit()
                    .frame(width: 72)
                    .focused($editingDuration)
                    .onSubmit(save)
                Text(Copy.text("秒", "sec"))
                    .foregroundStyle(.secondary)
            }
            if seconds == nil {
                Text(Copy.text("请输入 1–3600 之间的整数。", "Enter a whole number from 1 to 3600."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                Button(Copy.text("恢复默认", "Restore default")) {
                    input = String(defaultSeconds)
                }
                Spacer(minLength: 0)
                Button(Copy.text("保存", "Save"), action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(seconds == nil)
            }
        }
        .padding(14)
        .frame(width: 246)
        .task { editingDuration = true }
    }

    private func save() {
        guard let seconds else { return }
        commit(seconds)
    }
}
