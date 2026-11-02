import SwiftUI
import PeaCore

/// 视觉语言与网页版一一对应：同一套豌豆绿、同一套层级。
/// iOS 27 的 Liquid Glass 由系统控件自动提供，这里只定义品牌色与圆角，
/// 不再手写毛玻璃（系统会用真实材质渲染导航栏、标签栏与弹窗）。
enum PeaTheme {

    // MARK: 品牌色（取自网页版 CSS 变量）

    static let primary = Color(red: 0.686, green: 0.839, blue: 0.416)      // #AFD66A
    static let primaryDark = Color(red: 0.549, green: 0.722, blue: 0.271)  // #8CB845
    static let primaryLight = Color(red: 0.776, green: 0.886, blue: 0.549) // #C6E28C
    static let primarySoft = Color(red: 0.929, green: 0.961, blue: 0.863)  // #EDF5DC

    static let background = Color(red: 0.961, green: 0.973, blue: 0.933)   // #f5f8ee
    static let ink = Color(red: 0.137, green: 0.169, blue: 0.118)          // #232b1e
    static let muted = Color(red: 0.459, green: 0.502, blue: 0.420)        // #75806b
    static let line = Color(red: 0.902, green: 0.925, blue: 0.851)         // #e6ecd9

    static let success = Color(red: 0.345, green: 0.659, blue: 0.235)      // #58a83c
    static let successSoft = Color(red: 0.906, green: 0.953, blue: 0.875)  // #e7f3df
    static let warning = Color(red: 0.851, green: 0.541, blue: 0.169)      // #d98a2b
    static let warningSoft = Color(red: 0.980, green: 0.941, blue: 0.875)  // #faf0df
    static let danger = Color(red: 0.804, green: 0.290, blue: 0.243)
    static let dangerSoft = Color(red: 0.988, green: 0.910, blue: 0.890)
    static let violet = Color(red: 0.545, green: 0.427, blue: 0.749)
    static let violetSoft = Color(red: 0.941, green: 0.925, blue: 0.976)

    /// 关于页祝福语用的彩虹色：红、橙、黄、绿、蓝、紫，按字循环。
    /// 黄拿得比纯黄深一点，白底上细笔画也能看清。
    static let rainbow: [Color] = [
        Color(red: 0.980, green: 0.302, blue: 0.420),  // #FA4D6B 红
        Color(red: 1.000, green: 0.553, blue: 0.239),  // #FF8D3D 橙
        Color(red: 0.933, green: 0.659, blue: 0.086),  // #EEA816 黄
        Color(red: 0.251, green: 0.749, blue: 0.443),  // #40BF71 绿
        Color(red: 0.227, green: 0.553, blue: 1.000),  // #3A8DFF 蓝
        Color(red: 0.608, green: 0.361, blue: 0.902)   // #9B5CE6 紫
    ]

    // MARK: 形状

    static let cardRadius: CGFloat = 16
    static let controlRadius: CGFloat = 12
    static let sheetRadius: CGFloat = 24

    /// 主按钮渐变，与网页版 `linear-gradient(180deg, #C6E28C, #AFD66A, #8CB845)` 一致
    static let primaryGradient = LinearGradient(
        colors: [primaryLight, primary, primaryDark],
        startPoint: .top,
        endPoint: .bottom
    )
}

extension Money {
    var colorText: String { formatted }
}

// MARK: - 常用组件

/// 卡片容器：白底、大圆角、细边，和网页版的 `.card` 视觉一致。
struct PeaCard<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: PeaTheme.cardRadius, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: PeaTheme.cardRadius, style: .continuous)
                    .strokeBorder(PeaTheme.line, lineWidth: 0.8)
            )
    }
}

/// 主行动按钮。iOS 27 下用系统的 glass 按钮风格保证质感一致，
/// 品牌色通过 tint 注入，而不是自己画渐变（自绘会和系统材质打架）。
struct PeaPrimaryButtonStyle: ButtonStyle {
    var fullWidth: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.vertical, 13)
            .padding(.horizontal, 20)
            .background(PeaTheme.primaryGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct PeaSecondaryButtonStyle: ButtonStyle {
    var fullWidth: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(PeaTheme.primaryDark)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.vertical, 11)
            .padding(.horizontal, 16)
            .background(PeaTheme.primarySoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(PeaTheme.line, lineWidth: 0.8)
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// 金额字号自适应，长数字不会撑破卡片
struct AmountText: View {
    var money: Money
    var size: CGFloat = 30
    var color: Color = PeaTheme.ink

    var body: some View {
        Text(money.formatted)
            .font(.system(size: size, weight: .bold, design: .rounded))
            .foregroundStyle(color)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .monospacedDigit()
    }
}

struct StatPill: View {
    var text: String
    var tint: Color = PeaTheme.muted

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(tint.opacity(0.1), in: Capsule())
    }
}
