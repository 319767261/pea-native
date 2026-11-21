import AppIntents
import Foundation

/// Shared between HEXMobile and HEXWidgets so Control Center, Lock Screen, and Action Button
/// controls can start or finish dictation in Hex.
@available(iOS 18.0, *)
nonisolated struct ToggleHexControlIntent: AppIntent {
    static let title: LocalizedStringResource = "用 Hex 听写"
    static let description = IntentDescription("开始或结束本机听写，并把文字复制到剪贴板。")
    @available(iOS 26.0, *)
    static let supportedModes: IntentModes = .foreground
    static let isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        await HexSystemCommandBus.shared.dispatch(.toggleDictation)
        return .result()
    }
}
