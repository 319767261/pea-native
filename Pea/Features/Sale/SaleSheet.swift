import SwiftUI
import PeaCore

/// 开单：搜索或扫码选货 → 改价改量 → 确认，确认后回到列表可连续开单。
struct SaleSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var keyword = ""
    @State private var selected: Product?
    @State private var quantity = 1
    @State private var priceText = ""
    @State private var scannerPresented = false
    /// 这单记到什么时候。默认此刻；卖漏了可以往前改到昨天、前天。
    /// 连续补记同一天时不重置，免得每单都要重选一次。
    @State private var saleTime = Date.now
    @State private var timePickerPresented = false
    @State private var sync = SyncSettings.shared
    /// 进来时没抢到编辑锁，说明另一台设备正在记。只提示，不拦人。
    @State private var lockTakenByOther = false
    @FocusState private var focus: Field?

    private enum Field { case search, price }

    private var matches: [Product] {
        let key = keyword.trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty else { return Array(store.ledger.products.prefix(12)) }
        return store.ledger.products.filter {
            $0.code.lowercased().contains(key) || $0.name.lowercased().contains(key)
        }
    }

    private var price: Money { Money(string: priceText) ?? .zero }
    private var total: Money { price * quantity }
    private var discount: Money {
        guard let product = selected else { return .zero }
        return max(.zero, product.price * quantity - total)
    }
    private var isPriceChanged: Bool {
        guard let product = selected else { return false }
        return price != product.price
    }

    /// 成交时间不是今天就说明在补记，界面上给个显眼的提醒，免得下一单也跟着记错天
    private var isBackdated: Bool {
        !Calendar.current.isDateInToday(saleTime)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let product = selected {
                    confirmView(product)
                } else {
                    pickerView
                }
            }
            .background(PeaTheme.background)
            .navigationTitle(selected == nil ? "开单" : "开单确认")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if selected == nil {
                        Button("关闭") { dismiss() }
                    } else {
                        Button {
                            withAnimation(.snappy) { resetToPicker() }
                        } label: {
                            Label("返回", systemImage: "chevron.left")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if selected == nil {
                        Button {
                            scannerPresented = true
                        } label: {
                            Label("扫码", systemImage: "barcode.viewfinder")
                        }
                        .tint(PeaTheme.primaryDark)
                    }
                }
            }
            .sheet(isPresented: $scannerPresented) {
                BarcodeScannerSheet { code in
                    handleScanned(code)
                }
            }
            .sheet(isPresented: $timePickerPresented) {
                SaleTimePicker(time: $saleTime)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task {
            // 进开单页先占锁，同时补一次最新账本：用旧库存开单是最容易出错的地方。
            // 占不到锁不拦人，只提示；真撞上了还有上传时的 409 兜底。
            let granted = await SyncEngine.shared.claimLock()
            if !granted { lockTakenByOther = true }
            await SyncEngine.shared.refreshState()
        }
        .onDisappear {
            SyncEngine.shared.releaseLock()
        }
    }

    /// 另一台设备正在开单时的提示条
    @ViewBuilder
    private var lockNotice: some View {
        if lockTakenByOther, let who = sync.remoteLock?.device, sync.remoteLock?.held == true {
            HStack(spacing: 8) {
                Image(systemName: "ipad.and.iphone")
                    .font(.system(size: 13, weight: .semibold))
                Text("\(who) 正在开单，两边同时记可能对不上")
                    .font(.system(size: 12, weight: .medium))
                Spacer(minLength: 4)
            }
            .foregroundStyle(PeaTheme.warning)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(PeaTheme.warningSoft, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
    }

    // MARK: 选货

    private var pickerView: some View {
        ScrollView {
            VStack(spacing: 12) {
                if isBackdated {
                    HStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 13, weight: .semibold))
                        Text("补记 \(PeaDate.friendlyDayTimeLabel(saleTime)) 的销售")
                            .font(.system(size: 12, weight: .medium))
                        Spacer(minLength: 4)
                        Button("改回现在") { saleTime = .now }
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(PeaTheme.warning)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(PeaTheme.warningSoft, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }

                lockNotice

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(PeaTheme.muted)
                    TextField("扫描或输入货号 / 品名", text: $keyword)
                        .focused($focus, equals: .search)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onSubmit { if let first = matches.first { pick(first) } }
                    if !keyword.isEmpty {
                        Button {
                            keyword = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(PeaTheme.muted)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(PeaTheme.line, lineWidth: 0.8)
                )

                Button {
                    scannerPresented = true
                } label: {
                    Label("扫码开单", systemImage: "barcode.viewfinder")
                }
                .buttonStyle(PeaPrimaryButtonStyle())

                if matches.isEmpty {
                    Text("没有匹配的商品，换个货号或品名再试")
                        .font(.system(size: 13))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)
                } else {
                    PeaCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(matches.enumerated()), id: \.element.id) { index, product in
                                if index > 0 { Divider().padding(.leading, 14) }
                                Button { pick(product) } label: {
                                    matchRow(product)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { focus = .search }
    }

    private func matchRow(_ product: Product) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(product.name)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(PeaTheme.ink)
                    .lineLimit(1)
                Text("[\(product.category)] 货号 \(product.code)")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                Text(product.price.formatted)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("库存 \(product.stock)")
                    .font(.system(size: 11))
                    .foregroundStyle(product.isLowStock ? PeaTheme.danger : PeaTheme.muted)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    // MARK: 确认

    private func confirmView(_ product: Product) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                PeaCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("[\(product.category)] \(product.name)")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(PeaTheme.ink)
                        HStack(spacing: 10) {
                            labelValue("货号", product.code)
                            labelValue("标价", product.price.formatted)
                            labelValue("库存", "\(product.stock) 件")
                        }
                    }
                }

                PeaCard {
                    VStack(spacing: 16) {
                        HStack {
                            Text("数量").font(.system(size: 14, weight: .medium))
                            Spacer()
                            quantityStepper
                        }

                        Divider()

                        HStack {
                            Text("成交价").font(.system(size: 14, weight: .medium))
                            Spacer()
                            HStack(spacing: 4) {
                                Text("¥").foregroundStyle(PeaTheme.muted)
                                TextField("0.00", text: $priceText)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .focused($focus, equals: .price)
                                    .frame(width: 96)
                                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                            }
                            if isPriceChanged {
                                Button("恢复标价") {
                                    priceText = product.price.plainString
                                }
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(PeaTheme.primaryDark)
                                .padding(.leading, 6)
                            }
                        }
                    }
                }

                PeaCard {
                    Button {
                        focus = nil
                        timePickerPresented = true
                    } label: {
                        HStack(spacing: 11) {
                            Image(systemName: isBackdated ? "clock.arrow.circlepath" : "clock")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(isBackdated ? PeaTheme.warning : PeaTheme.primaryDark)
                                .frame(width: 28, height: 28)
                                .background(
                                    (isBackdated ? PeaTheme.warningSoft : PeaTheme.primarySoft),
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("成交时间").font(.system(size: 14, weight: .medium))
                                    if isBackdated {
                                        Text("补记")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(PeaTheme.warning)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(PeaTheme.warningSoft, in: Capsule())
                                    }
                                }
                                Text(isBackdated ? "记到\(PeaDate.friendlyDayLabel(saleTime))的账上" : "卖漏了可以改成昨天")
                                    .font(.system(size: 11))
                                    .foregroundStyle(PeaTheme.muted)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Text(PeaDate.friendlyDayTimeLabel(saleTime))
                                .lineLimit(1)
                                .layoutPriority(1)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(PeaTheme.ink)
                                .monospacedDigit()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(PeaTheme.muted.opacity(0.6))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                PeaCard {
                    VStack(spacing: 10) {
                        HStack {
                            Text("合计").font(.system(size: 14, weight: .medium))
                            Spacer()
                            AmountText(money: total, size: 24, color: PeaTheme.ink)
                        }
                        if !discount.isZero {
                            HStack {
                                Text("优惠让利").font(.system(size: 12))
                                Spacer()
                                Text("−\(discount.formatted)")
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(PeaTheme.warning)
                                    .monospacedDigit()
                            }
                        }
                        HStack {
                            Text("本单毛利").font(.system(size: 12))
                            Spacer()
                            Text((total - product.cost * quantity).formatted)
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(PeaTheme.primaryDark)
                                .monospacedDigit()
                        }
                    }
                }

                Button(action: { confirm(product) }) {
                    Text("确认开单")
                }
                .buttonStyle(PeaPrimaryButtonStyle())
                .disabled(quantity < 1 || quantity > product.stock || price <= .zero)
                .opacity(quantity > product.stock || price <= .zero ? 0.5 : 1)

                if quantity > product.stock {
                    Text("库存不足，当前仅剩 \(product.stock) 件")
                        .font(.system(size: 12))
                        .foregroundStyle(PeaTheme.danger)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            priceText = product.price.plainString
            quoteRefresh()
        }
    }

    private var quantityStepper: some View {
        HStack(spacing: 0) {
            Button {
                if quantity > 1 { quantity -= 1 }
            } label: {
                Image(systemName: "minus")
                    .frame(width: 38, height: 34)
            }
            .disabled(quantity <= 1)

            TextField("1", value: $quantity, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .frame(width: 48)
                .font(.system(size: 16, weight: .semibold, design: .rounded))

            Button {
                if quantity < selected?.stock ?? 0 { quantity += 1 }
            } label: {
                Image(systemName: "plus")
                    .frame(width: 38, height: 34)
            }
            .disabled(quantity >= (selected?.stock ?? 0))
        }
        .foregroundStyle(PeaTheme.primaryDark)
        .background(PeaTheme.primarySoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func labelValue(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10)).foregroundStyle(PeaTheme.muted)
            Text(value)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PeaTheme.ink)
                .lineLimit(1)
        }
    }

    // MARK: 动作

    private func pick(_ product: Product) {
        guard product.stock > 0 else {
            store.show("\(product.name) 库存为 0，先入库再卖", kind: .failure)
            return
        }
        focus = nil
        withAnimation(.snappy) {
            selected = product
            quantity = 1
            priceText = product.price.plainString
        }
    }

    private func quoteRefresh() {
        // 占位：保留给未来接「会员价 / 折扣档」时刷新报价
    }

    private func resetToPicker() {
        selected = nil
        quantity = 1
        priceText = ""
        keyword = ""
        focus = .search
    }

    private func confirm(_ product: Product) {
        let qty = quantity
        let unitPrice = price
        let when = saleTime
        let backdated = isBackdated
        let result: Sale? = store.mutate { ledger in
            try ledger.recordSale(productID: product.id, quantity: qty, price: unitPrice, at: when)
        }
        guard let sale = result else { return }

        let suffix = sale.discount.isZero ? "" : "（已优惠 \(sale.discount.formatted)）"
        let head = backdated ? "已补记到\(PeaDate.friendlyDayLabel(when))：" : "开单成功："
        store.show("\(head)\(sale.name) ×\(qty)，实收 \(sale.total.formatted)\(suffix)，本单毛利 \(sale.profit.formatted)", kind: .success)
        resetToPicker()
    }

    private func handleScanned(_ code: String) {
        scannerPresented = false
        if let product = store.ledger.product(code: code) {
            keyword = code
            pick(product)
        } else {
            keyword = code
            store.show("没有找到货号 \(code) 的商品", kind: .failure)
        }
    }
}
