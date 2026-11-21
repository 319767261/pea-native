import AVFAudio
import Observation
import SwiftUI
import UIKit

/// Live keyboard setup state, read from the system and the App Group.
@MainActor
@Observable
final class KeyboardSetupMonitor {
    static let keyboardBundleID = "com.kitlangton.hex.mobile.keyboard"

    private let bridge: KeyboardBridge

    /// nil when iOS doesn't say which keyboards are enabled.
    private(set) var keyboardAdded: Bool?
    private(set) var fullAccessOn = false
    private(set) var microphone = AVAudioApplication.shared.recordPermission

    init(bridge: KeyboardBridge = KeyboardBridge()) {
        self.bridge = bridge
        refresh()
    }

    var keyboardReady: Bool {
        keyboardAdded == true && fullAccessOn
    }

    func refresh() {
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "--snap-state"), idx + 1 < args.count {
            let snapScene = args[idx + 1]
            if snapScene == "setup" {
                keyboardAdded = true
                fullAccessOn = false
                microphone = .granted
            } else {
                keyboardAdded = true
                fullAccessOn = true
                microphone = .granted
            }
            return
        }

        fullAccessOn = bridge.fullAccessSeenAt != nil
        if let keyboards = UserDefaults.standard.stringArray(forKey: "AppleKeyboards") {
            keyboardAdded = keyboards.contains(Self.keyboardBundleID) || fullAccessOn
        } else {
            keyboardAdded = fullAccessOn ? true : nil
        }
        microphone = AVAudioApplication.shared.recordPermission
    }

    func requestMicrophone() {
        AVAudioApplication.requestRecordPermission { _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
    }
}

struct KeyboardSetupCard: View {
    @Environment(\.openURL) private var openURL
    @Bindable var dictation: DictationController
    let monitor: KeyboardSetupMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("键盘设置")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(HexTheme.textBase)

            VStack(spacing: 0) {
                row(
                    title: "Hex 键盘",
                    status: keyboardStatus,
                    done: monitor.keyboardAdded == true
                )
                divider
                row(
                    title: "允许完全访问",
                    status: monitor.fullAccessOn ? "On" : "关闭",
                    done: monitor.fullAccessOn
                )
                divider
                row(
                    title: "麦克风",
                    status: microphoneStatus,
                    done: monitor.microphone == .granted
                ) {
                    if monitor.microphone == .undetermined {
                        smallButton("允许") { monitor.requestMicrophone() }
                    }
                }
                divider
                row(
                    title: "语音模型",
                    status: modelStatus,
                    done: dictation.isModelReady
                )
            }

            if !monitor.keyboardReady || monitor.microphone == .denied {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 13, weight: .medium))
                        Text("打开设置")
                            .font(.system(size: 15, weight: .medium))
                    }
                    .foregroundStyle(HexTheme.textBase)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(Color.white.opacity(0.09), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(HexTheme.bgBase, in: RoundedRectangle(cornerRadius: HexTheme.cardRadius, style: .continuous))
    }

    private var keyboardStatus: String {
        switch monitor.keyboardAdded {
        case true?: "已添加"
        case false?: "未添加"
        case nil: "未验证"
        }
    }

    private var microphoneStatus: String {
        switch monitor.microphone {
        case .granted: "已允许"
        case .denied: "关闭"
        default: "需要"
        }
    }

    private var modelStatus: String {
        if dictation.isModelReady {
            return dictation.engineName
        }
        switch dictation.phase {
        case .preparingModel:
            return "\(Int(dictation.modelPreparation.fractionCompleted * 100))%"
        case .failed:
            return "失败"
        default:
            return "准备中"
        }
    }

    private func row(title: String, status: String, done: Bool) -> some View {
        row(title: title, status: status, done: done) { EmptyView() }
    }

    private func row<Trailing: View>(
        title: String,
        status: String,
        done: Bool,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(done ? HexTheme.success : HexTheme.textFaint)

            Text(title)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(HexTheme.textBase)

            Spacer(minLength: 8)

            Text(status)
                .font(.system(size: 13))
                .foregroundStyle(HexTheme.textMuted)
                .lineLimit(1)

            trailing()
        }
        .padding(.vertical, 9)
    }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(HexTheme.textBase)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Color.white.opacity(0.09), in: Capsule())
            .buttonStyle(.plain)
    }

    private var divider: some View {
        Rectangle()
            .fill(HexTheme.borderWeak)
            .frame(height: 0.5)
    }
}
