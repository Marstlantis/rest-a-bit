import SwiftUI
import RestABitCore

struct AirPodsSettingsButton: View {
    @Binding var enabled: Bool
    @Binding var minutes: Int
    let monitor: HeadphoneMotionMonitor
    @State private var settingsOpen = false

    var body: some View {
        let title = Copy.text("AirPods 活动提醒设置", "AirPods movement cue settings")
        Button {
            settingsOpen.toggle()
        } label: {
            Image(systemName: "airpodspro")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(enabled ? Color.accentColor : Color.primary)
                .frame(minWidth: 20)
        }
        .help(title)
        .accessibilityLabel(title)
        .accessibilityValue(enabled ? Copy.text("已开启", "On") : Copy.text("已关闭", "Off"))
        .popover(isPresented: $settingsOpen, arrowEdge: .bottom) {
            AirPodsMovementSettings(enabled: $enabled, minutes: $minutes, monitor: monitor)
        }
    }
}

struct AirPodsMovementSettings: View {
    @Binding var enabled: Bool
    @Binding var minutes: Int
    @ObservedObject var monitor: HeadphoneMotionMonitor
    @State private var showsCompatibility = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                let title = Copy.text("AirPods 活动提醒", "AirPods movement cue")
                let help = Copy.text("查看兼容耳机", "Show compatible headphones")
                Text(title)
                    .font(.body.weight(.medium))
                    .accessibilityHidden(true)
                Spacer(minLength: 4)
                Toggle(title, isOn: $enabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                Button {
                    showsCompatibility.toggle()
                } label: {
                    Image(systemName: showsCompatibility ? "info.circle.fill" : "info.circle")
                        .font(.system(size: 14))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .help(help)
                .accessibilityLabel(help)
                .accessibilityValue(showsCompatibility ? Copy.text("已展开", "Expanded") : Copy.text("已收起", "Collapsed"))
            }
            Stepper(value: $minutes, in: HeadphoneMovementReminder.minutesRange) {
                Text(Copy.text("少动 \(minutes) 分钟后提醒", "Remind after \(minutes) min"))
            }
            .font(.subheadline)
            Text(movementDescription)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if showsCompatibility {
                Divider()
                compatibility
            }
            if enabled {
                Divider()
                if monitor.status != .suspended || monitor.testInterruption != .paused {
                    statusSection
                }
                if let interruption = monitor.testInterruption {
                    Label(interruption.message, systemImage: "info.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(width: 328, alignment: .leading)
    }

    private var movementDescription: String {
        let description = Copy.text("佩戴已验证的耳机，长时间少动时狐狸会提醒你。阅读时，明显转头也能让定时提醒继续计时。",
                                    "With verified headphones, the fox reminds you to move after a quiet stretch. Turning your head also keeps timed reminders running while you read.")
        if #available(macOS 15.0, *) {
            return description + "\n" + Copy.text("连续步行满 10 秒可重置站立计时，耳机回报后可能再等 3 秒确认。",
                                                   "A 10-second walk resets the stand timer. Allow up to 3 more seconds for confirmation after detection.")
        }
        return description
    }

    @ViewBuilder
    private var statusSection: some View {
        if monitor.status == .ready {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Label {
                        Text(monitor.status.message)
                            .font(.subheadline.weight(.semibold))
                    } icon: {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                    Spacer(minLength: 4)
                    if !monitor.isTestingCue {
                        Text(Copy.text("约 1 分钟", "About 1 min"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button(Copy.text("试试提醒", "Try the cue")) { monitor.startCueTest() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityHint(Copy.text("保持佩戴，头部连续少动 1 分钟后会提示一次。",
                                                         "Keep wearing your headphones for one quiet minute to see a cue."))
                    }
                }
                Text(monitor.walkingStatus.message)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                if let reset = monitor.lastWalkReset, monitor.walkingStatus != .disabled {
                    let time = reset.formatted(date: .omitted, time: .standard)
                    Text(Copy.text("上次步行重置站立提醒 · \(time)", "Stand timer reset after walking · \(time)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(Copy.text("运动数据仅在本机处理。", "Motion is processed on this Mac."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if monitor.isTestingCue {
                    HStack(alignment: .top, spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityHidden(true)
                        Text(Copy.text("测试中。保持佩戴，头部连续少动 1 分钟后会提示一次。",
                                       "Testing. Keep wearing your headphones for one quiet minute to see a cue."))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 2)
                }
            }
        } else {
            Text(monitor.status.message)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            if monitor.status == .needsVerification {
                Button(Copy.text("验证佩戴", "Verify wearing detection")) { monitor.verifyWear() }
            }
            if monitor.status == .waiting || monitor.status == .needsVerification {
                Link(Copy.text("自动入耳检测设置", "Automatic Ear Detection"),
                     destination: URL(string: Copy.text("https://support.apple.com/zh-cn/108764",
                                                        "https://support.apple.com/en-us/108764"))!)
                    .font(.caption)
            }
        }
    }

    private var compatibility: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Copy.text("可尝试的耳机", "Headphones to try"))
                .font(.subheadline.weight(.semibold))
            Text(Copy.text("AirPods 第 3、4、5 代（各版本）\nAirPods Pro 第 1、2、3 代\nAirPods Max 第 1、2 代",
                           "AirPods 3, 4, and 5 (all variants)\nAirPods Pro 1, 2, and 3\nAirPods Max 1 and 2"))
            Text(Copy.text("Beats Fit Pro、Powerbeats Fit、Powerbeats Pro 2",
                           "Beats Fit Pro, Powerbeats Fit, Powerbeats Pro 2"))
            Text(Copy.text("选作 Mac 的声音输出，开启自动入耳或头部检测，并完成一次佩戴验证。以后戴上会自动恢复监测。",
                           "Select them as your Mac’s sound output, enable automatic ear or head detection, and verify once. Monitoring resumes when you wear them again."))
                .foregroundStyle(.secondary)
        }
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private extension WalkingStatus {
    var message: String {
        switch self {
        case .disabled: Copy.text("站立提醒已关闭", "Stand reminders are off")
        case .unavailable: Copy.text("当前系统或设备不支持步行识别", "Walking detection is unavailable on this system or device")
        case .permission: Copy.text("步行识别需要运动权限", "Walking detection needs motion access")
        case .waitingForHeadphones: Copy.text("步行识别正在等待兼容耳机", "Waiting for headphones that support walking detection")
        case .waitingForData: Copy.text("正在等待耳机返回活动类型", "Waiting for headphone activity data")
        case .listening: Copy.text("步行识别已就绪", "Walking detection ready")
        case .uncertain: Copy.text("步行信号较弱，等待确认", "Waiting for a clearer walking signal")
        case .walking: Copy.text("检测到步行，正在确认时长", "Walking detected, checking duration")
        case .confirmed: Copy.text("已确认本次步行", "Walk confirmed")
        case .retrying: Copy.text("步行识别中断，正在重试", "Walking detection interrupted. Retrying…")
        }
    }
}

private extension HeadphoneMotionMonitor.TestInterruption {
    var message: String {
        switch self {
        case .paused: Copy.text("测试已中断，监测暂停了。就绪后可以再试。",
                                 "The test ended when monitoring paused. Try again when your headphones are ready.")
        case .signalLost: Copy.text("测试已中断，耳机运动信号断开了。重新戴好后可以再试。",
                                     "The test ended when the motion signal was lost. Try again once your headphones reconnect.")
        case .outputChanged: Copy.text("测试已中断，Mac 的声音输出已切换。切回耳机后可以再试。",
                                        "The test ended because your Mac switched sound outputs. Switch back to your headphones to try again.")
        case .permissionLost: Copy.text("测试已中断，运动数据权限不可用。",
                                         "The test ended because motion access is unavailable.")
        }
    }
}

extension HeadphoneMotionMonitor {
    var statusLine: String {
        let state: String = switch status {
        case .off: Copy.text("已关闭", "Off")
        case .suspended: Copy.text("已暂停", "Paused")
        case .waiting: Copy.text("等待连接", "Waiting for headphones")
        case .permission: Copy.text("等待授权", "Awaiting permission")
        case .denied: Copy.text("需要运动权限", "Motion access required")
        case .needsVerification: Copy.text("待验证佩戴", "Verify wearing detection")
        case .remove, .putBack: Copy.text("验证中", "Verifying")
        case .ready: isTestingCue ? Copy.text("测试中", "Testing") : Copy.text("监测中", "Monitoring")
        }
        return Copy.text("AirPods 活动提醒 · \(state)", "AirPods movement · \(state)")
    }
}

private extension HeadphoneMotionMonitor.Status {
    var message: String {
        switch self {
        case .off: Copy.text("已关闭", "Off")
        case .suspended: Copy.text("已暂停监测。", "Monitoring is paused.")
        case .waiting: Copy.text("请戴上兼容耳机，并选作 Mac 的声音输出。",
                                 "Wear compatible headphones and select them as your Mac’s sound output.")
        case .permission: Copy.text("请允许 macOS 访问耳机运动数据。", "Allow macOS to access headphone motion.")
        case .denied: Copy.text("运动权限未开放，可在系统设置的「隐私与安全性」中更改。",
                                "Motion access is off. You can change it in Privacy & Security.")
        case .needsVerification: Copy.text("这副耳机只需验证一次，之后会自动识别。", "Verify these headphones once so monitoring can resume automatically.")
        case .remove: Copy.text("请取下耳机。先放在桌面，等提示后再戴上。",
                                "Take your headphones off and set them on the desk. Wait for the next instruction.")
        case .putBack: Copy.text("已检测到摘下。请重新戴上耳机。", "Removal detected. Put your headphones back on.")
        case .ready: Copy.text("耳机已就绪", "Headphones ready")
        }
    }
}
