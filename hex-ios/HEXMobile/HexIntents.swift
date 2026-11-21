import AppIntents
import Foundation

/// Action Button, Back Tap, Siri, and Shortcuts entry point.
/// Conforms to `AudioRecordingIntent` + `LiveActivityIntent` so iOS permits
/// starting or stopping background microphone dictation with a Live Activity.
nonisolated struct DictateWithHexIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "用 Hex 听写"
    static let description = IntentDescription(
        "第一次按下开始录音，再按一次在本地转写并复制到剪贴板。"
    )

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let output = await HexSystemCommandBus.shared.dispatch(.toggleDictation) ?? ""
        return .result(value: output)
    }
}

nonisolated struct WarmHexKeyboardIntent: AppIntent {
    static let title: LocalizedStringResource = "Hex 键盘保温"
    static let description = IntentDescription(
        "让 Hex 保持麦克风预热，键盘听写时不用来回切 App。"
    )
    @available(iOS 26.0, *)
    static let supportedModes: IntentModes = .foreground

    init() {}

    func perform() async throws -> some IntentResult {
        await HexSystemCommandBus.shared.dispatch(.warmSession)
        return .result()
    }
}

nonisolated struct HexShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: DictateWithHexIntent(),
            phrases: [
                "用 \(.applicationName) 听写",
                "在 \(.applicationName) 里开始听写",
            ],
            shortTitle: "开始听写",
            systemImageName: "mic.fill"
        )
        AppShortcut(
            intent: WarmHexKeyboardIntent(),
            phrases: [
                "\(.applicationName) 键盘保温",
                "开始 \(.applicationName) 会话",
            ],
            shortTitle: "键盘保温",
            systemImageName: "keyboard"
        )
    }
}
