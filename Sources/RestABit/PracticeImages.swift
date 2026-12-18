import AppKit
import RestABitCore

@MainActor
final class PracticeImages {
    private lazy var attentive = Self.pelvicImage("attentive")
    private lazy var relaxed = Self.pelvicImage("relaxed")

    private static func pelvicImage(_ pose: String) -> CGImage? {
        Bundle.module.url(forResource: pose, withExtension: "webp", subdirectory: "Assets/PelvicPractice")
            .flatMap { ArtworkBitmap.load($0) }
    }

    func pelvicPose(resting: Bool) -> CGImage? {
        resting ? relaxed ?? attentive : attentive
    }

    private typealias Step = ShoulderRelaxationTiming.Step
    private static let decodeQueue = DispatchQueue(label: "local.restabit.shoulder-guide", qos: .utility)

    private var currentStep: Step?
    private var currentImage: CGImage?
    private var prepared: (step: Step, image: CGImage)?
    private lazy var openElbows = Bundle.module.url(forResource: "elbowOpen", withExtension: "webp",
                                                    subdirectory: "Assets/ShoulderGuide").flatMap { Self.shoulderPose($0) }

    func openPose(for cue: ShoulderRelaxationTiming.Cue) -> CGImage? {
        guard cue.step == .elbowOpenClose, cue.remaining > 0 else { return nil }
        let elapsed = ShoulderRelaxationTiming.stepSeconds - cue.remaining
        return Int(elapsed / 3).isMultiple(of: 2) ? openElbows : nil
    }

    func image(for step: ShoulderRelaxationTiming.Step) -> CGImage? {
        if currentStep == step { return currentImage }
        currentStep = step
        if let prepared, prepared.step == step {
            currentImage = prepared.image
        } else {
            currentImage = Self.url(for: step).flatMap { Self.shoulderPose($0) }
        }
        prepared = nil

        let steps = Step.allCases
        if let index = steps.firstIndex(of: step), index + 1 < steps.count {
            let following = steps[index + 1]
            if let url = Self.url(for: following) {
                Self.decodeQueue.async { [weak self] in
                    guard let image = Self.shoulderPose(url) else { return }
                    DispatchQueue.main.async { [weak self] in
                        guard let self, currentStep == step else { return }
                        prepared = (following, image)
                    }
                }
            }
        }
        return currentImage
    }

    private static func url(for step: Step) -> URL? {
        Bundle.module.url(forResource: step.rawValue, withExtension: "webp", subdirectory: "Assets/ShoulderGuide")
    }

    // These drawings have two baked-in paper tints. Key the paper on decode,
    // before caching, so the transparent edges work on both appearances.
    private nonisolated static func shoulderPose(_ url: URL) -> CGImage? {
        guard let image = ArtworkBitmap.load(url) else { return nil }
        let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let bitmap = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                     bytesPerRow: image.width * 4, space: space, bitmapInfo: format),
              let bytes = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { return image }
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bias = url.lastPathComponent == "cowFace.webp" ? 418 : 485
        for i in stride(from: 0, to: image.width * image.height * 4, by: 4) {
            let red = Int(bytes[i]), green = Int(bytes[i + 1]), blue = Int(bytes[i + 2])
            let alpha = max(0, min(255, 5 * red - 7 * green - blue + bias))
            bytes[i] = UInt8(red * alpha / 255)
            bytes[i + 1] = UInt8(green * alpha / 255)
            bytes[i + 2] = UInt8(blue * alpha / 255)
            bytes[i + 3] = UInt8(alpha)
        }
        return bitmap.makeImage()
    }

    #if DEBUG
    var hasPelvicPoses: Bool { attentive != nil && relaxed != nil }

    var hasAllPoses: Bool {
        openElbows?.width == 340 && openElbows?.height == 340 && Step.allCases.allSatisfy { step in
            guard let url = Self.url(for: step), let image = ArtworkBitmap.load(url) else { return false }
            return image.width == 340 && image.height == 340
        }
    }

    func hasDisplayed(_ step: ShoulderRelaxationTiming.Step) -> Bool {
        currentStep == step && currentImage != nil
    }
    #endif
}
