import SwiftUI

/// 库存金额的入口图标：仓库 + 硬币。
///
/// 用矢量路径画，不引入位图资源：
/// 1. 任意尺寸都清晰，不依赖 @2x/@3x 三套图，也不会在缩放时发虚
/// 2. 线宽与颜色跟着主题走，换配色不用重新出图
/// 3. 硬币与仓库之间留一条缝（约 1.8 设计单位），不互相切边，
///    所以 `maskColor` 现在只作保险，正常不会真的盖到墙线
///
/// 画布固定 44×44，内容占横向 5.4–38.8、纵向 7.8–35.8。
/// 比例上仓库是主体（高约 25），硬币是配角（直径 10.8）——
/// 早先版本硬币直径 14.4、几乎和仓库同宽，看着像"房子被硬币压住"。
/// 44pt 里也放不下两枚带「¥」的硬币，缩到真机像素会糊成一团，所以只画一枚。
struct WarehouseCoinsIcon: View {

    /// 在 SF Symbol 名参数里代替图标名，避免与系统符号重名
    static let symbolName = "pea.warehouse-coins"

    var color: Color = PeaTheme.primaryDark
    var maskColor: Color = PeaTheme.primarySoft

    private let design: CGFloat = 44

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / design
            guard scale > 0 else { return }
            context.scaleBy(x: scale, y: scale)
            context.translateBy(
                x: (size.width / scale - design) / 2,
                y: (size.height / scale - design) / 2
            )

            let outline = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            let fine = StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round)

            context.stroke(warehouse, with: .color(color), style: outline)

            // 描一圈底色再描线，万一硬币贴到墙线会把它断开，而不是穿过去
            let rim = Path(ellipseIn: CGRect(
                x: coinCenter.x - coinRadius, y: coinCenter.y - coinRadius,
                width: coinRadius * 2, height: coinRadius * 2
            ))
            context.stroke(rim, with: .color(maskColor), style: StrokeStyle(lineWidth: 2.0))
            context.stroke(rim, with: .color(color), style: outline)

            let inner = Path(ellipseIn: CGRect(
                x: coinCenter.x - coinRadius * 0.74,
                y: coinCenter.y - coinRadius * 0.74,
                width: coinRadius * 1.48,
                height: coinRadius * 1.48
            ))
            context.stroke(inner, with: .color(color), style: fine)

            context.stroke(yen, with: .color(color),
                           style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    // MARK: - 常量

    private let coinCenter = CGPoint(x: 33.4, y: 30.4)
    private let coinRadius: CGFloat = 5.4

    // MARK: - 路径

    /// 厂房：上窄下宽的梯形屋脊 + 挑檐 + 卷帘门
    private var warehouse: Path {
        var path = Path()

        // 屋脊：底边比墙体每侧各宽出 1.8，形成挑檐
        path.move(to: CGPoint(x: 5.4, y: 14.0))
        path.addLine(to: CGPoint(x: 10.2, y: 7.8))
        path.addLine(to: CGPoint(x: 23.8, y: 7.8))
        path.addLine(to: CGPoint(x: 28.6, y: 14.0))

        // 墙体
        path.move(to: CGPoint(x: 7.2, y: 13.6))
        path.addLine(to: CGPoint(x: 7.2, y: 33.0))
        path.addLine(to: CGPoint(x: 26.8, y: 33.0))
        path.addLine(to: CGPoint(x: 26.8, y: 13.6))

        // 卷帘门：矩形门洞 + 两道横纹
        path.move(to: CGPoint(x: 12.0, y: 33.0))
        path.addLine(to: CGPoint(x: 12.0, y: 22.4))
        path.addLine(to: CGPoint(x: 21.8, y: 22.4))
        path.addLine(to: CGPoint(x: 21.8, y: 33.0))
        path.move(to: CGPoint(x: 12.0, y: 25.6))
        path.addLine(to: CGPoint(x: 21.8, y: 25.6))
        path.move(to: CGPoint(x: 12.0, y: 28.9))
        path.addLine(to: CGPoint(x: 21.8, y: 28.9))

        return path
    }

    /// 硬币上的「¥」：一竖、两斜、一横。
    /// 只留一条横线是有意的——两条在真机像素下会糊成一块。
    private var yen: Path {
        var path = Path()
        let cx = coinCenter.x
        let cy = coinCenter.y

        path.move(to: CGPoint(x: cx, y: cy - 2.2))
        path.addLine(to: CGPoint(x: cx, y: cy + 2.2))

        path.move(to: CGPoint(x: cx - 1.55, y: cy - 2.2))
        path.addLine(to: CGPoint(x: cx, y: cy - 0.65))
        path.addLine(to: CGPoint(x: cx + 1.55, y: cy - 2.2))

        path.move(to: CGPoint(x: cx - 1.55, y: cy + 0.75))
        path.addLine(to: CGPoint(x: cx + 1.55, y: cy + 0.75))
        return path
    }
}
