import SwiftUI

/// Unfinished features, off until turned on here. They live in the App Group so the
/// keyboard reads them too.
struct ExperimentsCard: View {
    @State private var fullKeyboard = FullKeyboardSettings().isEnabled
    @State private var appleIntelligenceCleanup = AppleIntelligenceCleanupSettings().isEnabled
    @State private var customVocabulary = CustomVocabularySettings().isEnabled
    @State private var cleanupAvailability = AppleIntelligenceCleanupAvailability.current

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("实验功能")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(HexTheme.textMuted)
                .padding(.leading, 16)

            Toggle(isOn: $fullKeyboard) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("全键盘")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(HexTheme.textBase)
                    Text("用 Hex 打字，Hex 键直接听写")
                        .font(.system(size: 12))
                        .foregroundStyle(HexTheme.textMuted)
                }
            }
            .tint(HexTheme.success)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                HexTheme.bgBase,
                in: RoundedRectangle(cornerRadius: HexTheme.cardRadius, style: .continuous)
            )
            .onChange(of: fullKeyboard) { _, enabled in
                FullKeyboardSettings().isEnabled = enabled
            }

            Toggle(isOn: $appleIntelligenceCleanup) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("用 Apple 智能整理")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(HexTheme.textBase)
                    Text("在设备上修正听错的词与口述纠错")
                        .font(.system(size: 12))
                        .foregroundStyle(HexTheme.textMuted)
                    if let reason = cleanupAvailability.reason {
                        Text(reason)
                            .font(.system(size: 12))
                            .foregroundStyle(HexTheme.textMuted)
                    }
                }
            }
            .tint(HexTheme.success)
            .disabled(!cleanupAvailability.isAvailable)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                HexTheme.bgBase,
                in: RoundedRectangle(cornerRadius: HexTheme.cardRadius, style: .continuous)
            )
            .onChange(of: appleIntelligenceCleanup) { _, enabled in
                AppleIntelligenceCleanupSettings().isEnabled = enabled
            }

            Toggle(isOn: $customVocabulary) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("自定义词表")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(HexTheme.textBase)
                    Text("让名字和术语按你的写法出现")
                        .font(.system(size: 12))
                        .foregroundStyle(HexTheme.textMuted)
                }
            }
            .tint(HexTheme.success)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                HexTheme.bgBase,
                in: RoundedRectangle(cornerRadius: HexTheme.cardRadius, style: .continuous)
            )
            .onChange(of: customVocabulary) { _, enabled in
                CustomVocabularySettings().isEnabled = enabled
            }

            if customVocabulary {
                CustomVocabularyEditor()
                    .padding(12)
                    .background(
                        HexTheme.bgBase,
                        in: RoundedRectangle(
                            cornerRadius: HexTheme.cardRadius,
                            style: .continuous
                        )
                    )
            }
        }
        .onAppear {
            fullKeyboard = FullKeyboardSettings().isEnabled
            appleIntelligenceCleanup = AppleIntelligenceCleanupSettings().isEnabled
            customVocabulary = CustomVocabularySettings().isEnabled
            cleanupAvailability = AppleIntelligenceCleanupAvailability.current
        }
    }
}
