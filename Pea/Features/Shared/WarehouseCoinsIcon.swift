import SwiftUI

/// 库存金额的入口图标：仓库 + 硬币。
///
/// 用矢量路径画，不引入位图资源：
/// 1. 任意尺寸都清晰，不依赖 @2x/@3x 三套图，也不会在缩放时发虚
/// 2. 线宽与颜色跟着主题走，换配色不用重新出图
/// 3. 硬币压在仓库角上的那一小段用底色描边断开（`maskColor`），
///    所以底色变了要一起传，否则交叠处会露白边
///
/// 设计坐标系固定 44×44，内容实际占 5.9–36.8 的横向范围。
/// 44pt 里放两枚带「¥」的硬币，缩到真机像素会糊成一团，所以只画一枚。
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

            // 硬币先画：它要压住仓库右下角，所以先把仓库画好再叠上去
            context.stroke(warehouse, with: .color(color), style: outline)

            let rim = Path(ellipseIn: CGRect(
                x: 29.6 - 7.2, y: 25.4 - 7.2, width: 14.4, height: 14.4
            ))
            context.stroke(rim, with: .color(maskColor), style: StrokeStyle(lineWidth: 2.6))
            context.stroke(rim, with: .color(color), style: outline)

            let inner = Path(ellipseIn: CGRect(
                x: 29.6 - 5.4, y: 25.4 - 5.4, width: 10.8, height: 10.8
            ))
            context.stroke(inner, with: .color(color), style: fine)

            context.stroke(yen, with: .color(color),
                           style: StrokeStyle(lineWidth: 1.45, lineCap: .round))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    // MARK: - 路径

    /// 仓库：屋顶挑檐、墙体、卷帘门
    private var warehouse: Path {
        var path = Path()

        // 屋顶两侧挑出墙体约 3，是仓库区别于普通房子的地方
        path.move(to: CGPoint(x: 5.9, y: 14.8))
        path.addLine(to: CGPoint(x: 14.0, y: 7.6))
        path.addLine(to: CGPoint(x: 22.1, y: 14.8))

        // 墙体
        path.move(to: CGPoint(x: 9.0, y: 14.0))
        path.addLine(to: CGPoint(x: 9.0, y: 31.8))
        path.addLine(to: CGPoint(x: 19.4, y: 31.8))
        path.addLine(to: CGPoint(x: 19.4, y: 14.0))

        // 卷帘门：拱顶 + 两道横条
        path.move(to: CGPoint(x: 11.2, y: 31.8))
        path.addLine(to: CGPoint(x: 11.2, y: 23.4))
        path.addQuadCurve(
            to: CGPoint(x: 17.0, y: 23.4),
            control: CGPoint(x: 14.1, y: 19.9)
        )
        path.addLine(to: CGPoint(x: 17.0, y: 31.8))
        path.move(to: CGPoint(x: 11.2, y: 26.2))
        path.addLine(to: CGPoint(x: 17.0, y: 26.2))
        path.move(to: CGPoint(x: 11.2, y: 29.2))
        path.addLine(to: CGPoint(x: 17.0, y: 29.2))

        return path
    }

    /// 硬币上的「¥」：一竖、两斜、一横。
    /// 只留一条横线是有意的——两条在 22pt 的实际显示尺寸下会糊成一块。
    private var yen: Path {
        var path = Path()
        let cx: CGFloat = 29.6
        let cy: CGFloat = 25.4

        path.move(to: CGPoint(x: cx, y: cy - 3.2))
        path.addLine(to: CGPoint(x: cx, y: cy + 3.3))

        path.move(to: CGPoint(x: cx - 2.2, y: cy - 3.2))
        path.addLine(to: CGPoint(x: cx, y: cy - 1.0))
        path.addLine(to: CGPoint(x: cx + 2.2, y: cy - 3.2))

        path.move(to: CGPoint(x: cx - 2.2, y: cy + 0.7))
        path.addLine(to: CGPoint(x: cx + 2.2, y: cy + 0.7))
        return path
    }
}
