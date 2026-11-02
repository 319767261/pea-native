import SwiftUI

/// 库存金额的入口图标：仓库 + 两枚叠放的硬币。
///
/// 用矢量路径画，不引入位图资源：
/// 1. 任意尺寸都清晰，44pt 容器与 27pt 图形共用一个坐标系，不会出现位图缩放发虚
/// 2. 线宽、颜色跟着主题走，换配色不用重新出图
/// 3. 重叠处的「断开」用底色描边实现（`maskColor`），所以底色变了要一起传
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
            let inner = StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round)

            // 仓库：屋顶挑檐 + 墙体 + 卷帘门
            context.stroke(warehouse, with: .color(color), style: outline)

            // 两枚硬币，后面那枚先画；每枚先用底色描一圈，
            // 让后画的硬币在交叠处把前面的线压断，看起来才是叠放而不是穿透
            for (center, isFront) in [
                (CGPoint(x: 33.2, y: 25.8), false),
                (CGPoint(x: 28.6, y: 29.8), true),
            ] {
                let rim = circle(center: center, radius: 5.2)
                context.stroke(rim, with: .color(maskColor), style: StrokeStyle(lineWidth: 2.4))
                context.stroke(rim, with: .color(color), style: outline)
                context.stroke(circle(center: center, radius: 3.6), with: .color(color), style: inner)

                if isFront {
                    context.stroke(yen(at: center), with: .color(color),
                                   style: StrokeStyle(lineWidth: 1.15, lineCap: .round))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    // MARK: - 路径

    private var warehouse: Path {
        var path = Path()

        // 屋顶：两侧挑出墙体约 2.8，是仓库区别于普通房子的地方
        path.move(to: CGPoint(x: 6.4, y: 14.6))
        path.addLine(to: CGPoint(x: 14.0, y: 8.0))
        path.addLine(to: CGPoint(x: 21.6, y: 14.6))

        // 墙体
        path.move(to: CGPoint(x: 9.4, y: 13.9))
        path.addLine(to: CGPoint(x: 9.4, y: 31.6))
        path.addLine(to: CGPoint(x: 19.0, y: 31.6))
        path.addLine(to: CGPoint(x: 19.0, y: 13.9))

        // 卷帘门：拱顶 + 两道横条
        path.move(to: CGPoint(x: 11.5, y: 31.6))
        path.addLine(to: CGPoint(x: 11.5, y: 23.4))
        path.addQuadCurve(
            to: CGPoint(x: 17.1, y: 23.4),
            control: CGPoint(x: 14.3, y: 20.0)
        )
        path.addLine(to: CGPoint(x: 17.1, y: 31.6))
        path.move(to: CGPoint(x: 11.5, y: 26.2))
        path.addLine(to: CGPoint(x: 17.1, y: 26.2))
        path.move(to: CGPoint(x: 11.5, y: 29.0))
        path.addLine(to: CGPoint(x: 17.1, y: 29.0))

        return path
    }

    private func circle(center: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        ))
    }

    /// 硬币上的「¥」：一竖、两斜、一横
    private func yen(at center: CGPoint) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: center.x, y: center.y - 1.6))
        path.addLine(to: CGPoint(x: center.x, y: center.y + 1.8))

        path.move(to: CGPoint(x: center.x - 1.4, y: center.y - 1.6))
        path.addLine(to: CGPoint(x: center.x, y: center.y))
        path.addLine(to: CGPoint(x: center.x + 1.4, y: center.y - 1.6))

        path.move(to: CGPoint(x: center.x - 1.3, y: center.y + 0.9))
        path.addLine(to: CGPoint(x: center.x + 1.3, y: center.y + 0.9))
        return path
    }
}
