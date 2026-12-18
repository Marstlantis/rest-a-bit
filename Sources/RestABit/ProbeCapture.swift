#if DEBUG
import AppKit
import ImageIO
import UniformTypeIdentifiers

@MainActor
enum ProbeCapture {
    static func click(_ point: CGPoint, in window: NSWindow) -> Bool {
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [],
                                                  timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber,
                                                  context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return false }
            NSApp.postEvent(event, atStart: false)
        }
        return true
    }

    static func frameIndices(count: Int, keepAll: Bool) -> Set<Int> {
        guard count > 0 else { return [] }
        return keepAll ? Set(0..<count) : [0, count / 2, count - 1]
    }

    // Compare the rendered artwork only. Labels, controls and the countdown
    // change even when the illustration has failed to switch sides.
    static func mirroredPose(_ first: URL, _ second: URL, in bounds: CGRect, cardWidth: CGFloat) -> Bool {
        let side = 96
        func pixels(_ file: URL) -> [UInt8]? {
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
            let scale = CGFloat(image.width) / cardWidth
            guard let pose = image.cropping(to: bounds.applying(.init(scaleX: scale, y: scale))) else { return nil }
            var data = [UInt8](repeating: 0, count: side * side * 4)
            let drawn = data.withUnsafeMutableBytes { raw in
                guard let context = CGContext(data: raw.baseAddress, width: side, height: side,
                                              bitsPerComponent: 8, bytesPerRow: side * 4,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.draw(pose, in: CGRect(x: 0, y: 0, width: side, height: side))
                return true
            }
            return drawn ? data : nil
        }
        guard let a = pixels(first), let b = pixels(second) else { return false }
        var flipped = 0, direct = 0, samples = 0
        for y in 0..<side {
            for x in 0..<side {
                let dx = 2 * x + 1 - side, dy = 2 * y + 1 - side
                guard dx * dx + dy * dy < side * side else { continue }
                let i = 4 * (y * side + x), j = 4 * (y * side + side - 1 - x)
                for channel in 0..<3 {
                    flipped += abs(Int(a[i + channel]) - Int(b[j + channel]))
                    direct += abs(Int(a[i + channel]) - Int(b[i + channel]))
                    samples += 1
                }
            }
        }
        // Allow subpixel antialiasing, but reject unchanged or blank artwork.
        return flipped < samples * 3 && direct > samples * 5 && flipped * 3 < direct
    }

    static func scrollView(in root: NSView) -> NSScrollView? {
        (root as? NSScrollView) ?? root.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }

    static func view(with identifier: NSUserInterfaceItemIdentifier, in root: NSView) -> NSView? {
        if root.identifier == identifier { return root }
        return root.subviews.lazy.compactMap { view(with: identifier, in: $0) }.first
    }

    static func stage(_ view: NSView, in canvas: CGRect? = nil, flipped: Bool = false, to file: URL) -> Bool {
        guard let model = view.layer else { return false }
        let canvas = canvas ?? view.bounds
        let size = canvas.size
        guard let context = CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.scaleBy(x: 2, y: 2)
        if flipped {
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
        }
        context.translateBy(x: -canvas.minX, y: -canvas.minY)
        (model.presentation() ?? model).render(in: context)
        guard let image = context.makeImage(),
              let writer = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { return false }
        CGImageDestinationAddImage(writer, image, nil)
        return CGImageDestinationFinalize(writer)
    }

    static func view(_ view: NSView, to file: URL) -> Bool {
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: file)) != nil
    }
}
#endif
