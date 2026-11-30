import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import simd

private let side = 248
private let space = CGColorSpace(name: CGColorSpace.sRGB)!
private typealias Point = SIMD2<Float>
private typealias Pixel = SIMD4<Float>

enum BakeError: Error { case arguments, image(URL), output(URL) }

private struct TailRig {
    let root: Point
    let angle: Float
    let footLine: Float

    func velocity(at point: Point) -> Point {
        let weight = smoothStep((root.x - point.x) / 0.18)
        let abovePaws = 1 - smoothStep((point.y - footLine) / 0.07)
        let radius = point - root
        return Point(-radius.y, radius.x) * (weight * abovePaws)
    }

    func swing(at time: Float) -> Float {
        if time < 0.34 { return -0.52 * angle * smoothStep(time / 0.34) }
        return angle * (-0.52 + 1.52 * smoothStep((time - 0.34) / 0.66))
    }
}

private let rigs: [String: TailRig] = [
    "sitting": TailRig(root: Point(0.50, 0.825), angle: 0.095, footLine: 1),
    "standing": TailRig(root: Point(0.45, 0.665), angle: 0.11, footLine: 0.79),
]

private func smoothStep(_ value: Float) -> Float {
    let t = min(1, max(0, value))
    return t * t * (3 - 2 * t)
}

private func context(data: UnsafeMutableRawPointer? = nil) -> CGContext {
    CGContext(data: data, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

private func load(_ url: URL) throws -> [Pixel] {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw BakeError.image(url) }
    let canvas = context()
    let size = CGFloat(side)
    let scale = size / CGFloat(max(image.width, image.height))
    let width = CGFloat(image.width) * scale
    let height = CGFloat(image.height) * scale
    canvas.interpolationQuality = .high
    canvas.draw(image, in: CGRect(x: (size - width) / 2, y: (size - height) / 2, width: width, height: height))
    let buffer = canvas.data!.assumingMemoryBound(to: SIMD4<UInt8>.self)
    let drawing = (0..<(side * side)).map { Pixel(buffer[$0]) }
    var minimum = Point(repeating: Float(side))
    var maximum = Point.zero
    for (offset, pixel) in drawing.enumerated() where pixel.w >= 128 {
        let point = Point(Float(offset % side), Float(offset / side))
        minimum = simd_min(minimum, point)
        maximum = simd_max(maximum, point)
    }
    let extent = maximum - minimum
    guard extent.x > 0, extent.y > 0 else { throw BakeError.image(url) }
    let fit = min((Float(side) * 0.80) / extent.x, (Float(side) * 0.84) / extent.y)
    let center = (minimum.x + maximum.x) / 2
    let offset = Point(Float(side - 1) / 2 - center * fit, Float(side - 1) * 0.93 - maximum.y * fit)
    return (0..<drawing.count).map { index in
        let point = Point(Float(index % side), Float(index / side))
        return sample(drawing, at: ((point - offset) / fit) / Float(side - 1))
    }
}

private func sample(_ image: [Pixel], at position: Point) -> Pixel {
    let p = position * Float(side - 1)
    guard p.x >= 0, p.y >= 0, p.x <= Float(side - 1), p.y <= Float(side - 1) else { return .zero }
    let x = Int(p.x), y = Int(p.y)
    let x1 = min(x + 1, side - 1), y1 = min(y + 1, side - 1)
    let fx = p.x - Float(x), fy = p.y - Float(y)
    let top = image[y * side + x] * (1 - fx) + image[y * side + x1] * fx
    let bottom = image[y1 * side + x] * (1 - fx) + image[y1 * side + x1] * fx
    return top * (1 - fy) + bottom * fy
}

private func save(_ pixels: [Pixel], to url: URL) throws {
    var bytes = pixels.map { SIMD4<UInt8>(simd_clamp($0.rounded(.toNearestOrAwayFromZero), .zero, Pixel(repeating: 255))) }
    try bytes.withUnsafeMutableBytes { buffer in
        guard let image = context(data: buffer.baseAddress).makeImage(),
              let writer = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw BakeError.output(url) }
        CGImageDestinationAddImage(writer, image, nil)
        guard CGImageDestinationFinalize(writer) else { throw BakeError.output(url) }
    }
}

private func bake(_ drawing: [Pixel], rig: TailRig, to folder: URL) throws {
    let unit = Float(side - 1)
    // The resting drawing already occupies frame 0, so the release reuses it at the end.
    let squeeze = (0...17).map { rig.swing(at: Float($0) / 17) }
    let release = (1..<12).map { rig.angle * (1 - smoothStep(Float($0) / 12)) }
    for (index, angle) in (squeeze + release).enumerated() {
        let frame = (0..<drawing.count).map { offset -> Pixel in
            let point = Point(Float(offset % side), Float(offset / side)) / unit
            guard angle != 0, rig.velocity(at: point) != .zero else { return drawing[offset] }
            // One continuous texture bends at the tail root. The outer plume swings as
            // a group and the pixels behind the root stay pinned.
            var source = point
            for _ in 0..<8 {
                source -= rig.velocity(at: source) * (angle / 8)
            }
            return sample(drawing, at: source)
        }
        try save(frame, to: folder.appendingPathComponent(String(format: "frame-%03d.png", index)))
    }
}

let args = CommandLine.arguments
guard args.count == 4, let rig = rigs[args[1]] else {
    FileHandle.standardError.write(Data("Usage: animate_practice sitting|standing DRAWING.png OUTPUT_DIRECTORY\n".utf8))
    throw BakeError.arguments
}
try bake(load(URL(fileURLWithPath: args[2])), rig: rig, to: URL(fileURLWithPath: args[3]))
