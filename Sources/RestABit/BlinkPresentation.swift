import AppKit
import QuartzCore
import SwiftUI
import RestABitCore

@MainActor
final class BlinkPresentation {
    enum Cue: Equatable {
        case blink(BlinkMotion), movement

        var title: String {
            self == .movement ? Copy.text("肩颈活动", "Neck and shoulder movement") : Reminder.blink.name
        }

        var message: String {
            self == .movement ? Copy.text("动哈肩颈嘛", "Move your neck and shoulders") : Reminder.blink.nudge
        }
    }

    private let panel: NudgePanel
    private let scene: NSView
    private let player: FoxPlayer?
    private let badge: NSHostingView<BlinkBadge>
    private let clip: FoxClip?
    let preview: Bool
    private let cue: Cue

    init(screen: NSScreen, art: FoxArt?, motion: Bool, cue: Cue, preview: Bool) {
        self.preview = preview
        self.cue = cue
        let safe = screen.visibleFrame
        let size = CGSize(width: cue == .movement ? 270 : 226, height: 207)
        let frame = CGRect(x: safe.midX - size.width / 2, y: safe.midY - size.height / 2,
                           width: size.width, height: size.height)
        panel = NudgePanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        configure(panel, level: NudgePresentation.level)
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.title = cue.title

        scene = NSView(frame: CGRect(origin: .zero, size: size))
        scene.wantsLayer = true
        if let art {
            let player = FoxPlayer(frame: CGRect(x: 0, y: 39, width: size.width, height: size.height - 39),
                                   art: art, backingScale: screen.backingScaleFactor)
            scene.addSubview(player)
            self.player = player
            switch cue {
            case .movement:
                clip = motion ? FoxClip.stretch(in: size.width) : nil
            case .blink(let style):
                clip = motion && art.hasBlinkSequence ? FoxClip.blink(in: size.width, motion: style) : nil
            }
        } else {
            player = nil
            clip = nil
        }
        badge = NSHostingView(rootView: BlinkBadge(cue: cue))
        badge.frame = CGRect(x: 0, y: 0, width: size.width, height: player == nil ? size.height : 51)
        scene.addSubview(badge)
        panel.contentView = scene
    }

    func show() {
        if let clip, let player {
            player.prepare(clip)
            scene.layer?.opacity = 0
            panel.orderFrontRegardless()
            DispatchQueue.main.async { [weak self] in
                guard let self, panel.isVisible else { return }
                player.play(clip)
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [0, 1, 1, 0, 0]
                let blinkDuration = Reminder.blink.presentationSeconds
                let hold = clip.duration - blinkDuration
                fade.keyTimes = [0, NSNumber(value: 0.13 * blinkDuration / clip.duration),
                                 NSNumber(value: (0.80 * blinkDuration + hold) / clip.duration),
                                 NSNumber(value: (0.94 * blinkDuration + hold) / clip.duration), 1]
                fade.duration = clip.duration
                scene.layer?.add(fade, forKey: "blink.appearance")
            }
        } else {
            player?.place(cue == .movement ? .stretch : .blinkOpen, at: CGPoint(x: scene.bounds.midX, y: 70))
            panel.orderFrontRegardless()
        }
        NSAccessibility.post(element: scene, notification: .announcementRequested,
                             userInfo: [.announcement: cue.message,
                                        .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    func refreshCopy() {
        panel.title = cue.title
        badge.rootView = BlinkBadge(cue: cue)
    }

    func close() {
        panel.close()
        scene.layer?.removeAllAnimations()
        player?.clear()
        panel.contentView = nil
    }

    #if DEBUG
    var passesPointerThrough: Bool { panel.ignoresMouseEvents }
    var isVisible: Bool { panel.isVisible }
    var hasVisibleContent: Bool {
        panel.isVisible && (scene.layer?.presentation()?.opacity ?? scene.layer?.opacity ?? 1) > 0.9
    }
    var windowFrame: CGRect { panel.frame }

    func capture(to file: URL) -> Bool {
        ProbeCapture.stage(scene, to: file)
    }
    #endif
}

private struct BlinkBadge: View {
    let cue: BlinkPresentation.Cue

    var body: some View {
        ReminderCapsule(reminder: cue == .movement ? .shoulders : .blink, message: cue.message)
            .shadow(color: .black.opacity(0.18), radius: 3, x: 0, y: 2)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
