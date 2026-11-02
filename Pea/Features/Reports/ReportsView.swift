import SwiftUI
import Charts
import PeaCore

struct ReportsView: View {
    @Environment(AppStore.self) private var store

    @State private var preset: DateRangePreset = .thisMonth
    @State private var customRange: (from: Date, to: Date)?
    @State private var mode: ReportMode = .daily
    @State private var flow: FlowKind = .sale
    @State private var calendarPresented = false
    @State private var expandedDays: Set<Date> = []
    /// 点开流水里的某一条成交去编辑（改件数、改价、退货）
    @State private var editingSale: Sale?
    /// 从「退货」流水点进来时，记住那笔退货的时间，编辑页里标一行，别让人以为看错了单
    @State private var editingReturnTime: Date?

    enum ReportMode: String, CaseIterable, Identifiable {
        case daily = "日结"
        case flow = "流水"
        case rank = "排行"
        var id: String { rawValue }
    }

    enum FlowKind: String, CaseIterable, Identifiable {
        case sale = "销售"
        case returning = "退货"
        case purchase = "进货"
        case expense = "费用"
        var id: String { rawValue }
    }

    private var interval: DayInterval {
        if preset == .custom, let custom = customRange {
            return DayMath.custom(from: custom.from, to: custom.to)
        }
        return DayMath.interval(for: preset)
    }

    private var stats: RangeStats { Reporter.stats(for: store.ledger, in: interval) }
    private var days: [DailyStat] { Reporter.daily(for: store.ledger, in: interval) }
    private var series: [DailyStat] { Reporter.dailySeries(for: store.ledger, in: interval) }
    private var ranking: [RankRow] { Reporter.ranking(for: store.ledger, in: interval) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    rangeBar
                    summaryCard

                    Picker("视图", selection: $mode) {
                        ForEach(ReportMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    switch mode {
                    case .daily: dailySection
                    case .flow: flowSection
                    case .rank: rankSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle("报表")
            .sheet(item: $editingSale) { sale in
                SaleEditSheet(saleID: sale.id, returnTime: editingReturnTime)
            }
            .sheet(isPresented: $calendarPresented) {
                ReportCalendarSheet(
                    initialFrom: interval.start,
                    initialTo: interval.lastMoment
                ) { from, to in
                    customRange = (from, to)
                    preset = .custom
                }
            }
        }
        .onAppear { consumeJump() }
        .onChange(of: store.jump) { _, _ in consumeJump() }
    }

    /// 「我的」页点流水/费用时跳到这里：切到流水视图、对应类型，区间放到全部历史，
    /// 否则统计格说 2 条、报表默认本月却显示 0 条，口径就对不上。
    private func consumeJump() {
        guard let jump = store.jump else { return }
        switch jump.target {
        case .reportSales:
            mode = .flow
            flow = .sale
            showAllTime()
            store.jump = nil
        case .reportExpenses:
            mode = .flow
            flow = .expense
            showAllTime()
            store.jump = nil
        case .reportTodayReturns:
            // 首页那个「退货 N 件」说的是今天，所以区间也钉在今天，
            // 列表条数和点数得上；不跟着上一屏留下的区间走。
            mode = .flow
            flow = .returning
            customRange = nil
            preset = .today
            store.jump = nil
        case .productsAll, .productsLowStock:
            break   // 商品页自己消费
        }
    }

    private func showAllTime() {
        let dates = store.ledger.sales.map(\.time)
            + store.ledger.returns.map(\.time)
            + store.ledger.purchases.map(\.time)
            + store.ledger.expenses.map(\.time)
        let start = dates.min() ?? Date.now
        customRange = (start, Date.now)
        preset = .custom
    }

    // MARK: 区间

    private var rangeBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DateRangePreset.allCases.filter { $0 != .custom }) { item in
                    chip(item.title, active: preset == item) {
                        withAnimation(.snappy) { preset = item }
                    }
                }
                chip(preset == .custom ? rangeTitle : "选日期", active: preset == .custom, icon: "calendar") {
                    calendarPresented = true
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var rangeTitle: String {
        guard let custom = customRange else { return "选日期" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M.d"
        return "\(formatter.string(from: custom.from))~\(formatter.string(from: custom.to))"
    }

    private func chip(_ title: String, active: Bool, icon: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).font(.system(size: 11, weight: .medium)) }
                Text(title)
            }
            .font(.system(size: 13, weight: active ? .semibold : .regular))
            .foregroundStyle(active ? .white : PeaTheme.ink)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(
                active ? AnyShapeStyle(PeaTheme.primaryGradient) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(PeaTheme.line, lineWidth: active ? 0 : 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: 汇总

    private var summaryCard: some View {
        PeaCard {
            VStack(spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("净销售额").font(.system(size: 12)).foregroundStyle(PeaTheme.muted)
                        AmountText(money: stats.netSale, size: 28, color: PeaTheme.ink)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("净利").font(.system(size: 12)).foregroundStyle(PeaTheme.muted)
                        Text(stats.netProfit.formatted)
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(stats.netProfit.isNegative ? PeaTheme.danger : PeaTheme.primaryDark)
                            .monospacedDigit()
                    }
                }

                Divider()

                HStack(spacing: 0) {
                    metric("单量", "\(stats.orders)")
                    metric("件数", "\(stats.soldQuantity)")
                    metric("毛利", stats.grossProfit.compactFormatted)
                    metric("费用", stats.expense.compactFormatted)
                }
            }
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.system(size: 10)).foregroundStyle(PeaTheme.muted)
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(PeaTheme.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 日结

    private var dailySection: some View {
        VStack(spacing: 12) {
            if !series.isEmpty {
                PeaCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("区间走势").font(.system(size: 13, weight: .semibold))
                        Chart(series) { day in
                            BarMark(
                                x: .value("日期", day.day, unit: .day),
                                y: .value("净销售", NSDecimalNumber(decimal: day.netSale.amount).doubleValue)
                            )
                            .foregroundStyle(PeaTheme.primaryGradient)
                            .cornerRadius(3)
                        }
                        .chartXAxis {
                            AxisMarks(values: .automatic(desiredCount: 6)) { _ in
                                AxisGridLine().foregroundStyle(PeaTheme.line)
                                AxisValueLabel(format: .dateTime.month(.defaultDigits).day())
                                    .foregroundStyle(PeaTheme.muted)
                            }
                        }
                        .chartYAxis {
                            AxisMarks(position: .leading) { _ in
                                AxisGridLine().foregroundStyle(PeaTheme.line)
                                AxisValueLabel().foregroundStyle(PeaTheme.muted)
                            }
                        }
                        .frame(height: 150)
                    }
                }
            }

            PeaCard(padding: 0) {
                VStack(spacing: 0) {
                    if days.isEmpty {
                        Text("这段时间还没有记账")
                            .font(.system(size: 13))
                            .foregroundStyle(PeaTheme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    } else {
                        ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                            if index > 0 { Divider().padding(.leading, 14) }
                            dayRow(day)
                        }
                    }
                }
            }
        }
    }

    private func dayRow(_ day: DailyStat) -> some View {
        let isExpanded = expandedDays.contains(day.day)
        return VStack(spacing: 8) {
            Button {
                withAnimation(.snappy) {
                    if isExpanded { expandedDays.remove(day.day) } else { expandedDays.insert(day.day) }
                }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(PeaDate.dayLabel(day.day))
                                .font(.system(size: 14, weight: .semibold))
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(PeaTheme.muted)
                        }
                        Text("\(day.orders) 单 · \(day.soldQuantity) 件" + (day.returnCount > 0 ? " · 退 \(day.returnCount) 笔" : ""))
                            .font(.system(size: 11))
                            .foregroundStyle(PeaTheme.muted)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(day.netSale.formatted)
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text("净利 \(day.netProfit.formatted)")
                            .font(.system(size: 11))
                            .foregroundStyle(day.netProfit.isNegative ? PeaTheme.danger : PeaTheme.muted)
                            .monospacedDigit()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !day.expense.isZero && !isExpanded {
                HStack {
                    Text("费用 \(day.expense.formatted)")
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.warning)
                    Spacer()
                }
            }

            if isExpanded {
                dayDetail(day)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    /// 当天明细：销售 / 退货 / 进货 / 费用四段，与网页版日结一致
    private func dayDetail(_ day: DailyStat) -> some View {
        let interval = DayMath.day(containing: day.day)
        let sales = store.ledger.sales.filter { interval.contains($0.time) }.sorted { $0.time > $1.time }
        let returns = store.ledger.returns.filter { interval.contains($0.time) }.sorted { $0.time > $1.time }
        let purchases = store.ledger.purchases.filter { interval.contains($0.time) }.sorted { $0.time > $1.time }
        let expenses = store.ledger.expenses.filter { interval.contains($0.time) }.sorted { $0.time > $1.time }

        return VStack(alignment: .leading, spacing: 10) {
            divider
            if !sales.isEmpty {
                detailSection("销售", rows: sales.map { sale in
                    DetailRow(
                        title: sale.name,
                        detail: "×\(sale.quantity)",
                        amount: sale.total.formatted,
                        tint: PeaTheme.ink,
                        sale: sale
                    )
                })
            }
            if !returns.isEmpty {
                detailSection("退货", rows: returns.map { record in
                    DetailRow(title: record.name, detail: "×\(record.quantity)", amount: "−\(record.total.formatted)", tint: PeaTheme.warning)
                })
            }
            if !purchases.isEmpty {
                detailSection("进货", rows: purchases.map { record in
                    DetailRow(title: record.name, detail: "×\(record.quantity)", amount: "−\(record.total.formatted)", tint: PeaTheme.success)
                })
            }
            if !expenses.isEmpty {
                detailSection("费用", rows: expenses.map { expense in
                    DetailRow(
                        title: expense.note.isEmpty ? expense.category : "\(expense.category) · \(expense.note)",
                        detail: "",
                        amount: "−\(expense.amount.formatted)",
                        tint: PeaTheme.warning
                    )
                })
            }
            if sales.isEmpty && returns.isEmpty && purchases.isEmpty && expenses.isEmpty {
                Text("这天没有记账")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
            }
        }
    }

    private var divider: some View {
        Divider().background(PeaTheme.line)
    }

    private struct DetailRow {
        var title: String
        var detail: String
        var amount: String
        var tint: Color
        /// 销售那几行可以点开编辑
        var sale: Sale? = nil
    }

    private func detailSection(_ title: String, rows: [DetailRow]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(PeaTheme.muted)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                if let sale = row.sale {
                    Button {
                        editingSale = sale
                    } label: {
                        detailRow(row)
                    }
                    .buttonStyle(.plain)
                } else {
                    detailRow(row)
                }
            }
        }
    }

    private func detailRow(_ row: DetailRow) -> some View {
        HStack(spacing: 6) {
            Text(row.title)
                .font(.system(size: 12))
                .foregroundStyle(PeaTheme.ink)
                .lineLimit(1)
            if !row.detail.isEmpty {
                Text(row.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
            }
            Spacer(minLength: 6)
            Text(row.amount)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(row.tint)
                .monospacedDigit()
            if row.sale != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(PeaTheme.muted.opacity(0.55))
            }
        }
        .contentShape(Rectangle())
    }

    // MARK: 流水

    private var flowSection: some View {
        VStack(spacing: 12) {
            Picker("类型", selection: $flow) {
                ForEach(FlowKind.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            PeaCard(padding: 0) {
                VStack(spacing: 0) {
                    let rows = flowRows
                    if rows.isEmpty {
                        Text("\(preset == .today ? "今天" : "所选区间内")没有\(flow.rawValue)流水")
                            .font(.system(size: 13))
                            .foregroundStyle(PeaTheme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    } else {
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                            if index > 0 { Divider().padding(.leading, 14) }
                            if let sale = row.sale {
                                Button {
                                    editingReturnTime = row.returnTime
                                    editingSale = sale
                                } label: {
                                    flowRow(row)
                                }
                                .buttonStyle(.plain)
                            } else {
                                flowRow(row)
                            }
                        }
                    }
                }
            }
        }
    }

    private func flowRow(_ row: FlowRow) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(row.title)
                        .font(.system(size: 14, weight: .medium))
                        .lineLimit(1)
                    if row.returned > 0 {
                        Text("已退 \(row.returned)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(PeaTheme.warning)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(PeaTheme.warningSoft, in: Capsule())
                    }
                }
                Text(row.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(row.amount)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(row.tint)
                .monospacedDigit()
            if row.sale != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(PeaTheme.muted.opacity(0.55))
                    .padding(.top, 3)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private struct FlowRow {
        var title: String
        var subtitle: String
        var amount: String
        var tint: Color
        /// 只有销售和退货能点开编辑，进货、费用留空
        var sale: Sale? = nil
        /// 这条成交已经退了几件
        var returned: Int = 0
        /// 退货行才有：那笔退货的发生时间
        var returnTime: Date? = nil
    }

    private var flowRows: [FlowRow] {
        switch flow {
        case .sale:
            return store.ledger.sales
                .filter { interval.contains($0.time) }
                .sorted { $0.time > $1.time }
                .map { sale in
                    FlowRow(
                        title: sale.name,
                        subtitle: "\(PeaDate.compactDayTimeLabel(sale.time)) · \(sale.code) · \(sale.price.formatted)×\(sale.quantity)",
                        amount: sale.total.formatted,
                        tint: PeaTheme.ink,
                        sale: sale,
                        returned: store.ledger.returnedQuantity(saleID: sale.id)
                    )
                }
        case .returning:
            return store.ledger.returns
                .filter { interval.contains($0.time) }
                .sorted { $0.time > $1.time }
                .map { record in
                    FlowRow(
                        title: record.name,
                        subtitle: "\(PeaDate.compactDayTimeLabel(record.time)) · \(record.code) · 退 \(record.quantity) 件",
                        amount: "−\(record.total.formatted)",
                        tint: PeaTheme.warning,
                        sale: record.saleID.flatMap { id in
                            store.ledger.sales.first { $0.id == id }
                        },
                        returnTime: record.time
                    )
                }
        case .purchase:
            return store.ledger.purchases
                .filter { interval.contains($0.time) }
                .sorted { $0.time > $1.time }
                .map { record in
                    FlowRow(
                        title: record.name,
                        subtitle: "\(PeaDate.compactDayTimeLabel(record.time)) · 进价 \(record.cost.formatted)×\(record.quantity)",
                        amount: "−\(record.total.formatted)",
                        tint: PeaTheme.success
                    )
                }
        case .expense:
            return store.ledger.expenses
                .filter { interval.contains($0.time) }
                .sorted { $0.time > $1.time }
                .map { expense in
                    FlowRow(
                        title: expense.note.isEmpty ? expense.category : "\(expense.category) · \(expense.note)",
                        subtitle: PeaDate.compactDayTimeLabel(expense.time),
                        amount: "−\(expense.amount.formatted)",
                        tint: PeaTheme.warning
                    )
                }
        }
    }

    // MARK: 排行

    private var rankSection: some View {
        PeaCard(padding: 0) {
            VStack(spacing: 0) {
                if ranking.isEmpty {
                    Text("这段时间还没有成交")
                        .font(.system(size: 13))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                } else {
                    ForEach(Array(ranking.enumerated()), id: \.element.id) { index, row in
                        if index > 0 { Divider().padding(.leading, 14) }
                        HStack(spacing: 10) {
                            Text("\(index + 1)")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(index < 3 ? PeaTheme.primaryDark : PeaTheme.muted)
                                .frame(width: 22)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(row.name)
                                    .font(.system(size: 14, weight: .medium))
                                    .lineLimit(1)
                                Text(row.quantity < 0
                                     ? "[\(row.category)] 退 \(-row.quantity) 件"
                                     : "[\(row.category)] 销 \(row.quantity) 件")
                                    .font(.system(size: 11))
                                    .foregroundStyle(row.quantity < 0 ? PeaTheme.warning : PeaTheme.muted)
                            }
                            Spacer(minLength: 8)
                            VStack(alignment: .trailing, spacing: 3) {
                                Text(row.amount.formatted)
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                Text("毛利 \(row.profit.formatted)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(PeaTheme.muted)
                                    .monospacedDigit()
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                }
            }
        }
    }
}
