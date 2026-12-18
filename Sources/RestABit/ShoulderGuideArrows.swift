import SwiftUI
import RestABitCore

struct ShoulderGuideArrows: Shape {
    let step: ShoulderRelaxationTiming.Step
    let openElbows: Bool

    func path(in rect: CGRect) -> Path {
        typealias Point = (CGFloat, CGFloat)
        var path = Path()

        func point(_ pair: Point) -> CGPoint {
            CGPoint(x: rect.minX + pair.0 * rect.width, y: rect.minY + pair.1 * rect.height)
        }

        func arrow(_ from: Point, via control: Point, to end: Point, bothWays: Bool = false) {
            let start = point(from)
            let bend = point(control)
            let tip = point(end)
            path.move(to: start)
            path.addQuadCurve(to: tip, control: bend)

            arrowhead(at: tip, from: bend)
            if bothWays { arrowhead(at: start, from: bend) }
        }

        func arrowhead(at tip: CGPoint, from bend: CGPoint) {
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
            arrow((0.84, 0.55), via: (0.94, 0.36), to: (0.85, 0.22), bothWays: true)
        case .sideBend:
            arrow((0.27, 0.10), via: (0.12, 0.13), to: (0.10, 0.31))
        case .neckFlexion:
            arrow((0.84, 0.26), via: (0.94, 0.38), to: (0.84, 0.51))
        case .neckExtension:
            arrow((0.82, 0.43), via: (0.93, 0.38), to: (0.86, 0.26))
        case .cowFace:
            arrow((0.30, 0.17), via: (0.22, 0.31), to: (0.32, 0.43))
            arrow((0.77, 0.64), via: (0.84, 0.51), to: (0.71, 0.41))
        case .elbowOpenClose:
            if openElbows {
                arrow((0.19, 0.49), via: (0.27, 0.55), to: (0.36, 0.51))
                arrow((0.81, 0.49), via: (0.73, 0.55), to: (0.64, 0.51))
            }
        case .elbowCircles, .elbowPulldown:
            break // These illustrations already show the motion at each elbow.
        }
        return path
    }
}
