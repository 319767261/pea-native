import SwiftUI

/// 关于页最下面的那段话。彩虹逐字上色 + 圆体重字，配一张淡彩卡片，
/// 纯装饰，不参与任何业务逻辑。
struct DedicationCard: View {

    private let lines: [(text: String, size: CGFloat)] = [
        ("此软件致我亲爱的熊宝宝妈妈", 18),
        ("祝你天天开心，天天爆单，", 16),
        ("不要漏掉每一单哦！！！", 16)
    ]

    var body: some View {
        VStack(spacing: 9) {
            Image(systemName: "pawprint.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(
                    LinearGradient(
                        colors: PeaTheme.rainbow,
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .padding(.bottom, 1)

            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                rainbow(line.text, size: line.size)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: PeaTheme.cardRadius, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .background(
            RoundedRectangle(cornerRadius: PeaTheme.cardRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: PeaTheme.rainbow.map { $0.opacity(0.09) },
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: PeaTheme.cardRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: PeaTheme.rainbow.map { $0.opacity(0.45) },
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.2
                )
        )
    }

    /// 一个字一个颜色，按彩虹顺序往下排；同一个字一直是同一个颜色，
    /// 不做动画，省电也不晃眼。
    private func rainbow(_ text: String, size: CGFloat) -> Text {
        var result = Text("")
        for (index, character) in text.enumerated() {
            let color = PeaTheme.rainbow[index % PeaTheme.rainbow.count]
            result = result + Text(String(character)).foregroundColor(color)
        }
        return result.font(.system(size: size, weight: .heavy, design: .rounded))
    }
}
