import SwiftUI
import PeaCore

/// 库存金额：按进价看占用资金，同时给出零售口径，方便判断压货。
struct StockValueSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var rows: [Product] {
        store.ledger.products
            .filter { $0.stock > 0 }
            .sorted { $0.cost * $0.stock > $1.cost * $1.stock }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    PeaCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("库存占用资金")
                                .font(.system(size: 13))
                                .foregroundStyle(PeaTheme.muted)
                            AmountText(money: store.ledger.stockValueAtCost, size: 30, color: PeaTheme.primaryDark)
                            HStack(spacing: 12) {
                                Text("\(store.ledger.totalStockQuantity) 件")
                                Text("零售口径 \(store.ledger.stockValueAtRetail.compactFormatted)")
                                Text("毛利率 \(marginText)")
                            }
                            .font(.system(size: 11))
                            .foregroundStyle(PeaTheme.muted)
                        }
                    }

                    PeaCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, product in
                                if index > 0 { Divider().padding(.leading, 14) }
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(product.name)
                                            .font(.system(size: 14, weight: .medium))
                                            .lineLimit(1)
                                        Text("\(product.stock) 件 × \(product.cost.formatted)")
                                            .font(.system(size: 11))
                                            .foregroundStyle(PeaTheme.muted)
                                    }
                                    Spacer(minLength: 8)
                                    Text((product.cost * product.stock).formatted)
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                            }
                            if rows.isEmpty {
                                Text("暂无库存")
                                    .font(.system(size: 13))
                                    .foregroundStyle(PeaTheme.muted)
                                    .padding(16)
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
                }
            }
        }
        .presentationDetents([.large])
    }

    private var marginText: String {
        let retail = store.ledger.stockValueAtRetail
        guard retail.amount > 0 else { return "—" }
        let cost = store.ledger.stockValueAtCost
        let margin = (retail.amount - cost.amount) / retail.amount * 100
        let rounded = NSDecimalNumber(decimal: margin).doubleValue
        return String(format: "%.0f%%", rounded)
    }
}
