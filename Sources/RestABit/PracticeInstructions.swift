import Foundation
import RestABitCore

extension PelvicPracticeTiming.Cue {
    var title: String {
        switch phase {
        case .prepare: Copy.text("坐稳，准备哈", "Sit comfortably")
        case .squeeze: Copy.text("轻轻收缩", "Squeeze gently")
        case .release: Copy.text("完全放松", "Relax fully")
        case .finished: Copy.text("练完啦，歇哈嘛", "All done")
        }
    }

    var roundLabel: String {
        let count = PelvicPracticeTiming.rounds
        switch phase {
        case .prepare: return Copy.text("准备中", "Get ready")
        case .finished: return Copy.text("已完成", "Complete")
        default: return Copy.text("第 \(round) / \(count) 轮", "Round \(round) of \(count)")
        }
    }

    var phaseDuration: TimeInterval {
        switch phase {
        case .prepare: PelvicPracticeTiming.prepareSeconds
        case .squeeze: PelvicPracticeTiming.squeezeSeconds
        case .release: PelvicPracticeTiming.releaseSeconds
        case .finished: 0
        }
    }

    var announcement: String {
        guard phase != .finished else { return title }
        let length = Int(phaseDuration)
        return Copy.text("\(roundLabel)，\(title)，\(length) 秒", "\(roundLabel). \(title) for \(length) seconds.")
    }
}

extension ShoulderRelaxationTiming.Cue {
    var displayTitle: String {
        guard let sidePrompt else { return step.title }
        return Copy.text("\(step.title) · \(sidePrompt)", sidePrompt)
    }

    var status: String {
        let count = ShoulderRelaxationTiming.stepCount
        return Copy.text("第 \(number) / \(count) 步", "Move \(number) of \(count)")
    }

    var hint: String {
        step.detail + Copy.text("\n疼或晕就停。", "\nStop if it hurts or you feel dizzy.")
    }

    var nextLabel: String? {
        guard number < ShoulderRelaxationTiming.stepCount else { return nil }
        return switchesSideNext ? Copy.text("换一侧", "Switch sides") : Copy.text("下一步", "Next")
    }

    var sidePrompt: String? {
        switch step {
        case .sideBend:
            secondSide ? Copy.text("向右侧弯", "Tilt right") : Copy.text("向左侧弯", "Tilt left")
        case .cowFace:
            secondSide ? Copy.text("右臂在上", "Right arm on top") : Copy.text("左臂在上", "Left arm on top")
        default: nil
        }
    }

    var announcement: String {
        let action = sidePrompt.map { step.title + Copy.text("，", ", ") + $0 } ?? step.title
        let seconds = Int(ShoulderRelaxationTiming.stepSeconds)
        return Copy.text("第 \(number) 个动作，\(action)，\(seconds) 秒", "Move \(number), \(action), \(seconds) seconds.")
    }
}

extension ShoulderRelaxationTiming.Step {
    var title: String {
        switch self {
        case .warmup: Copy.text("脊柱热身", "Overhead warm-up")
        case .elbowCircles: Copy.text("手肘画圈", "Elbow circles")
        case .sideBend: Copy.text("颈部侧弯", "Side neck tilt")
        case .neckFlexion: Copy.text("颈部前屈", "Gentle chin dip")
        case .neckExtension: Copy.text("颈部后仰", "Gentle upward look")
        case .cowFace: Copy.text("简化牛面式", "Easy behind-the-back reach")
        case .elbowPulldown: Copy.text("动态夹肘", "Elbow pull-down")
        case .elbowOpenClose: Copy.text("手肘开合", "Elbows in and out")
        }
    }

    var detail: String {
        switch self {
        case .warmup:
            Copy.text("坐直，双臂从前方举到舒服的高度，再慢慢放下。",
                      "Sit tall. Raise your arms gently, then lower them.")
        case .elbowCircles:
            Copy.text("双手轻搭肩上。手肘慢慢画小圈，肩膀放松。",
                      "Hands on shoulders. Circle your elbows slowly.")
        case .sideBend:
            Copy.text("脸朝前，耳朵轻轻靠向一侧肩。手可轻搭头顶，别拉。",
                      "Tip one ear to your shoulder without pulling.")
        case .neckFlexion:
            Copy.text("肩膀放松，微收下巴向下看，再慢慢回正。",
                      "Gently dip your chin, then return to center.")
        case .neckExtension:
            Copy.text("视线稍往斜上方抬，下巴轻轻抬起，再回正。",
                      "Look slightly up, then return to center.")
        case .cowFace:
            Copy.text("一手从肩上绕到背后，另一手从腰后往上，量力而行。",
                      "Reach behind you, one hand up and one down.")
        case .elbowPulldown:
            Copy.text("从上方弯肘往下拉，手肘朝肋骨靠一点，再举回。",
                      "Draw elbows toward your ribs, then reach up.")
        case .elbowOpenClose:
            Copy.text("前臂朝上，手肘向前靠近，再慢慢向两侧打开。",
                      "Forearms up. Bring elbows together, then apart.")
        }
    }
}
