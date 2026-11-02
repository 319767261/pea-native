import Foundation

// MARK: - 日期区间

/// 半开区间 `[start, endExclusive)`，避免 23:59:59.999 这类边界扯皮。
public struct DayInterval: Hashable, Sendable {
    public let start: Date
    public let endExclusive: Date

    public init(start: Date, endExclusive: Date) {
        self.start = start
        self.endExclusive = endExclusive
    }

    public func contains(_ date: Date) -> Bool {
        date >= start && date < endExclusive
    }

    /// 用于展示的最后一天（含 23:59:59）
    public var lastMoment: Date { endExclusive.addingTimeInterval(-1) }
}

public enum DateRangePreset: String, CaseIterable, Identifiable, Sendable {
    case today
    case thisWeek
    case thisMonth
    case lastMonth
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .today: return "今日"
        case .thisWeek: return "本周"
        case .thisMonth: return "本月"
        case .lastMonth: return "上月"
        case .custom: return "选日期"
        }
    }
}

public enum DayMath {

    public static func interval(
        for preset: DateRangePreset,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> DayInterval {
        switch preset {
        case .today:
            return day(containing: now, calendar: calendar)
        case .thisWeek:
            // 周一为一周起点，与国内习惯一致
            var mondayCalendar = calendar
            mondayCalendar.firstWeekday = 2
            let startOfToday = mondayCalendar.startOfDay(for: now)
            let weekday = mondayCalendar.component(.weekday, from: startOfToday)
            let offset = (weekday - 2 + 7) % 7
            let start = mondayCalendar.date(byAdding: .day, value: -offset, to: startOfToday) ?? startOfToday
            return DayInterval(start: start, endExclusive: mondayCalendar.date(byAdding: .day, value: 7, to: start) ?? start)
        case .thisMonth:
            let components = calendar.dateComponents([.year, .month], from: now)
            let start = calendar.date(from: components) ?? calendar.startOfDay(for: now)
            let end = calendar.date(byAdding: .month, value: 1, to: start) ?? start
            return DayInterval(start: start, endExclusive: end)
        case .lastMonth:
            let components = calendar.dateComponents([.year, .month], from: now)
            let thisMonthStart = calendar.date(from: components) ?? calendar.startOfDay(for: now)
            let lastMonthEnd = thisMonthStart
            let lastMonthStart = calendar.date(byAdding: .month, value: -1, to: thisMonthStart) ?? thisMonthStart
            return DayInterval(start: lastMonthStart, endExclusive: lastMonthEnd)
        case .custom:
            return day(containing: now, calendar: calendar)
        }
    }

    public static func day(containing date: Date, calendar: Calendar = .current) -> DayInterval {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return DayInterval(start: start, endExclusive: end)
    }

    /// 自定义区间：把两个日期各自归到当天 00:00，结束日包含一整天。
    public static func custom(from: Date, to: Date, calendar: Calendar = .current) -> DayInterval {
        let lower = min(from, to)
        let upper = max(from, to)
        let start = calendar.startOfDay(for: lower)
        let upperDayStart = calendar.startOfDay(for: upper)
        let end = calendar.date(byAdding: .day, value: 1, to: upperDayStart)
            ?? upperDayStart.addingTimeInterval(86_400)
        return DayInterval(start: start, endExclusive: end)
    }

    /// 生成从起点到终点（含）的逐日列表，用于趋势图与日结补全。
    public static func days(in interval: DayInterval, calendar: Calendar = .current) -> [Date] {
        var result: [Date] = []
        var cursor = interval.start
        while cursor < interval.endExclusive {
            result.append(cursor)
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        return result
    }
}

// MARK: - 区间汇总

public struct RangeStats: Hashable, Sendable {
    public var orders: Int = 0
    public var saleAmount: Money = .zero
    public var returnAmount: Money = .zero
    public var soldQuantity: Int = 0
    public var returnedQuantity: Int = 0
    public var cogs: Money = .zero
    public var expense: Money = .zero

    public var netSale: Money { saleAmount - returnAmount }
    public var grossProfit: Money { netSale - cogs }
    public var netProfit: Money { grossProfit - expense }

    public init() {}
}

// MARK: - 单日汇总

public struct DailyStat: Identifiable, Hashable, Sendable {
    public var day: Date
    public var orders: Int = 0
    public var saleAmount: Money = .zero
    public var returnAmount: Money = .zero
    public var returnCount: Int = 0
    public var soldQuantity: Int = 0
    public var returnedQuantity: Int = 0
    public var cogs: Money = .zero
    public var expense: Money = .zero

    public var id: Date { day }
    public var netSale: Money { saleAmount - returnAmount }
    public var grossProfit: Money { netSale - cogs }
    public var netProfit: Money { grossProfit - expense }
    public var hasActivity: Bool { orders > 0 || returnCount > 0 || !expense.isZero }
}

// MARK: - 商品排行

public struct RankRow: Identifiable, Hashable, Sendable {
    public var key: ReturnableKey
    public var productID: UUID?
    public var name: String
    public var category: String
    public var quantity: Int = 0
    public var amount: Money = .zero
    public var cost: Money = .zero

    public var id: ReturnableKey { key }
    public var profit: Money { amount - cost }
}

// MARK: - 报表计算

public enum Reporter {

    /// 区间总账：销售减退货得净销售额，再减成本得毛利，最后减费用得净利。
    public static func stats(for ledger: Ledger, in interval: DayInterval) -> RangeStats {
        var result = RangeStats()
        for sale in ledger.sales where interval.contains(sale.time) {
            result.orders += 1
            result.saleAmount += sale.total
            result.soldQuantity += sale.quantity
            result.cogs += sale.cost * sale.quantity
        }
        for record in ledger.returns where interval.contains(record.time) {
            result.returnAmount += record.total
            result.returnedQuantity += record.quantity
            result.cogs -= record.cost * record.quantity
        }
        for expense in ledger.expenses where interval.contains(expense.time) {
            result.expense += expense.amount
        }
        return result
    }

    /// 全部历史
    public static func allTimeStats(for ledger: Ledger) -> RangeStats {
        var result = RangeStats()
        for sale in ledger.sales {
            result.orders += 1
            result.saleAmount += sale.total
            result.soldQuantity += sale.quantity
            result.cogs += sale.cost * sale.quantity
        }
        for record in ledger.returns {
            result.returnAmount += record.total
            result.returnedQuantity += record.quantity
            result.cogs -= record.cost * record.quantity
        }
        for expense in ledger.expenses {
            result.expense += expense.amount
        }
        return result
    }

    /// 按天聚合，结果按日期倒序；只返回有活动的日子，需要补零请用 `dailySeries`。
    public static func daily(
        for ledger: Ledger,
        in interval: DayInterval,
        calendar: Calendar = .current
    ) -> [DailyStat] {
        var map: [Date: DailyStat] = [:]
        func stat(for date: Date) -> DailyStat {
            let day = calendar.startOfDay(for: date)
            if let existing = map[day] { return existing }
            let fresh = DailyStat(day: day)
            map[day] = fresh
            return fresh
        }

        for sale in ledger.sales where interval.contains(sale.time) {
            let day = calendar.startOfDay(for: sale.time)
            var current = stat(for: sale.time)
            current.orders += 1
            current.saleAmount += sale.total
            current.soldQuantity += sale.quantity
            current.cogs += sale.cost * sale.quantity
            map[day] = current
        }
        for record in ledger.returns where interval.contains(record.time) {
            let day = calendar.startOfDay(for: record.time)
            var current = stat(for: record.time)
            current.returnAmount += record.total
            current.returnCount += 1
            current.returnedQuantity += record.quantity
            current.cogs -= record.cost * record.quantity
            map[day] = current
        }
        for expense in ledger.expenses where interval.contains(expense.time) {
            let day = calendar.startOfDay(for: expense.time)
            var current = stat(for: expense.time)
            current.expense += expense.amount
            map[day] = current
        }

        return map.values.sorted { $0.day > $1.day }
    }

    /// 补齐空白天，用于折柱图：返回从早到晚的连续序列。
    public static func dailySeries(
        for ledger: Ledger,
        in interval: DayInterval,
        calendar: Calendar = .current
    ) -> [DailyStat] {
        let existing = Dictionary(uniqueKeysWithValues: daily(for: ledger, in: interval, calendar: calendar).map { ($0.day, $0) })
        return DayMath.days(in: interval, calendar: calendar).map { day in
            existing[day] ?? DailyStat(day: day)
        }
    }

    /// 商品排行：销量 / 销售额 / 毛利，退货按当时的成本冲减。
    public static func ranking(for ledger: Ledger, in interval: DayInterval) -> [RankRow] {
        var map: [ReturnableKey: RankRow] = [:]

        for sale in ledger.sales where interval.contains(sale.time) {
            let key: ReturnableKey = sale.productID.map { .product($0) } ?? .code(sale.code)
            var row = map[key] ?? RankRow(key: key, productID: sale.productID, name: sale.name, category: sale.category)
            row.quantity += sale.quantity
            row.amount += sale.total
            row.cost += sale.cost * sale.quantity
            map[key] = row
        }
        for record in ledger.returns where interval.contains(record.time) {
            let key: ReturnableKey = record.productID.map { .product($0) } ?? .code(record.code)
            // 这一区间里只退了货、没有卖出时，也要留一行负数，
            // 否则排行的销量/金额和上面的总账对不上（例如 11 月退 10 月的货）。
            var row = map[key] ?? RankRow(
                key: key,
                productID: record.productID,
                name: record.name,
                category: record.category
            )
            row.quantity -= record.quantity
            row.amount -= record.total
            row.cost -= record.cost * record.quantity
            map[key] = row
        }

        return map.values.sorted { lhs, rhs in
            if lhs.quantity == rhs.quantity { return lhs.amount > rhs.amount }
            return lhs.quantity > rhs.quantity
        }
    }

    /// 最近 N 天（含今天）的序列，用于首页趋势条。
    public static func recentDays(
        for ledger: Ledger,
        count: Int,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> [DailyStat] {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -(max(1, count) - 1), to: today) ?? today
        let interval = DayInterval(
            start: start,
            endExclusive: calendar.date(byAdding: .day, value: 1, to: today) ?? today
        )
        return dailySeries(for: ledger, in: interval, calendar: calendar)
    }
}
