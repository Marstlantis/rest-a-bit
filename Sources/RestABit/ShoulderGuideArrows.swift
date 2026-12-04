import SwiftUI
import RestABitCore

struct ShoulderGuideArrows: Shape {
    let step: ShoulderRelaxationTiming.Step

    func path(in rect: CGRect) -> Path {
        typealias Point = (CGFloat, CGFloat)
        var path = Path()

        func point(_ pair: Point) -> CGPoint {
            CGPoint(x: rect.minX + pair.0 * rect.width, y: rect.minY + pair.1 * rect.height)
        }

        func arrow(_ from: Point, via control: Point, to end: Point) {
            let start = point(from)
            let bend = point(control)
            let tip = point(end)
            path.move(to: start)
            path.addQuadCurve(to: tip, control: bend)

            let dx = tip.x - bend.x
            let dy = tip.y - bend.y
            let length = hypot(dx, dy)
            let back = rect.width * 0.036
            let wing = back * 0.49
            let x = dx / length
            let y = dy / length
            path.move(to: CGPoint(x: tip.x - x * back - y * wing, y: tip.y - y * back + x * wing))
            path.addLine(to: tip)
            path.addLine(to: CGPoint(x: tip.x - x * back + y * wing, y: tip.y - y * back - x * wing))
        }

        switch step {
        case .warmup:
            arrow((0.87, 0.55), via: (0.94, 0.34), to: (0.9, 0.15))
        case .sideBend:
            arrow((0.73, 0.12), via: (0.89, 0.15), to: (0.88, 0.34))
        case .neckFlexion:
            arrow((0.20, 0.15), via: (0.32, 0.16), to: (0.27, 0.31))
        case .neckExtension:
            arrow((0.82, 0.40), via: (0.94, 0.33), to: (0.86, 0.18))
        case .cowFace:
            arrow((0.24, 0.32), via: (0.23, 0.22), to: (0.31, 0.14))
            arrow((0.82, 0.67), via: (0.83, 0.59), to: (0.76, 0.54))
        case .elbowCircles, .elbowPulldown, .elbowOpenClose:
            break // These illustrations already show the motion at each elbow.
        }
        return path
    }
}
