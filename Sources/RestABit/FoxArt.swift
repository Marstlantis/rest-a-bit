import AppKit

enum FoxPose: String, CaseIterable {
    case peek, run, gather, brake, look
    case stand, lookBack, step, stretch, land
    case blinkOpen, blinkHalf, blinkClosed, blinkCrouch, blinkAir, blinkLand
    case frontLeft, frontGather, frontRight, frontStand
    case rearLeft, rearGather, rearRight, rearStand, rearTurnStart, rearTurnMiddle, rearLook
    case drinkLower, drinkSip, drinkSwallow

    var substitute: FoxPose? {
        switch self {
        case .stand, .lookBack: .look
        case .step: .gather
        case .stretch, .land: .brake
        case .blinkOpen, .blinkHalf, .blinkClosed, .blinkCrouch, .blinkAir, .blinkLand: .look
        case .frontLeft, .frontRight, .rearLeft, .rearRight: .blinkAir
        case .frontGather, .rearGather: .blinkCrouch
        case .frontStand, .rearStand: .blinkOpen
        case .rearTurnStart: .rearStand
        case .rearTurnMiddle: .lookBack
        case .rearLook: .frontStand
        case .drinkLower, .drinkSip, .drinkSwallow: .stretch
        default: nil
        }
    }
}

@MainActor
final class FoxArt {
    private var sources: [FoxPose: URL]

    init?() {
        var sources: [FoxPose: URL] = [:]
        for pose in FoxPose.allCases {
            if let url = Bundle.module.url(forResource: pose.rawValue, withExtension: "webp", subdirectory: "Assets") {
                sources[pose] = url
            } else if pose.substitute == nil {
                return nil
            }
        }
        self.sources = sources
    }

    var hasBlinkSequence: Bool {
        [FoxPose.blinkOpen, .blinkHalf, .blinkClosed, .blinkCrouch, .blinkAir, .blinkLand]
            .allSatisfy { sources[$0] != nil }
    }

    #if DEBUG
    var hasWaterPoses: Bool {
        [FoxPose.drinkLower, .drinkSip, .drinkSwallow].allSatisfy { sources[$0] != nil }
    }

    var hasDirectionalGaits: Bool {
        let frames: [FoxPose] = [.frontLeft, .frontGather, .frontRight, .frontStand,
                                 .rearLeft, .rearGather, .rearRight, .rearStand,
                                 .rearTurnStart, .rearTurnMiddle, .rearLook]
        return frames.allSatisfy { sources[$0] != nil }
    }
    #endif

    func frames(for poses: [FoxPose], maxPixelSize: Int?) -> [FoxPose: CGImage] {
        var frames: [FoxPose: CGImage] = [:]
        for pose in Set(poses) {
            frames[pose] = frame(for: pose, maxPixelSize: maxPixelSize)
        }
        return frames
    }

    func progressFrame(for pose: FoxPose, maxPixelSize: Int) -> CGImage? {
        if let url = Bundle.module.url(forResource: pose.rawValue, withExtension: "webp",
                                       subdirectory: "Assets/ProgressFox"),
           let drawing = ArtworkBitmap.load(url, maxPixelSize: maxPixelSize) {
            return drawing
        }
        return frame(for: pose, maxPixelSize: maxPixelSize)
    }

    func frame(for pose: FoxPose, maxPixelSize: Int?) -> CGImage? {
        if let url = sources[pose] {
            if let image = ArtworkBitmap.load(url, maxPixelSize: maxPixelSize) {
                return image
            }
            sources[pose] = nil
        }
        return pose.substitute.flatMap { frame(for: $0, maxPixelSize: maxPixelSize) }
    }
}
