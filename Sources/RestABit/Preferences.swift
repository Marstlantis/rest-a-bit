import Foundation
import Combine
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

    @Published var rules: [Reminder: ReminderRule] { didSet { preferenceChanged() } }
    @Published private var breakDurations: [Reminder: Int] { didSet { save() } }
    @Published var excluded: [ExcludedApp] { didSet { preferenceChanged() } }
    @Published var autoStart: Bool { didSet { preferenceChanged() } }
    @Published var pauseForFullScreen: Bool { didSet { preferenceChanged() } }
    @Published var showMenuBarProgress: Bool { didSet { preferenceChanged() } }
    @Published var headphoneMovementReminders: Bool { didSet { preferenceChanged() } }
    @Published var headphoneMovementMinutes: Int { didSet { preferenceChanged() } }
    @Published var edgeMotion: EdgeMotion { didSet { preferenceChanged() } }
    @Published var blinkMotion: BlinkMotion { didSet { preferenceChanged() } }
    @Published var restScene: RestScene { didSet { preferenceChanged() } }
    @Published var language: AppLanguage { didSet { preferenceChanged() } }
    var changed: (() -> Void)?

    private let defaults: UserDefaults?
    private static let key = "RestABitPreferences.v1"
    private static let recoveryBackupKey = "RestABitPreferences.v1.recoveryBackup"
    private static let verifiedHeadphoneRoutesKey = "RestABitVerifiedHeadphoneRoutes.v1"
    private static let previousDomain = "local.foxpause.app"
    private static let previousKey = "FoxPausePreferences.v1"
    private static let shoulderIntervalMigrationVersion = 1

    init(defaults: UserDefaults? = .standard, previousDomain: String = Preferences.previousDomain) {
        self.defaults = defaults
        let current = defaults?.data(forKey: Self.key)
        let data: Data?
        if current == nil, defaults != nil {
            data = UserDefaults(suiteName: previousDomain)?.data(forKey: Self.previousKey)
        } else {
            data = current
        }
        let stored = data.flatMap { blob in
            StoredPreferences.decode(blob) {
                if let defaults, defaults.data(forKey: Self.recoveryBackupKey) != blob {
                    defaults.set(blob, forKey: Self.recoveryBackupKey)
                }
            }
        }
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

    private func preferenceChanged() {
        save()
        changed?()
    }

    private func save() {
        // Older builds still decode the original reminder keys when users roll back.
        let stored = StoredPreferences(
            rules: rules.filter { $0.key != .pelvicFloor && $0.key != .shoulders },
            excluded: excluded, autoStart: autoStart,
            pauseForFullScreen: pauseForFullScreen, showMenuBarProgress: showMenuBarProgress,
            edgeMotion: edgeMotion, blinkMotion: blinkMotion, restScene: restScene, language: language,
            pelvicRule: rules[.pelvicFloor], breakDurations: breakDurations.isEmpty ? nil : breakDurations,
            shoulderRule: rules[.shoulders], headphoneMovementReminders: headphoneMovementReminders,
            headphoneMovementMinutes: headphoneMovementMinutes,
            shoulderIntervalMigrationVersion: Self.shoulderIntervalMigrationVersion
        )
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
        let old = StoredPreferences(rules: [.look: rule, .stand: storedStanding], excluded: excluded, autoStart: true)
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
        let savedUpgrade = fresh.data(forKey: key).flatMap { try? JSONDecoder().decode(StoredPreferences.self, from: $0) }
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

        // Also exercise a valid JSON blob from an older build with out-of-range
        // intervals, and prove an unrelated edit saves the normalized rules.
        fields["rules"] = ["look", ["enabled": true, "minutes": 0],
                           "stand", ["enabled": false, "minutes": 999]]
        fields["breakDurations"] = nil
        guard let outOfRange = try? JSONSerialization.data(withJSONObject: fields) else { return false }
        defaults.set(outOfRange, forKey: key)
        let bounded = reopenPreferences()
        guard bounded.rules[.look]?.minutes == 1, bounded.rules[.stand]?.minutes == 240,
              bounded.rules[.stand]?.enabled == false, bounded.excluded == [excluded] else { return false }
        bounded.language = .chinese
        guard let saved = defaults.data(forKey: key),
              let stored = try? JSONDecoder().decode(StoredPreferences.self, from: saved),
              stored.rules[.look]?.minutes == 1, stored.rules[.stand]?.minutes == 240 else { return false }

        let unreadable = Data("invalid JSON".utf8)
        defaults.set(unreadable, forKey: key)
        let fallback = reopenPreferences()
        fallback.language = .english
        return defaults.data(forKey: recoveryBackupKey) == unreadable &&
            reopenPreferences().language == .english
    }
    #endif

}
