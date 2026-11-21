import AppIntents
import SwiftUI
import WidgetKit

@available(iOS 18.0, *)
struct HexDictationControl: ControlWidget {
    static let kind = "com.kitlangton.hex.mobile.control.dictate"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: ToggleHexControlIntent()) {
                Label("开始听写", systemImage: "mic.fill")
                Text("Hex")
            }
        }
        .displayName("用 Hex 听写")
        .description("开始或结束本机听写，并把文字复制到剪贴板。")
    }
}
