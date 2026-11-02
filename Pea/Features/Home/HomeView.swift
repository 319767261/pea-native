import SwiftUI
import PeaCore

struct HomeView: View {
    @Environment(AppStore.self) private var store
    @State private var activeSheet: HomeSheet?
    /// 点开某条成交去改件数/单价（顾客过几天来退货就走这里）
    @State private var editingSale: Sale?

    private enum HomeSheet: String, Identifiable {
        case sale, purchase, returning, expense, stocktake, stockValue
        var id: String { rawValue }
    }

    private var today: RangeStats { store.todayStats }
    private var all: RangeStats { store.allStats }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    todayCard
                    quickActions
                    cumulativeCard
                    recentSalesCard
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle("豌豆")
            .navigationBarTitleDisplayMode(.large)
            .sheet(item: $editingSale) { sale in
                SaleEditSheet(saleID: sale.id)
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .sale: SaleSheet()
                case .purchase: PurchaseSheet()
                case .returning: ReturnSheet()
                case .expense: ExpenseSheet()
                case .stocktake: StocktakeSheet()
                case .stockValue: StockValueSheet()
                }
            }
        }
    }

    // MARK: 今日卡片

    private var todayCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("今日营业额")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                Text(PeaDate.dayLabel(.now))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.8))
            }

            AmountText(money: today.netSale, size: 34, color: Color.white)

            HStack(spacing: 8) {
                pill("\(today.orders) 单")
                pill("\(today.soldQuantity) 件")
                returnsPill
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("今日净利").font(.system(size: 11)).foregroundStyle(.white.opacity(0.8))
                    Text(today.netProfit.formatted)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                PeaTheme.primaryGradient
                // 一层极淡的高光，避免大色块显得平
                RadialGradient(
                    colors: [.white.opacity(0.35), .clear],
                    center: .topTrailing,
                    startRadius: 4,
                    endRadius: 220
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: PeaTheme.primaryDark.opacity(0.25), radius: 16, y: 8)
    }

    private func pill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(.white.opacity(0.22), in: Capsule())
    }

    /// 「退货 N 件」本身就是入口：点一下去报表的退货流水，看今天具体退了哪几单，
    /// 再点某一条就能改件数或撤销退货——不用先切到报表再翻区间。
    /// 胶囊尾巴带个小箭头，「能点」这件事才看得出来。
    private var returnsPill: some View {
        Button {
            let jump = TabJump(target: .reportTodayReturns)
            store.jump = jump
            store.selectedTab = jump.tab
        } label: {
            HStack(spacing: 3) {
                Text("退货 \(today.returnedQuantity) 件")
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(0.75))
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(.white.opacity(0.22), in: Capsule())
            // 胶囊只有 22pt 高，外面再留一圈空白当热区，手指更好按
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(PillTapStyle())
    }

    // MARK: 快捷入口

    private var quickActions: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            action(.sale, "销售开单", "cart.fill", PeaTheme.primary, PeaTheme.primarySoft)
            action(.purchase, "进货入库", "shippingbox.fill", PeaTheme.success, PeaTheme.successSoft)
            action(.returning, "销售退货", "arrow.uturn.backward", PeaTheme.warning, PeaTheme.warningSoft)
            action(.expense, "费用支出", "yensign.circle.fill", PeaTheme.warning, PeaTheme.warningSoft)
            action(.stocktake, "库存盘点", "checklist", PeaTheme.violet, PeaTheme.violetSoft)
            action(.stockValue, "库存金额", WarehouseCoinsIcon.symbolName, PeaTheme.primaryDark, PeaTheme.primarySoft)
        }
    }

    private func action(_ target: HomeSheet, _ title: String, _ icon: String, _ tint: Color, _ soft: Color) -> some View {
        Button {
            activeSheet = target
        } label: {
            VStack(spacing: 8) {
                glyph(icon, tint: tint, soft: soft)
                    .frame(width: 44, height: 44)
                    .background(soft, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(PeaTheme.ink)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(PeaTheme.line, lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    /// 快捷入口的图标。SF Symbol 直接显示；库存金额换成自绘的「仓库 + 硬币」，
    /// 线宽和配色跟着入口的 tint 走，和其它五格保持同一套视觉。
    @ViewBuilder
    private func glyph(_ name: String, tint: Color, soft: Color) -> some View {
        if name == WarehouseCoinsIcon.symbolName {
            WarehouseCoinsIcon(color: tint, maskColor: soft)
                .frame(width: 32, height: 32)
        } else {
            Image(systemName: name)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(tint)
        }
    }

    // MARK: 累计

    private var cumulativeCard: some View {
        PeaCard {
            VStack(spacing: 12) {
                HStack {
                    Text("累计经营")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PeaTheme.ink)
                    Spacer()
                    Text("\(store.ledger.products.count) 个商品")
                        .font(.system(size: 12))
                        .foregroundStyle(PeaTheme.muted)
                }
                HStack(spacing: 0) {
                    cumulativeItem("累计毛利", all.grossProfit, PeaTheme.primaryDark)
                    Divider().frame(height: 30)
                    cumulativeItem("累计净利", all.netProfit, PeaTheme.ink)
                    Divider().frame(height: 30)
                    cumulativeItem("累计费用", all.expense, PeaTheme.warning)
                }
            }
        }
    }

    private func cumulativeItem(_ title: String, _ value: Money, _ tint: Color) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.system(size: 11)).foregroundStyle(PeaTheme.muted)
            Text(value.compactFormatted)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 最近销售

    private var recentSalesCard: some View {
        PeaCard(padding: 0) {
            VStack(spacing: 0) {
                HStack {
                    Text("最近成交")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text("\(store.ledger.sales.count) 条流水")
                        .font(.system(size: 12))
                        .foregroundStyle(PeaTheme.muted)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 10)

                let sales = store.recentSales()
                if sales.isEmpty {
                    Text("还没有成交记录，点上面的「销售开单」开始")
                        .font(.system(size: 13))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 18)
                } else {
                    ForEach(Array(sales.enumerated()), id: \.element.id) { index, sale in
                        if index > 0 { Divider().padding(.leading, 16) }
                        Button {
                            editingSale = sale
                        } label: {
                            saleRow(sale)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 6)
                }
            }
        }
    }

    private func saleRow(_ sale: Sale) -> some View {
        let returned = store.ledger.returnedQuantity(saleID: sale.id)
        let net = store.ledger.netQuantity(of: sale)
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(sale.name)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(PeaTheme.ink)
                        .lineLimit(1)
                    if returned > 0 {
                        Text("已退 \(returned)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(PeaTheme.warning)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(PeaTheme.warningSoft, in: Capsule())
                    }
                }
                HStack(spacing: 6) {
                    // 补记的流水会显示「昨天 20:15」，不会和今天同刻的单混在一起
                    Text(PeaDate.friendlyDayTimeLabel(sale.time))
                    Text("·")
                    Text(sale.code)
                    if !sale.discount.isZero {
                        Text("让利 \(sale.discount.formatted)")
                            .foregroundStyle(PeaTheme.warning)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(PeaTheme.muted)
                .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(store.ledger.netAmount(of: sale).formatted)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("×\(net) · 毛利 \(sale.profit.formatted)")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .monospacedDigit()
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(PeaTheme.muted.opacity(0.55))
                .padding(.top, 3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

/// 今日卡片上胶囊按钮的按压反馈：轻微缩小 + 变淡，松手回弹。
private struct PillTapStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
