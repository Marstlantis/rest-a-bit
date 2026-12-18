import AppKit
import QuartzCore
import SwiftUI

struct FoxProgressTrack: View {
    static let runningPoses: [FoxPose] = [.land, .gather, .run]

    let fox: [CGImage]
    let palette: Palette
    let progress: Double
    let breakDuration: TimeInterval
    let interpolate: Bool

    static func strideDuration(for breakDuration: TimeInterval) -> TimeInterval {
        let slowdown = min(1, max(0, (breakDuration - 20) / (300 - 20)))
        return 0.48 + slowdown * 0.24
    }

    var body: some View {
        GeometryReader { track in
            let width = track.size.width
            let x = 16 + max(0, width - 32) * progress
            ZStack(alignment: .bottomLeading) {
                Capsule().fill(palette.track).frame(height: 3)
                Capsule().fill(palette.accent).frame(width: width * progress, height: 3)
                if !fox.isEmpty {
                    ProgressFoxSprite(frames: fox, strideDuration: Self.strideDuration(for: breakDuration))
                        .frame(width: 42, height: 32)
                        .position(x: x, y: 16)
                }
            }
            .animation(interpolate ? .linear(duration: 0.19) : nil, value: progress)
        }
    }
}

private struct ProgressFoxSprite: NSViewRepresentable {
    let frames: [CGImage]
    let strideDuration: TimeInterval

    func makeNSView(context: Context) -> ProgressFoxSpriteView {
        ProgressFoxSpriteView(frames: frames, strideDuration: strideDuration)
    }

    // The drawings are loaded once when the break opens.
    func updateNSView(_ view: ProgressFoxSpriteView, context: Context) {}
}

@MainActor
final class ProgressFoxSpriteView: NSView {
    static let viewIdentifier = NSUserInterfaceItemIdentifier("progressFoxSprite")
    private static let animationKey = "progressFox.gait"
    private let frames: [CGImage]
    private let strideDuration: TimeInterval
    private let artwork = CALayer()

    init(frames: [CGImage], strideDuration: TimeInterval) {
        self.frames = frames
        self.strideDuration = strideDuration
        super.init(frame: .zero)
        identifier = Self.viewIdentifier
        setAccessibilityElement(false)
        artwork.contents = frames.first
        artwork.contentsGravity = .resizeAspect
        layer = artwork
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            artwork.removeAnimation(forKey: Self.animationKey)
            return
        }
        guard frames.count > 1, artwork.animation(forKey: Self.animationKey) == nil else { return }

        // The stride has its own clock so progress updates cannot skip or repeat poses.
        let times = frames.indices.map { NSNumber(value: Double($0) / Double(frames.count)) }
        let run = CAKeyframeAnimation.foxFrames(frames, startTimes: times, duration: strideDuration)
        run.repeatCount = .infinity
        artwork.add(run, forKey: Self.animationKey)
    }

    #if DEBUG
    var activeStrideDuration: TimeInterval? { artwork.animation(forKey: Self.animationKey)?.duration }
    #endif
}
