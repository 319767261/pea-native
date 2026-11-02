import SwiftUI
import PeaCore

/// 库存金额：按进价看占用资金，同时给出零售利润与毛利率，方便判断压货。
///
/// 这个页面要在「一眼看清」上做到位，所以做了三件事：
/// 1. 汇总用与首页一致的主色卡片，三项指标分栏，不再挤成一行小字
/// 2. 每行补上货号与占比，同名不同价的商品能分开看，压货轻重也有刻度
/// 3. 可以按金额或件数排序，找压货和找缺货不用翻两遍
struct StockValueSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var sort: SortMode = .value

    enum SortMode: String, CaseIterable, Identifiable {
        case value = "金额排序"
        case quantity = "件数排序"
        var id: String { rawValue }
    }

    private var rows: [Product] {
        let inStock = store.ledger.products.filter { $0.stock > 0 }
        switch sort {
        case .value:
            return inStock.sorted {
                ($0.cost * $0.stock) == ($1.cost * $1.stock)
                    ? $0.stock > $1.stock
                    : ($0.cost * $0.stock) > ($1.cost * $1.stock)
            }
        case .quantity:
            return inStock.sorted {
                $0.stock == $1.stock ? ($0.cost * $0.stock) > ($1.cost * $1.stock) : $0.stock > $1.stock
            }
        }
    }

    private var totalValue: Decimal { store.ledger.stockValueAtCost.amount }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    summaryCard
                    if !rows.isEmpty { sortBar }

                    PeaCard(padding: 0) {
                        VStack(spacing: 0) {
                            if rows.isEmpty {
                                emptyCard
                            } else {
                                ForEach(Array(rows.enumerated()), id: \.element.id) { index, product in
                                    if index > 0 { Divider().padding(.leading, 14) }
                                    row(product)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle("库存金额")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                        .tint(PeaTheme.primaryDark)
                }
            }
        }
        .presentationDetents([.large])
    }

    // MARK: 汇总

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("库存占用资金")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                Text("\(rows.count) 个有货商品")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.75))
            }

            AmountText(money: store.ledger.stockValueAtCost, size: 34, color: Color.white)

            HStack(spacing: 0) {
                metric("件数", "\(store.ledger.totalStockQuantity)")
                metricDivider
                metric("零售利润", retailProfit.formatted)
                metricDivider
                metric("预计毛利", marginRateText)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                PeaTheme.primaryGradient
                RadialGradient(
                    colors: [.white.opacity(0.32), .clear],
                    center: .topTrailing,
                    startRadius: 4,
                    endRadius: 220
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: PeaTheme.primaryDark.opacity(0.22), radius: 14, y: 7)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var metricDivider: some View {
        Rectangle()
            .fill(.white.opacity(0.22))
            .frame(width: 0.8, height: 26)
            .padding(.horizontal, 10)
    }

    // MARK: 排序

    /// 排序切换拉满整行。原来左边还有一句「共 N 个商品」，
    /// 与卡片右上角的「N 个有货商品」重复，去掉后按钮更大也更好点。
    private var sortBar: some View {
        Picker("排序", selection: $sort) {
            ForEach(SortMode.allCases) { mode in
                Text(mode.rawValue).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 2)
    }

    // MARK: 行

    private func row(_ product: Product) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(product.name)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(PeaTheme.ink)
                        .lineLimit(1)
                    Text(product.code)
                        .font(.system(size: 10))
                        .foregroundStyle(PeaTheme.muted)
                        .lineLimit(1)
                }
                Text("\(product.stock) 件 × \(product.cost.formatted)")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Text((product.cost * product.stock).formatted)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(PeaTheme.ink)
                    .monospacedDigit()
                Text(shareText(for: product))
                    .font(.system(size: 10))
                    .foregroundStyle(PeaTheme.muted)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var emptyCard: some View {
        VStack(spacing: 8) {
            Image(systemName: "shippingbox")
                .font(.system(size: 22))
                .foregroundStyle(PeaTheme.muted.opacity(0.6))
            Text("还没有入库商品")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(PeaTheme.ink)
            Text("从首页「进货入库」登记后，这里会按占用资金排出压货顺序")
                .font(.system(size: 11))
                .foregroundStyle(PeaTheme.muted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .padding(.horizontal, 16)
    }

    // MARK: 计算

    /// 这一件商品占全部库存资金的比例
    private func shareText(for product: Product) -> String {
        guard totalValue > 0 else { return "—" }
        let share = (product.cost * product.stock).amount / totalValue * 100
        return String(format: "%.0f%%", NSDecimalNumber(decimal: share).doubleValue)
    }

    /// 全部按吊牌价卖出后的利润：零售总额 − 进货成本
    private var retailProfit: Money {
        store.ledger.stockValueAtRetail - store.ledger.stockValueAtCost
    }

    /// 毛利率。之前这里把 `Decimal` 的 `formatted` 方法当属性插值，
    /// 屏幕上于是显示成 `(Function)`，改成先经 `Money` 再取金额。
    private var marginRateText: String {
        let retail = store.ledger.stockValueAtRetail.amount
        guard retail > 0 else { return "—" }
        let rate = retailProfit.amount / retail * 100
        return String(format: "%.0f%%", NSDecimalNumber(decimal: rate).doubleValue)
    }
}
