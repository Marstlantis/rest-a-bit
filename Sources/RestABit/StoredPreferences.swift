import Foundation
import RestABitCore

struct StoredPreferences: Codable {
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

    static func decode(_ data: Data, onDamage: () -> Void) -> Self? {
        let decoder = JSONDecoder()
        if let intact = try? decoder.decode(Self.self, from: data) { return intact }

        onDamage()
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
        return Self(rules: reminderValues("rules", as: ReminderRule.self) ?? [:],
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
}
