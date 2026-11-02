import SwiftUI
import PeaCore

/// 从「最近成交」或报表流水里点开某一条，就地改件数、改单价。
///
/// 主要的用法是顾客过两天来退货：把件数从 2 改成 1，差额会自动记成一笔退货，
/// 库存同步退回，报表的净销售额和毛利跟着一起变——原始成交记录不删不改，
/// 账面上"卖过 2 件、退过 1 件"看得清清楚楚。
struct SaleEditSheet: View {
    let saleID: UUID
    /// 从「退货」流水点进来时，带上那笔退货的发生时间，在头部标一行：
    /// 退货时间往往和成交时间不是同一天，不标出来容易以为点错了单。
    var returnTime: Date? = nil

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var quantity = 1
    @State private var priceText = ""
    @State private var saleTime = Date.now
    @State private var timePickerPresented = false
    @State private var loaded = false
    @State private var confirmingReturnAll = false
    @FocusState private var priceFocused: Bool

    private var sale: Sale? { store.ledger.sales.first { $0.id == saleID } }
    private var returned: Int { store.ledger.returnedQuantity(saleID: saleID) }
    private var netQuantity: Int { max(0, (sale?.quantity ?? 0) - returned) }
    /// 手上还有多少库存可以补录
    private var availableStock: Int {
        guard let productID = sale?.productID else { return 0 }
        return store.ledger.product(id: productID)?.stock ?? 0
    }
    private var maxQuantity: Int { max(1, netQuantity + availableStock) }

    private var price: Money { Money(string: priceText) ?? .zero }
    private var total: Money { price * quantity }
    private var refund: Money {
        let back = netQuantity - quantity
        return back > 0 ? price * back : .zero
    }
    private var profit: Money {
        guard let sale else { return .zero }
        return total - sale.cost * quantity
    }
    /// 改时间只关心「改了哪一分钟」，不比较秒——日历选完回来秒数会被抹平，
    /// 用整值比较会让页面一打开就显示「有改动」。
    private var isTimeChanged: Bool {
        guard let sale else { return false }
        return abs(saleTime.timeIntervalSince(sale.time)) >= 60
    }

    private var isDirty: Bool {
        guard let sale else { return false }
        return quantity != netQuantity || price != sale.price || isTimeChanged
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let sale {
                        headerCard(sale)
                        if netQuantity == 0 {
                            returnedAllCard
                        } else {
                            editorCard
                            summaryCard
                            confirmButton
                            returnAllButton
                            hint
                        }
                    } else {
                        Text("这条流水已经不存在了")
                            .font(.system(size: 13))
                            .foregroundStyle(PeaTheme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle("编辑成交")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .sheet(isPresented: $timePickerPresented) {
                SaleTimePicker(time: $saleTime)
            }
            .overlay {
                if confirmingReturnAll {
                    PeaConfirmDialog(
                        icon: "arrow.uturn.backward.circle.fill",
                        tint: PeaTheme.warning,
                        title: "整单退货？",
                        message: "这单剩下的 \(netQuantity) 件会全部退回，退款 \(refundAllText)。库存加回去，报表也会跟着变。",
                        confirmTitle: "确认退货",
                        confirmTint: PeaTheme.warning,
                        onConfirm: {
                            confirmingReturnAll = false
                            returnAll()
                        },
                        onCancel: {
                            confirmingReturnAll = false
                        }
                    )
                }
            }
        }
        .presentationDetents([.large])
        .onAppear { load() }
    }

    // MARK: 商品信息

    private func headerCard(_ sale: Sale) -> some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(sale.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(PeaTheme.ink)
                HStack(spacing: 8) {
                    badge("[\(sale.category)]", tint: PeaTheme.primaryDark, soft: PeaTheme.primarySoft)
                    badge(sale.code, tint: PeaTheme.muted, soft: PeaTheme.line.opacity(0.5))
                }
                Text("成交于 \(PeaDate.friendlyDayTimeLabel(sale.time))")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                if let returnTime {
                    Text("这笔退货记在 \(PeaDate.friendlyDayTimeLabel(returnTime))")
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.warning)
                }
            }
        }
    }

    private func badge(_ text: String, tint: Color, soft: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(soft, in: Capsule())
    }

    // MARK: 编辑

    private var editorCard: some View {
        PeaCard {
            VStack(spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("成交件数").font(.system(size: 14, weight: .medium))
                        Text(returned > 0 ? "成交 \(netQuantity + returned) 件 · 已退 \(returned) 件" : "按实际留下几件填")
                            .font(.system(size: 11))
                            .foregroundStyle(PeaTheme.muted)
                    }
                    Spacer()
                    quantityStepper
                }

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("成交单价").font(.system(size: 14, weight: .medium))
                        Text("改价会连带已退款的金额一起改")
                            .font(.system(size: 11))
                            .foregroundStyle(PeaTheme.muted)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text("¥").foregroundStyle(PeaTheme.muted)
                        TextField("0.00", text: $priceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .focused($priceFocused)
                            .frame(width: 92)
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                }
                Divider()

                Button {
                    priceFocused = false
                    timePickerPresented = true
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("成交时间").font(.system(size: 14, weight: .medium))
                            Text("记错日子可以挪")
                                .font(.system(size: 11))
                                .foregroundStyle(PeaTheme.muted)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        Text(PeaDate.friendlyDayTimeLabel(saleTime))
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(isTimeChanged ? PeaTheme.warning : PeaTheme.ink)
                            .monospacedDigit()
                            .lineLimit(1)
                            .layoutPriority(1)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(PeaTheme.muted.opacity(0.6))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var quantityStepper: some View {
        HStack(spacing: 0) {
            Button {
                if quantity > 1 { quantity -= 1 }
            } label: {
                Image(systemName: "minus").frame(width: 38, height: 34)
            }
            .disabled(quantity <= 1)

            TextField("1", value: $quantity, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .frame(width: 48)
                .font(.system(size: 16, weight: .semibold, design: .rounded))

            Button {
                if quantity < maxQuantity { quantity += 1 }
            } label: {
                Image(systemName: "plus").frame(width: 38, height: 34)
            }
            .disabled(quantity >= maxQuantity)
        }
        .foregroundStyle(PeaTheme.primaryDark)
        .background(PeaTheme.primarySoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onChange(of: quantity) { _, value in
            if value < 1 { quantity = 1 }
            if value > maxQuantity { quantity = maxQuantity }
        }
    }

    private var summaryCard: some View {
        PeaCard {
            VStack(spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("净成交").font(.system(size: 14, weight: .medium))
                        Text("\(quantity) 件 × \(price.formatted)")
                            .font(.system(size: 11))
                            .foregroundStyle(PeaTheme.muted)
                    }
                    Spacer()
                    AmountText(money: total, size: 24, color: PeaTheme.ink)
                }
                HStack {
                    Text("毛利").font(.system(size: 12))
                    Spacer()
                    Text(profit.formatted)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(profit.isNegative ? PeaTheme.danger : PeaTheme.primaryDark)
                        .monospacedDigit()
                }
                if refund > .zero {
                    Divider()
                    HStack {
                        Text("本次退货 \(netQuantity - quantity) 件")
                            .font(.system(size: 12))
                            .foregroundStyle(PeaTheme.warning)
                        Spacer()
                        Text("退款 −\(refund.formatted)")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(PeaTheme.warning)
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    // MARK: 动作

    private var confirmButton: some View {
        Button {
            save()
        } label: {
            Text("保存修改")
        }
        .buttonStyle(PeaPrimaryButtonStyle())
        .disabled(!isDirty || price <= .zero || quantity < 1)
        .opacity(!isDirty || price <= .zero ? 0.5 : 1)
    }

    private var returnAllButton: some View {
        Button {
            priceFocused = false
            confirmingReturnAll = true
        } label: {
            Text("整单退货")
        }
        .buttonStyle(PeaSecondaryButtonStyle())
    }

    private var hint: some View {
        Text(returnTime == nil
             ? "改少件数会按差额自动记一笔退货，库存同步退回；改多件数相当于补录，会扣掉相应库存。"
             : "从退货流水进来的：把件数改回原成交件数就是撤销这笔退货，再往下减就是又退了一件。")
            .font(.system(size: 11))
            .foregroundStyle(PeaTheme.muted)
            .lineSpacing(3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }

    private var returnedAllCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("这单已经全部退掉了", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(PeaTheme.primaryDark)
                Text("成交 \(sale?.quantity ?? 0) 件，已退 \(returned) 件，库存已经加回去了。")
                    .font(.system(size: 12))
                    .foregroundStyle(PeaTheme.muted)
                Text("顾客又说不退了的话，可以撤销这笔退货。")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)

                Button {
                    undoAllReturns()
                } label: {
                    Text("撤销退货，恢复 \(sale?.quantity ?? 0) 件")
                }
                .buttonStyle(PeaSecondaryButtonStyle())
                .padding(.top, 2)
            }
        }
    }

    private var refundAllText: String { (price * netQuantity).formatted }

    private func load() {
        guard !loaded, let sale else { return }
        loaded = true
        quantity = netQuantity
        priceText = sale.price.plainString
        saleTime = sale.time
    }

    private func save() {
        let target = quantity
        let unitPrice = price
        let when = saleTime
        let moved = isTimeChanged
        guard unitPrice > .zero else { return }
        priceFocused = false

        let outcome: Ledger.SaleEditOutcome? = store.mutate { ledger in
            try ledger.editSale(id: saleID, quantity: target, price: unitPrice, at: when)
        }
        guard let outcome else { return }

        if let record = outcome.returnRecord {
            store.show(
                "已退货 \(record.quantity) 件，退款 \(record.total.formatted)，库存已退回",
                kind: .success
            )
        } else if moved {
            store.show("已挪到\(PeaDate.friendlyDayLabel(when))，件数和金额都没动", kind: .success)
        } else {
            store.show("这条流水已更新", kind: .success)
        }
        dismiss()
    }

    private func returnAll() {
        let unitPrice = price
        guard unitPrice > .zero else { return }
        let back = netQuantity

        let outcome: Ledger.SaleEditOutcome? = store.mutate { ledger in
            try ledger.editSale(id: saleID, quantity: 0, price: unitPrice)
        }
        guard let outcome else { return }
        let money = outcome.returnRecord?.total ?? (unitPrice * back)
        store.show("已整单退货 \(back) 件，退款 \(money.formatted)，库存已退回", kind: .success)
        dismiss()
    }

    /// 顾客反悔：把这一单的退货全部撤掉，件数恢复成原成交件数，库存重新扣回。
    /// 走的就是 `editSale` 的「改多」分支——它会优先冲销已有的退货记录。
    private func undoAllReturns() {
        guard let sale else { return }
        // 退回来的货已经卖掉了一部分，库存不够就别硬撤，否则库存会变成负数
        guard availableStock >= sale.quantity else {
            store.show("库存只剩 \(availableStock) 件，不够恢复这一单", kind: .failure)
            return
        }
        let outcome: Ledger.SaleEditOutcome? = store.mutate { ledger in
            try ledger.editSale(id: saleID, quantity: sale.quantity, price: sale.price)
        }
        guard outcome != nil else { return }
        store.show("已撤销退货，这单恢复为 \(sale.quantity) 件", kind: .success)
        dismiss()
    }
}
