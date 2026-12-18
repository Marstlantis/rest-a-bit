import AppKit
import SwiftUI
import RestABitCore

@MainActor
private final class RestPanel: DismissiblePanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

@MainActor
final class RestPresentation: NSObject, NSWindowDelegate {
    enum Dismissal {
        case requested
        case focusLost
    }

    private let window: RestPanel
    private let motion: Bool
    private let screenFrame: CGRect
    let timing: RestTiming
    private var ended: ((Dismissal) -> Void)?
    let frontmostPID: pid_t?

    init(batch: ReminderBatch, screen: NSScreen, art: FoxArt?, duration: Double,
         scene: RestScene, motion: Bool, ended: @escaping (Dismissal) -> Void) {
        self.ended = ended
        self.motion = motion
        screenFrame = screen.frame
        let illustration = scene.illustration
        let maxPixelSize = Int(ceil(42 * screen.backingScaleFactor))
        let runningPoses = FoxProgressTrack.runningPoses
        let runningFrames = motion ? runningPoses.compactMap { art?.progressFrame(for: $0, maxPixelSize: maxPixelSize) } : []
        let frames = runningFrames.count == runningPoses.count
            ? runningFrames
            : [art?.progressFrame(for: .stand, maxPixelSize: maxPixelSize)].compactMap { $0 }
        timing = RestTiming(startedAt: ProcessInfo.processInfo.systemUptime, duration: duration)
        frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        window = RestPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        super.init()
        configure(window, level: .screenSaver)
        window.title = batch.main.name
        window.hasShadow = false
        window.isOpaque = true
        window.backgroundColor = .windowBackgroundColor
        window.delegate = self
        window.escape = { [weak self] in self?.ended?(.requested) }
        window.contentView = NSHostingView(rootView: RestScreen(batch: batch, timing: timing,
                                                               fox: frames, illustration: illustration, motion: motion,
                                                               close: { [weak self] in self?.ended?(.requested) }))
    }

    var hasKeyboard: Bool { window.isKeyWindow }

    func show() {
        window.setFrame(screenFrame, display: false)
        window.alphaValue = motion ? 0.04 : 1
        window.makeKeyAndOrderFront(nil)
        if motion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.23
                window.animator().alphaValue = 1
            }
        }
    }

    func close(animated: Bool, finished: @escaping () -> Void = {}) {
        window.delegate = nil
        window.escape = nil
        ended = nil
        guard animated && motion else {
            releaseWindow()
            finished()
            return
        }
        // Give up the keyboard at the scheduled end, even during the fade.
        window.ignoresMouseEvents = true
        window.resignKey()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.22
            window.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            DispatchQueue.main.async {
                self?.releaseWindow()
                finished()
            }
        })
    }

    private func releaseWindow() {
        window.close()
        window.contentView = nil
    }

    #if DEBUG
    var coversScreenAboveMenuBar: Bool {
        let number = CGWindowID(window.windowNumber)
        let descriptions = CGWindowListCopyWindowInfo(.optionIncludingWindow, number) as? [[String: Any]]
        let entry = descriptions?.first { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == number }
        let actualLayer = (entry?[kCGWindowLayer as String] as? NSNumber)?.intValue
        let menuBarLayer = max(Int(CGWindowLevelForKey(.mainMenuWindow)), Int(CGWindowLevelForKey(.statusWindow)))
        return window.frame == screenFrame && (actualLayer ?? window.level.rawValue) > menuBarLayer
    }

    func postEscapeForProbe() {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil,
                                           characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                           isARepeat: false, keyCode: 53) else { return }
        NSApp.postEvent(event, atStart: true)
    }

    func capture(to file: URL) -> Bool {
        window.contentView.map { ProbeCapture.view($0, to: file) } ?? false
    }

    func captureProgressFox(to file: URL) -> Bool {
        guard let sprite = progressFoxSprite else { return false }
        return ProbeCapture.stage(sprite, flipped: sprite.isFlipped, to: file)
    }

    var progressFoxStrideDuration: TimeInterval? { progressFoxSprite?.activeStrideDuration }

    private var progressFoxSprite: ProgressFoxSpriteView? {
        guard let host = window.contentView else { return nil }
        return ProbeCapture.view(with: ProgressFoxSpriteView.viewIdentifier, in: host) as? ProgressFoxSpriteView
    }
    #endif

    func windowDidResignKey(_ notification: Notification) {
        ended?(.focusLost)
    }
}
