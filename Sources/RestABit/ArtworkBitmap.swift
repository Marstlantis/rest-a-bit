import CoreGraphics
import Foundation
import ImageIO

enum ArtworkBitmap {
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)

    static func sRGBFrame(_ image: CGImage) -> CGImage? {
        // Normalize WebP byte layouts before handing the surface to Core Animation.
        let rgba = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let sRGB, let bitmap = CGContext(data: nil, width: image.width, height: image.height,
                                               bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                               space: sRGB, bitmapInfo: rgba) else { return nil }
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bitmap.makeImage()
    }

    static func load(_ url: URL, maxPixelSize: Int? = nil) -> CGImage? {
        autoreleasepool {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, [
                kCGImageSourceShouldCache: false
            ] as CFDictionary) else { return nil }
            let image: CGImage?
            if let maxPixelSize {
                image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                    kCGImageSourceShouldCacheImmediately: true
                ] as CFDictionary)
            } else {
                image = CGImageSourceCreateImageAtIndex(source, 0, [
                    kCGImageSourceShouldCache: true,
                    kCGImageSourceShouldCacheImmediately: true
                ] as CFDictionary)
            }
            guard let image else { return nil }
            guard url.pathExtension == "webp" else { return image }
            switch image.alphaInfo {
            case .none, .noneSkipFirst, .noneSkipLast: return image
            default: return sRGBFrame(image)
            }
        }
    }
}
