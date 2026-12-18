/// A demo can exercise the real break controls without consuming a reminder.
/// A fallback after a focus failure can only be acknowledged.
public struct NudgePolicy {
    public enum Mode: Equatable {
        case scheduled, preview, demo
        case fallback(recordReminder: Bool)
    }

    public let reminder: Reminder
    public let mode: Mode

    public init(_ reminder: Reminder, mode: Mode) {
        self.reminder = reminder
        self.mode = mode
    }

    public var recordsReminder: Bool { mode == .scheduled || mode == .fallback(recordReminder: true) }
    public var offersBreak: Bool { reminder.usesEdgeEntrance && (mode == .scheduled || mode == .demo) }
    public var usesEdgeEntrance: Bool { reminder.usesEdgeEntrance && (offersBreak || mode == .preview) }
    public var showsBlinkCue: Bool { mode == .scheduled && reminder.usesEdgeEntrance }
    public var duration: Double {
        if mode == .preview { return 6 }
        return reminder == .water ? reminder.presentationSeconds : 10
    }

    public func autoStarts(enabled: Bool) -> Bool {
        offersBreak && (enabled || mode == .demo)
    }
}
