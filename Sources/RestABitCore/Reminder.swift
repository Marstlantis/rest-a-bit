import Foundation

public enum Reminder: String, CaseIterable, Codable, Hashable {
    case look, water, stand, blink, pelvicFloor, shoulders

    public var defaultMinutes: Int {
        switch self {
        case .look: 20
        case .water: 40
        case .stand: 30
        case .blink: 10
        case .pelvicFloor: 120
        case .shoulders: 150
        }
    }

    public var presentationSeconds: Double {
        switch self {
        case .look: 20
        case .water: 12
        case .stand: 300
        case .blink: 3.4
        case .pelvicFloor: 12
        case .shoulders: 12
        }
    }

    public var defaultRule: ReminderRule {
        ReminderRule(enabled: self != .pelvicFloor && self != .shoulders, minutes: defaultMinutes)
    }

    public var usesEdgeEntrance: Bool { self == .look || self == .stand }
}

public struct ReminderRule: Codable, Equatable {
    public static let minutesRange = 1...240
    public var enabled: Bool
    public var minutes: Int {
        didSet { minutes = Self.bounded(minutes) }
    }

    public init(enabled: Bool = true, minutes: Int) {
        self.enabled = enabled
        self.minutes = Self.bounded(minutes)
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(enabled: fields.decode(Bool.self, forKey: .enabled),
                      minutes: fields.decode(Int.self, forKey: .minutes))
    }

    private static func bounded(_ minutes: Int) -> Int {
        min(minutesRange.upperBound, max(minutesRange.lowerBound, minutes))
    }

    var seconds: TimeInterval { Double(minutes) * 60 }
}

public struct ReminderBatch: Equatable {
    public let main: Reminder
    public let included: [Reminder]

    public init(main: Reminder, included: [Reminder]? = nil) {
        self.main = main
        self.included = included ?? [main]
    }
}
