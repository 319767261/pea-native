import XCTest
@testable import PeaCore

final class ReportingTests: XCTestCase {

    /// 10-01 卖 2 件 @100（成本 40），10-02 退 1 件，10-02 记房租 300
    private func makeLedger() throws -> (Ledger, UUID) {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(
            code: "P1", name: "家居服", category: "家居服",
            price: 100, cost: 40, stock: 20,
            at: TestSupport.date(2026, 9, 30)
        )
        _ = try ledger.recordSale(
            productID: product.id, quantity: 2, price: 100,
            at: TestSupport.date(2026, 10, 1, 10)
        )
        _ = try ledger.recordReturn(
            key: .product(product.id), quantity: 1, price: 100,
            at: TestSupport.date(2026, 10, 2, 11)
        )
        _ = try ledger.recordExpense(
            category: "房租", amount: 300,
            at: TestSupport.date(2026, 10, 2, 9)
        )
        return (ledger, product.id)
    }

    func testRangeStatsNetsReturnsAndCosts() throws {
        let (ledger, _) = try makeLedger()
        let interval = DayInterval(
            start: TestSupport.date(2026, 10, 1, 0),
            endExclusive: TestSupport.date(2026, 10, 3, 0)
        )
        let stats = Reporter.stats(for: ledger, in: interval)

        XCTAssertEqual(stats.orders, 1)
        XCTAssertEqual(stats.saleAmount, Money(200))
        XCTAssertEqual(stats.returnAmount, Money(100))
        XCTAssertEqual(stats.netSale, Money(100))
        XCTAssertEqual(stats.soldQuantity, 2)
        XCTAssertEqual(stats.returnedQuantity, 1)
        // 成本 40×2 − 40×1 = 40
        XCTAssertEqual(stats.cogs, Money(40))
        XCTAssertEqual(stats.grossProfit, Money(60))
        XCTAssertEqual(stats.expense, Money(300))
        XCTAssertEqual(stats.netProfit, Money(-240))
    }

    func testDailyGroupsByLocalDay() throws {
        let (ledger, _) = try makeLedger()
        let interval = DayInterval(
            start: TestSupport.date(2026, 10, 1, 0),
            endExclusive: TestSupport.date(2026, 10, 3, 0)
        )
        let days = Reporter.daily(for: ledger, in: interval, calendar: TestSupport.calendar)

        XCTAssertEqual(days.count, 2)
        // 倒序：10-02 在前
        XCTAssertEqual(days[0].day, TestSupport.date(2026, 10, 2, 0))
        XCTAssertEqual(days[0].returnAmount, Money(100))
        XCTAssertEqual(days[0].expense, Money(300))
        // 净销售 −100，成本因退货冲减 −40，毛利 = −100 −(−40) = −60，再减 300 费用
        XCTAssertEqual(days[0].netProfit, Money(-360))

        XCTAssertEqual(days[1].saleAmount, Money(200))
        XCTAssertEqual(days[1].grossProfit, Money(120))
    }

    func testDailySeriesFillsEmptyDays() throws {
        let (ledger, _) = try makeLedger()
        let interval = DayInterval(
            start: TestSupport.date(2026, 10, 1, 0),
            endExclusive: TestSupport.date(2026, 10, 5, 0)
        )
        let series = Reporter.dailySeries(for: ledger, in: interval, calendar: TestSupport.calendar)

        XCTAssertEqual(series.count, 4)
        XCTAssertEqual(series.map(\.day), [
            TestSupport.date(2026, 10, 1, 0),
            TestSupport.date(2026, 10, 2, 0),
            TestSupport.date(2026, 10, 3, 0),
            TestSupport.date(2026, 10, 4, 0)
        ])
        XCTAssertFalse(series[2].hasActivity)
        XCTAssertTrue(series[0].hasActivity)
    }

    func testRankingNetsReturns() throws {
        let (ledger, _) = try makeLedger()
        let interval = DayInterval(
            start: TestSupport.date(2026, 10, 1, 0),
            endExclusive: TestSupport.date(2026, 10, 3, 0)
        )
        let rows = Reporter.ranking(for: ledger, in: interval)

        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].quantity, 1)        // 2 卖 − 1 退
        XCTAssertEqual(rows[0].amount, Money(100))
        XCTAssertEqual(rows[0].cost, Money(40))
        XCTAssertEqual(rows[0].profit, Money(60))
    }

    func testRankingSortsByQuantityThenAmount() throws {
        var ledger = Ledger.empty
        let a = try ledger.addProduct(code: "A", name: "甲", category: "内衣", price: 50, cost: 20, stock: 100)
        let b = try ledger.addProduct(code: "B", name: "乙", category: "内衣", price: 80, cost: 30, stock: 100)
        _ = try ledger.recordSale(productID: a.id, quantity: 3, price: 50, at: TestSupport.date(2026, 10, 1))
        _ = try ledger.recordSale(productID: b.id, quantity: 5, price: 80, at: TestSupport.date(2026, 10, 1))

        let rows = Reporter.ranking(
            for: ledger,
            in: DayInterval(start: TestSupport.date(2026, 10, 1, 0), endExclusive: TestSupport.date(2026, 10, 2, 0))
        )
        XCTAssertEqual(rows.map(\.name), ["乙", "甲"])
    }

    func testPresetWeekStartsOnMonday() {
        // 2026-11-02 是周一
        let monday = TestSupport.date(2026, 11, 2, 9)
        let interval = DayMath.interval(for: .thisWeek, now: monday, calendar: TestSupport.calendar)
        XCTAssertEqual(interval.start, TestSupport.date(2026, 11, 2, 0))
        XCTAssertEqual(interval.endExclusive, TestSupport.date(2026, 11, 9, 0))

        // 周日应归到同一周的周一
        let sunday = TestSupport.date(2026, 11, 8, 22)
        let sundayInterval = DayMath.interval(for: .thisWeek, now: sunday, calendar: TestSupport.calendar)
        XCTAssertEqual(sundayInterval.start, TestSupport.date(2026, 11, 2, 0))
    }

    func testPresetMonthAndLastMonth() {
        let now = TestSupport.date(2026, 11, 15, 10)
        let month = DayMath.interval(for: .thisMonth, now: now, calendar: TestSupport.calendar)
        XCTAssertEqual(month.start, TestSupport.date(2026, 11, 1, 0))
        XCTAssertEqual(month.endExclusive, TestSupport.date(2026, 12, 1, 0))

        let last = DayMath.interval(for: .lastMonth, now: now, calendar: TestSupport.calendar)
        XCTAssertEqual(last.start, TestSupport.date(2026, 10, 1, 0))
        XCTAssertEqual(last.endExclusive, TestSupport.date(2026, 11, 1, 0))
        // 10 月有 31 天
        XCTAssertEqual(DayMath.days(in: last, calendar: TestSupport.calendar).count, 31)
    }

    func testCustomRangeIncludesWholeEndDay() {
        let interval = DayMath.custom(
            from: TestSupport.date(2026, 10, 3, 15),
            to: TestSupport.date(2026, 10, 5, 8),
            calendar: TestSupport.calendar
        )
        XCTAssertEqual(interval.start, TestSupport.date(2026, 10, 3, 0))
        XCTAssertEqual(interval.endExclusive, TestSupport.date(2026, 10, 6, 0))
        XCTAssertTrue(interval.contains(TestSupport.date(2026, 10, 5, 23, 59)))
        XCTAssertFalse(interval.contains(TestSupport.date(2026, 10, 6, 0)))
    }

    func testRecentDaysReturnsContinuousSeries() throws {
        let (ledger, _) = try makeLedger()
        let series = Reporter.recentDays(
            for: ledger,
            count: 7,
            now: TestSupport.date(2026, 10, 3, 12),
            calendar: TestSupport.calendar
        )
        XCTAssertEqual(series.count, 7)
        XCTAssertEqual(series.last?.day, TestSupport.date(2026, 10, 3, 0))
        XCTAssertEqual(series.first?.day, TestSupport.date(2026, 9, 27, 0))
    }

    func testEmptyLedgerStatsAreZero() {
        let stats = Reporter.allTimeStats(for: .empty)
        XCTAssertEqual(stats.orders, 0)
        XCTAssertTrue(stats.netSale.isZero)
        XCTAssertTrue(stats.netProfit.isZero)
    }
}
