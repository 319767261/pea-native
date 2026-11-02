import SwiftUI
import PeaCore

/// 销售退货：只列出「卖出过且没退完」的货，数量上限由已售数量卡住。
struct ReturnSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var keyword = ""
    @State private var selected: ReturnableItem?
    @State private var quantity = 1
    @State private var priceText = ""

    private var items: [ReturnableItem] {
        let all = store.ledger.returnableItems()
        let key = keyword.trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty else { return all }
        return all.filter {
            $0.code.lowercased().contains(key) || $0.name.lowercased().contains(key)
        }
    }

    private var price: Money { Money(string: priceText) ?? .zero }
    private var total: Money { price * quantity }

    /// 默认价没动过时，每件按它当时卖出的价格退；手改过就统一按手填的价退。
    private var usingSalePrices: Bool {
        selected.map { price == $0.nextPrice } ?? false
    }

    /// 退款合计：按先卖先退，逐件累加各自的成交价
    private var refundTotal: Money {
        guard let item = selected, usingSalePrices else { return total }
        let prices = item.pendingPrices.prefix(max(0, quantity))
        guard prices.count == quantity else { return total }
        return prices.reduce(Money.zero, +)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let item = selected {
                        PeaCard {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("[\(item.category)] \(item.name)")
                                    .font(.system(size: 16, weight: .semibold))
                                HStack(spacing: 12) {
                                    Text("货号 \(item.code)")
                                    Text("已售 \(item.sold)")
                                    Text("已退 \(item.returned)")
                                    Text("可退 \(item.left)")
                                        .foregroundStyle(PeaTheme.warning)
                                }
                                .font(.system(size: 11))
                                .foregroundStyle(PeaTheme.muted)
                            }
                        }

                        PeaCard {
                            VStack(spacing: 14) {
                                HStack {
                                    Text("退货数量").font(.system(size: 14, weight: .medium))
                                    Spacer()
                                    HStack(spacing: 0) {
                                        Button { if quantity > 1 { quantity -= 1 } } label: {
                                            Image(systemName: "minus").frame(width: 38, height: 34)
                                        }
                                        TextField("1", value: $quantity, format: .number)
                                            .keyboardType(.numberPad)
                                            .multilineTextAlignment(.center)
                                            .frame(width: 50)
                                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                                            .onChange(of: quantity) { _, value in
                                                // 手输的数字也夹在 1…可退件数之间，避免超量退款
                                                quantity = min(max(1, value), item.left)
                                            }
                                        Button { if quantity < item.left { quantity += 1 } } label: {
                                            Image(systemName: "plus").frame(width: 38, height: 34)
                                        }
                                    }
                                    .foregroundStyle(PeaTheme.warning)
                                    .background(PeaTheme.warningSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }

                                Divider()

                                HStack {
                                    Text("退款单价").font(.system(size: 14, weight: .medium))
                                    Spacer()
                                    HStack(spacing: 4) {
                                        Text("¥").foregroundStyle(PeaTheme.muted)
                                        TextField("0.00", text: $priceText)
                                            .keyboardType(.decimalPad)
                                            .multilineTextAlignment(.trailing)
                                            .frame(width: 100)
                                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                    }
                                }

                                Divider()

                                HStack {
                                    Text("退款合计").font(.system(size: 14, weight: .medium))
                                    Spacer()
                                    AmountText(money: refundTotal, size: 22, color: PeaTheme.warning)
                                }
                            }
                        }

                        Button {
                            confirm(item)
                        } label: {
                            Text("确认退货")
                        }
                        .buttonStyle(PeaPrimaryButtonStyle())
                        .disabled(quantity < 1 || quantity > item.left || price <= .zero)
                        .opacity(quantity > item.left || price <= .zero ? 0.5 : 1)

                        Button("重新选择商品") {
                            withAnimation(.snappy) {
                                selected = nil
                                keyword = ""
                            }
                        }
                        .buttonStyle(PeaSecondaryButtonStyle())
                    } else {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass").foregroundStyle(PeaTheme.muted)
                            TextField("搜已售出的货号或品名", text: $keyword)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(PeaTheme.line, lineWidth: 0.8)
                        )

                        Text("这里只显示卖出去、且还没退完的商品")
                            .font(.system(size: 11))
                            .foregroundStyle(PeaTheme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        PeaCard(padding: 0) {
                            VStack(spacing: 0) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                    if index > 0 { Divider().padding(.leading, 14) }
                                    Button { select(item) } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(item.name).font(.system(size: 15, weight: .medium))
                                                Text("货号 \(item.code) · 已售 \(item.sold) · 可退 \(item.left)")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(PeaTheme.muted)
                                            }
                                            Spacer()
                                            Text(item.lastPrice.formatted)
                                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                                .foregroundStyle(PeaTheme.muted)
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 11)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                                if items.isEmpty {
                                    Text("没有可退的商品")
                                        .font(.system(size: 13))
                                        .foregroundStyle(PeaTheme.muted)
                                        .padding(16)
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
            .navigationTitle("销售退货")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func select(_ item: ReturnableItem) {
        withAnimation(.snappy) {
            selected = item
            quantity = 1
            priceText = item.nextPrice.plainString
        }
    }

    private func confirm(_ item: ReturnableItem) {
        let qty = quantity
        let unitPrice = price
        // 汇总退货会按「先卖先退」拆成几笔挂在对应的成交上，退回的是数组
        let bySalePrice = usingSalePrices
        let records: [SaleReturn]? = store.mutate { ledger in
            try ledger.recordReturn(
                key: item.key,
                quantity: qty,
                price: unitPrice,
                useSalePrice: bySalePrice
            )
        }
        guard let records, let first = records.first else { return }
        let totalQty = records.reduce(0) { $0 + $1.quantity }
        let refund = records.reduce(Money.zero) { $0 + $1.total }
        store.show("退货成功：\(first.name) ×\(totalQty)，退款 \(refund.formatted)", kind: .success)
        dismiss()
    }
}
