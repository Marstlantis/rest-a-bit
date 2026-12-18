#if DEBUG
import AppKit
import OSLog
import SwiftUI
import RestABitCore

@MainActor
extension AppDelegate {
    private func verifyEdgePriority(screen: NSScreen, pointer: CGPoint) -> Bool {
        let original = schedule
        let originalEdge = previousEdge
        let originalMotion = previousEdgeMotion
        let originalRandom = random
        defer {
            dismissNudge(animated: false)
            schedule = original
            previousEdge = originalEdge
            previousEdgeMotion = originalMotion
            random = originalRandom
        }

        let rule = ReminderRule(minutes: 1)
        schedule = ReminderSchedule(rules: [.look: rule, .blink: rule])
        let time = now
        schedule.advance(to: time - 300, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time - 241, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time - 5, idle: 235, excluded: false, resting: false)
        schedule.advance(to: time - 1, idle: 0, excluded: false, resting: false)
        schedule.advance(to: time, idle: 0, excluded: false, resting: false)
        guard let batch = schedule.due(now: time),
              show(batch: batch, forcedEdge: .left, preferredScreen: screen, samplePointer: pointer)
        else { return false }
        guard let first = nudge else { return false }
        if first.entranceDuration > 0 {
            guard schedule.timeLeft(for: .blink, now: now) == 0 else { return false }
            dismissNudge(animated: false)
            guard schedule.timeLeft(for: .blink, now: now) == 0,
                  show(batch: batch, forcedEdge: .left, preferredScreen: screen, samplePointer: pointer),
                  let second = nudge else { return false }
            reveal(second)
        }
        return nudge?.batch == ReminderBatch(main: .look) && blink == nil &&
            schedule.timeLeft(for: .blink, now: now) == 60 &&
            nudge?.cardTitle.contains(Copy.text("眨两哈眼", "blink twice")) == false
    }

    func captureAnimations(on screen: NSScreen, in output: URL, keepFrames: Bool,
                                   frontmost: () -> Bool) async -> [String] {
        var lines: [String] = []
        let safe = screen.visibleFrame
        let pointer = CGPoint(x: safe.midX, y: safe.midY)

        func sampleFrames(_ prefix: String, count: Int, capture: (URL) -> Bool) async
            -> (count: Int, complete: Bool, retainedFocus: Bool) {
            let start = now
            let indices = ProbeCapture.frameIndices(count: count, keepAll: keepFrames)
            var captured = 0
            var focused = frontmost()
            for index in 0..<count {
                let delay = start + Double(index) / 30 - now
                if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
                focused = focused && frontmost() && NSApp.keyWindow == nil && rest == nil
                if indices.contains(index) {
                    let name = String(format: "%@-%03d.png", prefix, index)
                    if capture(output.appendingPathComponent(name)) { captured += 1 }
                }
            }
            return (captured, captured == indices.count, focused)
        }

        func saveLayout(_ nudge: NudgePresentation, named name: String) {
            guard let stage = nudge.stageFrame else { return }
            let frame = nudge.cardFrame
            let values = [
                safe.width, safe.height, stage.minX - safe.minX, safe.maxY - stage.maxY, stage.width, stage.height,
                frame.minX - safe.minX, safe.maxY - frame.maxY, frame.width, frame.height
            ]
            let metadata = values.map { String(Int($0.rounded())) }.joined(separator: " ")
                + " " + String(format: "%.3f", nudge.entranceDuration) + "\n"
            do {
                try metadata.write(to: output.appendingPathComponent("layout-\(name).txt"), atomically: true, encoding: .utf8)
            } catch {
                lines.append("Failed to write layout for \(name)")
            }
        }

        let edgeStyles: [EntranceOrigin: EdgeMotion] = [
            .left: .dash, .right: .hop, .bottom: .hop, .top: .peek,
            .topLeft: .hop, .topRight: .peek, .bottomLeft: .dash, .bottomRight: .hop
        ]
        for edge in EntranceOrigin.allCases {
            preferences.edgeMotion = edgeStyles[edge] ?? .dash
            guard show(batch: ReminderBatch(main: .look), forcedEdge: edge,
                       mode: .demo, preferredScreen: screen, samplePointer: pointer), let sample = nudge else {
                lines.append("\(edge.rawValue): failed to show")
                continue
            }
            let frameCount = Int(ceil((sample.entranceDuration + 0.22) * 30))
            let frames = await sampleFrames(edge.rawValue, count: frameCount, capture: sample.captureFox)
            let card = sample.captureCard(to: output.appendingPathComponent("card-\(edge.rawValue).png"))
            lines.append("\(edge.rawValue): captured \(frames.count) stage frames and card=\(card), kept editor frontmost=\(frames.retainedFocus)")
            lines.append("\(edge.rawValue): arrived at the center and kept animation click-through: \(sample.arrivesAtCenter && sample.usesCompactStage && frames.complete)")
            lines.append("\(edge.rawValue): slows down before stopping: \(sample.slowsBeforeArrival)")
            lines.append("\(edge.rawValue): keeps forward heading: \(sample.keepsForwardHeading)")
            lines.append("\(edge.rawValue): cue fits its own content: \(card && sample.cardFrame.width < 215 && sample.cardFitsLocalizedContent)")
            saveLayout(sample, named: edge.rawValue)
            dismissNudge(animated: false)
            try? await Task.sleep(for: .milliseconds(120))
        }
        preferences.edgeMotion = .rotate
        let originalLanguage = preferences.language
        preferences.language = .english
        let combined = ReminderBatch(main: .stand, included: [.stand, .look])
        if show(batch: combined, forcedEdge: .right, mode: .demo, preferredScreen: screen, samplePointer: pointer),
           let sample = nudge {
            try? await Task.sleep(for: .seconds(sample.entranceDuration + 0.25))
            let captured = sample.captureCard(to: output.appendingPathComponent("card-combined-english.png"))
            lines.append("Combined English cue fits beside the fox: \(captured && sample.arrivesAtCenter && sample.cardFitsLocalizedContent)")
            dismissNudge(animated: false)
        }
        for kind in [Reminder.stand, .water] {
            let batch = kind == .stand ? combined : ReminderBatch(main: .water)
            guard let frame = Landing.fallback(in: safe, pointer: pointer, compact: kind == .water) else { continue }
            let fallback = NudgePresentation(batch: batch, screen: screen, cardFrame: frame, landing: nil,
                                             water: nil, art: nil, policy: NudgePolicy(batch.main, mode: .scheduled),
                                             style: .dash, motion: false, confirm: {}, postpone: {})
            fallback.showCard(animated: false)
            let captured = fallback.captureCard(to: output.appendingPathComponent("fallback-\(kind.rawValue).png"))
            lines.append("English \(kind.rawValue) fallback fits: \(captured && fallback.cardFitsLocalizedContent && safe.contains(fallback.cardFrame))")
            fallback.close()
        }
        preferences.language = originalLanguage
        lines.append("Scheduled edge reminder skips overlapping blink: \(verifyEdgePriority(screen: screen, pointer: pointer))")
        preferences.language = .english
        if show(batch: ReminderBatch(main: .water), origin: .preview, preferredScreen: screen, samplePointer: pointer),
           let scene = nudge {
            let frames = await sampleFrames("water", count: 63, capture: scene.captureFox)
            let card = scene.captureCard(to: output.appendingPathComponent("card-water.png"))
            let verified = art?.hasWaterPoses == true && scene.waterSceneIsCentered
                && frames.retainedFocus && frames.complete && card
            lines.append("Water scene is centered and leaves focus on the editor: \(verified)")
            lines.append("Water cue fits its complete English text: \(card && scene.cardFitsLocalizedContent)")
            saveLayout(scene, named: "water")
            preferences.language = .chinese
            try? await Task.sleep(for: .milliseconds(180))
            let localized = scene.cardTitle.contains("喝水") && scene.cardFitsLocalizedContent
                && scene.captureCard(to: output.appendingPathComponent("card-water-chinese.png"))
            let tappedLabel = scene.clickWaterCard(onButton: false)
            try? await Task.sleep(for: .milliseconds(150))
            let tappedButton = nudge === scene && scene.clickWaterCard(onButton: true)
            try? await Task.sleep(for: .milliseconds(320))
            let confirmed = localized && tappedLabel && tappedButton && nudge == nil && rest == nil && frontmost()
            lines.append("Water confirmation works after switching to Chinese and only the button dismisses: \(confirmed)")
            dismissNudge(animated: false)
        } else {
            lines.append("Water scene did not open")
        }
        preferences.language = originalLanguage
        preferences.blinkMotion = .hop
        if show(batch: ReminderBatch(main: .blink), origin: .preview, preferredScreen: screen), let sample = blink {
            let centered = abs(sample.windowFrame.midX - safe.midX) <= 1 &&
                abs(sample.windowFrame.midY - safe.midY) <= 1
            lines.append("Blink stage is centered and click-through: \(centered && sample.passesPointerThrough)")
            let start = now
            let frames = await sampleFrames("blink", count: 100, capture: sample.capture)
            lines.append("Blink captured \(frames.count) frames and kept editor frontmost: \(frames.retainedFocus && frames.complete)")
            let closeLimit = start + Reminder.blink.presentationSeconds + 0.5
            while sample.isVisible && now < closeLimit { try? await Task.sleep(for: .milliseconds(40)) }
            lines.append("Blink closed on its own: \(!sample.isVisible)")
        } else {
            lines.append("Blink did not open")
        }

        let staticBlink = BlinkPresentation(screen: screen, art: art, motion: false, cue: .blink(.hop), preview: true)
        staticBlink.show()
        try? await Task.sleep(for: .milliseconds(180))
        let staticCapture = staticBlink.capture(to: output.appendingPathComponent("blink-static.png"))
        staticBlink.close()
        lines.append("Reduced-motion blink rendered: \(staticCapture)")

        for style in [BlinkMotion.rise, .sway] {
            let sample = BlinkPresentation(screen: screen, art: art, motion: true, cue: .blink(style), preview: true)
            sample.show()
            let frames = await sampleFrames("blink-" + style.rawValue, count: 100, capture: sample.capture)
            sample.close()
            lines.append("Blink style \(style.rawValue) rendered: \(frames.complete && frames.retainedFocus)")
        }
        preferences.blinkMotion = .rotate
        return lines
    }
}
#endif
