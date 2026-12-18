import AppKit
import QuartzCore

extension CAKeyframeAnimation {
    static func foxFrames(_ frames: [CGImage], startTimes: [NSNumber], duration: TimeInterval) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = frames
        // Discrete drawings need one final boundary after the last frame.
        animation.keyTimes = startTimes + [1]
        animation.calculationMode = .discrete
        animation.duration = duration
        return animation
    }
}

@MainActor
final class FoxPlayer: NSView {
    private let wrapper = CALayer()
    private let sprite = CALayer()
    private let art: FoxArt
    private let maxPixelSize: Int?
    private var preparedFrames: [FoxPose: CGImage] = [:]

    init(frame: CGRect, art: FoxArt, backingScale: CGFloat) {
        self.art = art
        // Keep the full drawing at Retina scale for tilted poses.
        maxPixelSize = backingScale < 2 ? Int(ceil(172 * backingScale)) : nil
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(wrapper)
        wrapper.bounds = CGRect(x: 0, y: 0, width: 154, height: 120)
        sprite.frame = wrapper.bounds
        sprite.contentsGravity = .resizeAspect
        sprite.minificationFilter = .trilinear
        wrapper.addSublayer(sprite)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    func prepare(_ clip: FoxClip) {
        guard let firstPoint = clip.points.first, let firstPose = clip.poses.first else { return }
        preparedFrames = art.frames(for: clip.poses.map(\.frame), maxPixelSize: maxPixelSize)
        place(preparedFrames[firstPose.frame], at: firstPoint.position, mirrored: clip.mirrored,
              tilt: clip.angles.first.map { CGFloat($0.angle) } ?? 0)
    }

    func place(_ pose: FoxPose, at point: CGPoint) {
        place(art.frame(for: pose, maxPixelSize: maxPixelSize), at: point, mirrored: false, tilt: 0)
    }

    private func place(_ image: CGImage?, at point: CGPoint, mirrored: Bool, tilt: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        setPose(image, at: point, mirrored: mirrored, tilt: tilt)
        CATransaction.commit()
    }

    private func setPose(_ image: CGImage?, at point: CGPoint, mirrored: Bool, tilt: CGFloat) {
        wrapper.setAffineTransform(CGAffineTransform(scaleX: mirrored ? -1 : 1, y: 1))
        wrapper.position = position(point, mirrored: mirrored)
        sprite.setAffineTransform(CGAffineTransform(rotationAngle: tilt))
        sprite.contents = image
    }

    func play(_ clip: FoxClip) {
        defer { preparedFrames.removeAll() }
        guard let finalPoint = clip.points.last, let finalPose = clip.poses.last else { return }

        let path = CAKeyframeAnimation(keyPath: "position")
        path.values = clip.points.map { NSValue(point: position($0.position, mirrored: clip.mirrored)) }
        path.keyTimes = clip.points.map { NSNumber(value: $0.time / clip.duration) }
        path.calculationMode = clip.pacedPath ? .linear : .cubic
        path.duration = clip.duration

        let frames = clip.poses.compactMap { preparedFrames[$0.frame] }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        setPose(preparedFrames[finalPose.frame], at: finalPoint.position, mirrored: clip.mirrored, tilt: 0)
        wrapper.add(path, forKey: "entrance.path")
        if frames.count == clip.poses.count {
            let times = clip.poses.map { NSNumber(value: $0.time / clip.duration) }
            sprite.add(CAKeyframeAnimation.foxFrames(frames, startTimes: times, duration: clip.duration),
                       forKey: "entrance.drawings")
        }
        if !clip.angles.isEmpty {
            let tilt = CAKeyframeAnimation(keyPath: "transform.rotation")
            tilt.values = clip.angles.map(\.angle)
            tilt.keyTimes = clip.angles.map { NSNumber(value: $0.time / clip.duration) }
            tilt.duration = clip.duration
            sprite.add(tilt, forKey: "entrance.tilt")
        }
        CATransaction.commit()
    }

    func clear() {
        preparedFrames.removeAll()
        wrapper.removeAllAnimations()
        sprite.removeAllAnimations()
        sprite.contents = nil
    }

    func settle(at point: CGPoint) {
        wrapper.removeAllAnimations()
        sprite.removeAllAnimations()
        wrapper.position = point
    }

    #if DEBUG
    var settledPosition: CGPoint { wrapper.position }
    #endif

    private func position(_ point: CGPoint, mirrored: Bool) -> CGPoint {
        CGPoint(x: mirrored ? bounds.width - point.x : point.x, y: point.y)
    }
}
