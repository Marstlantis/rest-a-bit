import SwiftUI
import QuartzCore

struct PracticeBackdrop: View {
    let size: CGFloat
    let dark: Bool
    let shoulders: Bool
    let inviting: Bool
    let motion: Bool

    var body: some View {
        ZStack {
            glow(.blue, x: -0.11, y: -0.06, opacity: 0.38)
            glow(.cyan, x: 0.27, y: 0.08, opacity: 0.28)
            glow(.indigo, x: -0.28, y: 0.14, opacity: 0.19)
            if shoulders {
                glow(Color(red: 1, green: 0.96, blue: 0.90), x: 0, y: 0, opacity: 0.73)
                    .scaleEffect(0.75)
            }
            if inviting && motion {
                ZStack {
                    Circle().fill(RadialGradient(colors: [Color.blue.opacity(0.30), Color.blue.opacity(0)],
                                                 center: .center, startRadius: 0, endRadius: size * 0.27))
                        .frame(width: size * 0.54, height: size * 0.54)
                        .offset(x: size * 0.70, y: -size * 0.22)
                    GlassDrops(size: size, dark: dark)
                        .frame(width: size * 2, height: size)
                    // Leave the contact area clear for the animated neck.
                    Circle().trim(from: 0.045, to: 0.84)
                        .stroke(AngularGradient(colors: [.cyan.opacity(0), .cyan.opacity(0.50), .blue.opacity(0.18),
                                                         .white.opacity(0.95), .white.opacity(0), .white.opacity(0)], center: .center),
                                lineWidth: 3)
                        .frame(width: size * 0.946, height: size * 0.946)
                        .blur(radius: 1.4)
                }
                .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .animation(motion ? .easeOut(duration: 0.24) : nil, value: inviting)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func glow(_ color: Color, x: CGFloat, y: CGFloat, opacity: Double) -> some View {
        Circle().fill(RadialGradient(colors: [color.opacity(opacity), color.opacity(opacity * 0.58),
                                              color.opacity(0)], center: .center,
                                     startRadius: 0, endRadius: size * 0.74))
            .frame(width: size * 1.48, height: size * 1.48)
            .offset(x: shoulders ? 0 : size * x, y: size * y)
    }
}

// Two open contours share their endpoints once the drops touch. The implicit
// closing edges fill the neck without drawing a seam across it.
private struct GlassDrops: NSViewRepresentable {
    let size: CGFloat
    let dark: Bool

    private func contour(distance: CGFloat, neck: CGFloat) -> CGPath {
        let path = CGMutablePath()
        // Split the big circle at ±30° so only its edge facing the
        // smaller drop stretches. Keep the same cubic segments in every keyframe.
        let joined = neck > 0
        let big: CGFloat = joined ? 73 : 71
        let small = joined ? 73 : distance - 19
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        let shoulder = joined ? point(65, neck) : point(71, 12.46)
        let lip = joined ? point(78, neck) : point(small, 10.5)
        path.move(to: point(big, -neck))
        path.addCurve(to: point(61.49, -35.5), control1: point(shoulder.x, -shoulder.y), control2: point(67.72, -24.7))
        path.addArc(center: .zero, radius: 71, startAngle: -.pi / 6, endAngle: -.pi * 11 / 6, clockwise: true)
        path.addCurve(to: point(big, neck), control1: point(67.72, 24.7), control2: shoulder)

        let inner = joined ? distance - 6 : distance - 10.5
        path.move(to: point(small, neck))
        path.addCurve(to: point(distance, 19), control1: lip, control2: point(inner, 19))
        path.addArc(center: point(distance, 0), radius: 19, startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true)
        path.addCurve(to: point(small, -neck), control1: point(inner, -19), control2: point(lip.x, -lip.y))
        var transform = CGAffineTransform(translationX: size, y: size / 2)
            .rotated(by: .pi / 9).scaledBy(x: size / 148, y: size / 148)
        return path.copy(using: &transform) ?? path
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        let glass = CAShapeLayer()
        view.layer = glass
        view.wantsLayer = true
        view.setAccessibilityElement(false)
        glass.lineWidth = 1.3
        glass.strokeColor = NSColor.white.withAlphaComponent(0.78).cgColor
        glass.shadowColor = NSColor.systemBlue.cgColor
        glass.shadowOffset = CGSize(width: 1, height: -3)
        glass.shadowRadius = 5
        glass.shadowOpacity = 0.28
        let apart = contour(distance: 116, neck: 0)
        glass.path = apart
        let merge = CAKeyframeAnimation(keyPath: "path")
        merge.values = [apart, contour(distance: 90, neck: 0), contour(distance: 85, neck: 14)]
        merge.keyTimes = [0, 0.62, 1]
        merge.timingFunctions = [.init(name: .easeIn), .init(name: .easeOut)]
        merge.duration = 4.3
        merge.autoreverses = true
        merge.repeatCount = .infinity
        glass.add(merge, forKey: "merge")

        let glint = CAGradientLayer()
        glint.type = .radial
        glint.colors = [NSColor.white.withAlphaComponent(0.94).cgColor, NSColor.white.withAlphaComponent(0).cgColor]
        glint.startPoint = CGPoint(x: 0.35, y: 0.65)
        glint.endPoint = CGPoint(x: 0.69, y: 0.99)
        glint.bounds.size = CGSize(width: size * 0.25, height: size * 0.25)
        func center(_ d: CGFloat) -> CGPoint {
            CGPoint(x: size + size * d / 148 * cos(.pi / 9), y: size / 2 + size * d / 148 * sin(.pi / 9))
        }
        glint.position = center(116)
        glass.addSublayer(glint)
        let travel = CAKeyframeAnimation(keyPath: "position")
        travel.values = [center(116), center(90), center(85)]
        travel.keyTimes = merge.keyTimes
        travel.timingFunctions = merge.timingFunctions
        travel.duration = merge.duration
        travel.autoreverses = true
        travel.repeatCount = .infinity
        glint.add(travel, forKey: "glint")
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view.layer as? CAShapeLayer)?.fillColor = NSColor.white.withAlphaComponent(dark ? 0.12 : 0.39).cgColor
    }

    static func dismantleNSView(_ view: NSView, coordinator: ()) {
        view.layer?.removeAnimation(forKey: "merge")
        view.layer?.sublayers?.first?.removeAnimation(forKey: "glint")
    }
}

// The text clock ticks once a second. Core Animation interpolates the arc
// independently, including after a manual jump to the next side.
struct PracticeRing: NSViewRepresentable {
    let size: CGFloat
    let remaining: Double
    let duration: Double
    let tone: Color
    let motion: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        let arc = CAShapeLayer()
        arc.fillColor = nil
        arc.lineWidth = 3
        arc.lineCap = .round
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: size / 2, y: size / 2), radius: size / 2 - 1.5,
                    startAngle: .pi / 2, endAngle: -.pi * 1.5, clockwise: true)
        arc.path = path
        view.layer = arc
        view.wantsLayer = true
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let arc = view.layer as? CAShapeLayer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        arc.strokeColor = NSColor(tone).cgColor
        arc.strokeEnd = motion ? 0 : remaining
        guard motion else {
            arc.removeAnimation(forKey: "countdown")
            return
        }
        if let current = arc.presentation()?.strokeEnd, abs(current - remaining) < 0.02,
           arc.animation(forKey: "countdown") != nil { return }
        let countdown = CABasicAnimation(keyPath: "strokeEnd")
        countdown.fromValue = remaining
        countdown.toValue = 0
        countdown.duration = remaining * duration
        countdown.timingFunction = CAMediaTimingFunction(name: .linear)
        arc.add(countdown, forKey: "countdown")
    }
}
