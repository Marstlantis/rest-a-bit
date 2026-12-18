import SwiftUI
import RestABitCore

struct BreakDurationButton: View {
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
