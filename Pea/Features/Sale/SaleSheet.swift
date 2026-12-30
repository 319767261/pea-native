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
    /// 本单挂的会员（散客为 nil）
    @State private var selectedMemberID: UUID?
    @State private var memberPickerPresented = false
    /// 是否用储值余额支付（选会员后默认开，金额自动取 min(余额, 应付)）
    @State private var useBalance = true
    /// 想抵扣的积分（100 的倍数）；实际抵扣会按可用积分与总额夹紧
    @State private var pointsToRedeem = 0
    /// 这单记到什么时候。默认此刻；卖漏了可以往前改到昨天、前天。
    /// 连续补记同一天时不重置，免得每单都要重选一次。
    @State private var saleTime = Date.now
    @State private var timePickerPresented = false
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

    private var selectedMember: Member? {
        guard let selectedMemberID else { return nil }
        return store.ledger.member(id: selectedMemberID)
    }

    /// 实际抵扣积分：改量/改价后总额变小也不能抵超
    private var effectivePointsToRedeem: Int {
        guard let member = selectedMember else { return 0 }
        let maxPoints = MemberRules.maxRedeemablePoints(
            availablePoints: member.points, total: total
        )
        return min(pointsToRedeem, maxPoints)
    }

    private var redemptionValue: Money {
        MemberRules.redemptionValue(points: effectivePointsToRedeem)
    }

    /// 储值支付额：开关开时自动取 min(余额, 抵扣后应付)
    private var balancePayment: Money {
        guard let member = selectedMember, useBalance else { return .zero }
        return min(member.balance, max(.zero, total - redemptionValue))
    }

    /// 现金应收 = 合计 − 积分抵扣 − 储值支付
    private var cashDue: Money {
        max(.zero, total - redemptionValue - balancePayment)
    }

    private var pointsEarnedPreview: Int {
        guard selectedMember != nil else { return 0 }
        return MemberRules.pointsEarned(paidAmount: total - redemptionValue)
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
                            // 返回选货多半是同一位顾客换一件，会员先保留；
                            // 开单成功后的连续开单才清除（见 confirm）
                            withAnimation(.snappy) { resetToPicker(clearMember: false) }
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
            .sheet(isPresented: $memberPickerPresented) {
                MemberPickerSheet { member in
                    selectMember(member)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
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

                memberCard(product)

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
                        if let member = selectedMember {
                            if balancePayment > .zero {
                                HStack {
                                    Text("储值支付（\(member.name)）").font(.system(size: 12))
                                    Spacer()
                                    Text("−\(balancePayment.formatted)")
                                        .font(.system(size: 13, weight: .medium, design: .rounded))
                                        .foregroundStyle(PeaTheme.primaryDark)
                                        .monospacedDigit()
                                }
                            }
                            if effectivePointsToRedeem > 0 {
                                HStack {
                                    Text("积分抵扣 \(effectivePointsToRedeem) 分").font(.system(size: 12))
                                    Spacer()
                                    Text("−\(redemptionValue.formatted)")
                                        .font(.system(size: 13, weight: .medium, design: .rounded))
                                        .foregroundStyle(PeaTheme.primaryDark)
                                        .monospacedDigit()
                                }
                            }
                            HStack {
                                Text("现金应收").font(.system(size: 14, weight: .semibold))
                                Spacer()
                                AmountText(money: cashDue, size: 20, color: PeaTheme.primaryDark)
                            }
                            if pointsEarnedPreview > 0 {
                                HStack {
                                    Text("本单得积分").font(.system(size: 12))
                                    Spacer()
                                    Text("+\(pointsEarnedPreview) 分")
                                        .font(.system(size: 13, weight: .medium, design: .rounded))
                                        .foregroundStyle(PeaTheme.warning)
                                        .monospacedDigit()
                                }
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
            quoteRefresh(product)
        }
    }

    // MARK: 会员区

    @ViewBuilder
    private func memberCard(_ product: Product) -> some View {
        PeaCard {
            if let member = selectedMember {
                VStack(spacing: 14) {
                    HStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(PeaTheme.primaryDark)
                        Text(member.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(PeaTheme.ink)
                            .lineLimit(1)
                        MemberLevelBadge(level: member.level, isActive: member.isActive)
                        Spacer(minLength: 6)
                        Button("更换") { memberPickerPresented = true }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(PeaTheme.primaryDark)
                        Button("清除") { clearMember(product) }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(PeaTheme.muted)
                    }

                    HStack(spacing: 10) {
                        labelValue("储值余额", member.balance.formatted)
                        labelValue("积分", "\(member.points) 分")
                        labelValue("会员价", member.level.memberPrice(for: product.price).formatted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Divider()

                    // 会员价 / 标价切换：手动改过价时不自动覆盖，由店员点这里决定
                    HStack {
                        Text("成交价口径").font(.system(size: 14, weight: .medium))
                        Spacer()
                        if price == member.level.memberPrice(for: product.price) {
                            Text("会员价").font(.system(size: 12)).foregroundStyle(PeaTheme.primaryDark)
                            Button("恢复标价") {
                                priceText = product.price.plainString
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(PeaTheme.primaryDark)
                        } else if price == product.price {
                            Text("标价").font(.system(size: 12)).foregroundStyle(PeaTheme.muted)
                            Button("使用会员价") {
                                priceText = member.level.memberPrice(for: product.price).plainString
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(PeaTheme.primaryDark)
                        } else {
                            Text("手动价").font(.system(size: 12)).foregroundStyle(PeaTheme.warning)
                            Button("使用会员价") {
                                priceText = member.level.memberPrice(for: product.price).plainString
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(PeaTheme.primaryDark)
                        }
                    }

                    Divider()

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("使用储值支付").font(.system(size: 14, weight: .medium))
                            Text(member.balance > .zero
                                 ? "余额 \(member.balance.formatted)，本单付 \(balancePayment.formatted)"
                                 : "余额为 0，可先到会员管理充值")
                                .font(.system(size: 11))
                                .foregroundStyle(PeaTheme.muted)
                        }
                        Spacer()
                        Toggle("", isOn: $useBalance)
                            .labelsHidden()
                            .tint(PeaTheme.primaryDark)
                            .disabled(member.balance <= .zero)
                    }

                    Divider()

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("积分抵扣").font(.system(size: 14, weight: .medium))
                            Text("可用 \(max(0, member.points)) 分，100 分抵 ¥1")
                                .font(.system(size: 11))
                                .foregroundStyle(PeaTheme.muted)
                        }
                        Spacer()
                        pointsStepper(member)
                    }
                }
            } else {
                Button {
                    focus = nil
                    memberPickerPresented = true
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(PeaTheme.warning)
                            .frame(width: 28, height: 28)
                            .background(PeaTheme.warningSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("选择会员（可选）").font(.system(size: 14, weight: .medium))
                            Text("会员价、储值支付、积分抵扣与得积分")
                                .font(.system(size: 11))
                                .foregroundStyle(PeaTheme.muted)
                        }
                        Spacer(minLength: 6)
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

    private func pointsStepper(_ member: Member) -> some View {
        let maxPoints = MemberRules.maxRedeemablePoints(
            availablePoints: member.points, total: total
        )
        return HStack(spacing: 0) {
            Button {
                pointsToRedeem = max(0, effectivePointsToRedeem - 100)
            } label: {
                Image(systemName: "minus")
                    .frame(width: 34, height: 32)
            }
            .disabled(effectivePointsToRedeem <= 0)

            Text("\(effectivePointsToRedeem) 分")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(width: 72)

            Button {
                pointsToRedeem = min(maxPoints, effectivePointsToRedeem + 100)
            } label: {
                Image(systemName: "plus")
                    .frame(width: 34, height: 32)
            }
            .disabled(effectivePointsToRedeem >= maxPoints)
        }
        .foregroundStyle(PeaTheme.primaryDark)
        .background(PeaTheme.primarySoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
            // 已选会员（同一位顾客换一件）时直接按会员价报价
            if let member = selectedMember {
                priceText = member.level.memberPrice(for: product.price).plainString
            } else {
                priceText = product.price.plainString
            }
            pointsToRedeem = 0
        }
    }

    /// 选了会员后刷新报价：当前是标价（或上一位会员的会员价）时自动换成
    /// 这位会员的会员价；店员已手动改价则不覆盖，界面上有「使用会员价」按钮。
    private func quoteRefresh(_ product: Product) {
        guard let member = selectedMember else { return }
        if price == product.price {
            priceText = member.level.memberPrice(for: product.price).plainString
        }
    }

    private func selectMember(_ member: Member) {
        let previousMember = selectedMember
        selectedMemberID = member.id
        useBalance = true
        pointsToRedeem = 0
        guard let product = selected else { return }
        let previousMemberPrice = previousMember?.level.memberPrice(for: product.price)
        if price == product.price || price == previousMemberPrice {
            priceText = member.level.memberPrice(for: product.price).plainString
        }
    }

    private func clearMember(_ product: Product) {
        // 当前是会员价时恢复标价；手动价保留，店员自己决定
        if let member = selectedMember,
           price == member.level.memberPrice(for: product.price) {
            priceText = product.price.plainString
        }
        selectedMemberID = nil
        useBalance = true
        pointsToRedeem = 0
    }

    private func resetToPicker(clearMember: Bool = true) {
        selected = nil
        quantity = 1
        priceText = ""
        keyword = ""
        pointsToRedeem = 0
        if clearMember {
            // 连续开单的下一单是下一位顾客，会员必须清除，避免挂错人
            selectedMemberID = nil
            useBalance = true
        }
        focus = .search
    }

    private func confirm(_ product: Product) {
        let qty = quantity
        let unitPrice = price
        let when = saleTime
        let backdated = isBackdated
        let memberID = selectedMember?.id
        let paidByBalance = balancePayment
        let redeemedPoints = effectivePointsToRedeem
        let result: Sale? = store.mutate { ledger in
            try ledger.recordSale(
                productID: product.id, quantity: qty, price: unitPrice,
                memberID: memberID, balancePayment: paidByBalance,
                pointsToRedeem: redeemedPoints, at: when
            )
        }
        guard let sale = result else { return }

        let head = backdated ? "已补记到\(PeaDate.friendlyDayLabel(when))：" : "开单成功："
        if let memberName = sale.memberName {
            var parts = ["会员 \(memberName)"]
            if sale.balancePaid > .zero { parts.append("储值 \(sale.balancePaid.formatted)") }
            if sale.pointsRedeemed > 0 { parts.append("抵扣 \(sale.pointsRedeemed) 分") }
            let cash = sale.total - sale.balancePaid
                - MemberRules.redemptionValue(points: sale.pointsRedeemed)
            parts.append("现金 \(cash.formatted)")
            if sale.pointsEarned > 0 { parts.append("得 \(sale.pointsEarned) 分") }
            store.show(
                "\(head)\(sale.name) ×\(qty)，实收 \(sale.total.formatted)（\(parts.joined(separator: "，"))），本单毛利 \(sale.profit.formatted)",
                kind: .success
            )
        } else {
            let suffix = sale.discount.isZero ? "" : "（已优惠 \(sale.discount.formatted)）"
            store.show("\(head)\(sale.name) ×\(qty)，实收 \(sale.total.formatted)\(suffix)，本单毛利 \(sale.profit.formatted)", kind: .success)
        }
        resetToPicker(clearMember: true)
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
