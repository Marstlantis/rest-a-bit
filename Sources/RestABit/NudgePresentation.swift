import AppKit
import QuartzCore
import SwiftUI
import RestABitCore

@MainActor
final class NudgePresentation {
    static let level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
    let batch: ReminderBatch
    let screen: NSScreen
    let policy: NudgePolicy
    let frontmostPID: pid_t?
    private let card: NudgePanel
    private let cardView: NSHostingView<NudgeCard>
    private let initialCardFrame: CGRect
    private let stage: NudgePanel?
    private let player: FoxPlayer?
    private let clip: FoxClip?
    private let landing: Landing?
    private let anchor: CGPoint?
    private let preferredArrow: ScreenEdge?

    init(batch: ReminderBatch, screen: NSScreen, cardFrame: CGRect, landing: Landing?, water: WaterScene?, art: FoxArt?,
         policy: NudgePolicy, style: EdgeMotion, motion: Bool, confirm: @escaping () -> Void, postpone: @escaping () -> Void) {
        self.batch = batch
        self.screen = screen
        self.policy = policy
        initialCardFrame = cardFrame
        self.landing = landing
        anchor = landing?.stop ?? water?.cueAnchor
        preferredArrow = landing?.origin.calloutSide ?? (water == nil ? nil : .top)
        frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        card = NudgePanel(contentRect: cardFrame, styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        configure(card, level: Self.level)
        card.hasShadow = true
        card.title = batch.main.name
        cardView = NSHostingView(rootView: NudgeCard(batch: batch, edge: landing?.callout.arrow ?? water?.callout.arrow,
                                                      canStartBreak: policy.offersBreak, confirm: confirm, deferBreak: postpone))
        cardView.sizingOptions = .intrinsicContentSize
        card.contentView = cardView
        if let frame = landing?.stage ?? water?.frame, let art {
            let stage = NudgePanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
            configure(stage, level: Self.level)
            stage.hasShadow = false
            stage.ignoresMouseEvents = true
            let player = FoxPlayer(frame: CGRect(origin: .zero, size: frame.size), art: art,
                                   backingScale: screen.backingScaleFactor)
            stage.contentView = water?.stage(containing: player) ?? player
            self.stage = stage
            self.player = player
            if let landing {
                clip = FoxClip.entrance(to: landing, kind: batch.main, motion: style)
            } else {
                clip = motion ? .water() : nil
                if !motion {
                    player.place(.drinkSip, at: WaterScene.foxStop)
                }
            }
        } else {
            stage = nil
            player = nil
            clip = nil
        }
    }

    var entranceDuration: Double { clip?.duration ?? 0 }
    private(set) var entranceAt: TimeInterval?

    func showEntrance() {
        entranceAt = ProcessInfo.processInfo.systemUptime
        guard let stage else { return }
        if let clip { player?.prepare(clip) }
        stage.orderFrontRegardless()
        if let clip {
            DispatchQueue.main.async { [weak self, weak stage] in
                guard stage?.isVisible == true else { return }
                self?.player?.play(clip)
            }
        }
    }

    private var fittedCardBody: CGSize? {
        let size = cardView.fittingSize
        let insets = cardView.rootView.arrowInsets
        let body = CGSize(width: ceil(size.width - insets.width), height: ceil(size.height - insets.height))
        return body.width.isFinite && body.height.isFinite && body.width > 0 && body.height > 0 ? body : nil
    }

    private func placeCard() {
        let pointer = NSEvent.mouseLocation
        let compact = batch.main == .water
        cardView.rootView.bodyWidth = nil
        if let anchor, let preferredArrow,
           let placement = Landing.callout(near: anchor, in: screen.visibleFrame,
                                           pointer: pointer, preferred: preferredArrow, compact: compact,
                                           fittedBody: fittedCardBody) {
            if cardView.rootView.edge != placement.arrow {
                cardView.rootView.edge = placement.arrow
            }
            card.setFrame(placement.frame, display: false)
        } else {
            cardView.rootView.edge = nil
            let safe = screen.visibleFrame.insetBy(dx: 12, dy: 12)
            guard let naturalSize = fittedCardBody, !safe.isEmpty else { return }
            if naturalSize.width > safe.width { cardView.rootView.bodyWidth = floor(safe.width) }
            guard let size = fittedCardBody else { return }
            let x = max(safe.minX, min(initialCardFrame.midX - size.width / 2, safe.maxX - size.width))
            let y = max(safe.minY, min(initialCardFrame.midY - size.height / 2, safe.maxY - size.height))
            card.setFrame(CGRect(origin: CGPoint(x: x, y: y), size: size), display: false)
        }
    }

    func showCard(animated: Bool, showsBlink: Bool = false) {
        if showsBlink { cardView.rootView.showsBlink = true }
        if let landing, let stage {
            // Once the fox has arrived, the rest of the transparent window is empty.
            let stationary = CGRect(x: landing.stop.x - 92, y: landing.stop.y - 92, width: 184, height: 184)
                .intersection(screen.visibleFrame)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            stage.setFrame(stationary, display: false)
            player?.settle(at: CGPoint(x: landing.stop.x - stationary.minX, y: landing.stop.y - stationary.minY))
            CATransaction.commit()
        }
        placeCard()
        let origin = card.frame.origin
        let entranceOffset: CGPoint
        switch cardView.rootView.edge {
        case .left: entranceOffset = CGPoint(x: -4, y: 0)
        case .right: entranceOffset = CGPoint(x: 4, y: 0)
        case .top: entranceOffset = CGPoint(x: 0, y: 4)
        case .bottom: entranceOffset = CGPoint(x: 0, y: -4)
        case nil: entranceOffset = .zero
        }
        if animated {
            card.setFrameOrigin(CGPoint(x: origin.x + entranceOffset.x, y: origin.y + entranceOffset.y))
        }
        card.alphaValue = animated ? 0 : 1
        card.orderFrontRegardless()
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.16
                card.animator().setFrameOrigin(origin)
                card.animator().alphaValue = 1
            }
        }
        NSAccessibility.post(element: card.contentView ?? card, notification: .announcementRequested,
                             userInfo: [.announcement: cardView.rootView.title,
                                        .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    func refreshCopy() {
        card.title = batch.main.name
        cardView.rootView.chinese = Copy.chinese
        if card.isVisible { placeCard() }
    }

    func close() {
        card.close()
        stage?.close()
        player?.clear()
        card.contentView = nil
        stage?.contentView = nil
    }

    #if DEBUG
    func clickWaterCard(onButton: Bool) -> Bool {
        guard batch.main == .water, card.isVisible else { return false }
        let bounds = cardView.bounds
        let point = CGPoint(x: onButton ? bounds.maxX - 34 : bounds.minX + 56, y: bounds.midY)
        return ProbeCapture.click(cardView.convert(point, to: nil), in: card)
    }

    var cardTitle: String { cardView.rootView.title }
    var stageFrame: CGRect? { landing?.stage ?? stage?.frame }
    var usesCompactStage: Bool {
        guard let stage else { return false }
        return stage.frame.width <= 184 && stage.frame.height <= 184
    }

    var waterSceneIsCentered: Bool {
        guard batch.main == .water, let stage, stage.ignoresMouseEvents else { return false }
        let viewport = screen.visibleFrame
        return abs(stage.frame.midX - viewport.midX) <= 1 &&
            abs(stage.frame.midY - viewport.midY) <= 1 && clip?.poses.last?.frame == .drinkSip
    }
    var cardFrame: CGRect { card.frame }

    var cardFitsLocalizedContent: Bool {
        let size = cardView.fittingSize
        return size.width > 0 && size.height > 0 &&
            card.frame.width + 1 >= size.width && card.frame.height + 1 >= size.height
    }

    var arrivesAtCenter: Bool {
        guard let stage, stage.ignoresMouseEvents, let point = player?.settledPosition else { return false }
        let actual = CGPoint(x: stage.frame.minX + point.x, y: stage.frame.minY + point.y)
        let visible = screen.visibleFrame
        return abs(actual.x - visible.midX) <= 1 && abs(actual.y - visible.midY) <= 1
            && !card.frame.contains(actual)
    }

    var keepsForwardHeading: Bool {
        guard let landing, let clip else { return false }
        let dx = landing.stop.x - landing.entry.x
        let dy = landing.stop.y - landing.entry.y
        func forward(_ point: FoxClip.Point) -> CGFloat {
            let x = clip.mirrored ? landing.stage.width - point.position.x : point.position.x
            return x * dx + point.position.y * dy
        }
        let positions = clip.points.map(forward)
        let neverReverses = zip(positions, positions.dropFirst()).allSatisfy { $1 >= $0 - 0.001 }
        switch landing.origin {
        case .top: return neverReverses && clip.poses.last?.frame == .frontStand
        case .bottom:
            return neverReverses && clip.poses.contains { $0.frame == .rearStand }
                && clip.poses.last?.frame == .rearLook
        default: return neverReverses
        }
    }

    var slowsBeforeArrival: Bool {
        guard let clip, let arrival = clip.arrivalTime else { return false }
        guard let before = clip.points.last(where: { $0.time <= arrival - 0.24 })?.position,
              let nearer = clip.points.last(where: { $0.time <= arrival - 0.12 })?.position,
              let final = clip.points.last?.position else { return false }
        return hypot(final.x - nearer.x, final.y - nearer.y)
            < hypot(nearer.x - before.x, nearer.y - before.y)
    }

    func captureFox(to file: URL) -> Bool {
        guard let stage, let view = stage.contentView else { return false }
        let canvas = landing?.stage.offsetBy(dx: -stage.frame.minX, dy: -stage.frame.minY)
        return ProbeCapture.stage(view, in: canvas, to: file)
    }

    func captureCard(to file: URL) -> Bool {
        card.isVisible && ProbeCapture.view(cardView, to: file)
    }
    #endif

    func retreat(finished: @escaping () -> Void) {
        card.orderOut(nil)
        guard let stage else { close(); finished(); return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.20
            stage.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            DispatchQueue.main.async {
                self?.close()
                finished()
            }
        })
    }

}
