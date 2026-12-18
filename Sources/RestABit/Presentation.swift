import AppKit

@MainActor
final class NudgePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
class DismissiblePanel: NSPanel {
    var escape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    convenience init(practiceFrame: CGRect, title: String, view: NSView, dismiss: @escaping () -> Void) {
        self.init(contentRect: practiceFrame, styleMask: [.borderless, .nonactivatingPanel],
                  backing: .buffered, defer: false)
        configure(self, level: NudgePresentation.level)
        self.title = title
        escape = dismiss
        contentView = view
        hasShadow = true
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown && event.keyCode == 53 {
            escape?()
        } else {
            super.sendEvent(event)
        }
    }

    override func cancelOperation(_ sender: Any?) { escape?() }
}

@MainActor
func configure(_ panel: NSPanel, level: NSWindow.Level) {
    panel.isReleasedWhenClosed = false
    panel.isFloatingPanel = true
    panel.hidesOnDeactivate = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.level = level
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.becomesKeyOnlyIfNeeded = true
    panel.animationBehavior = .none
}
