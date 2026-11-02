import XCTest
@testable import PeaCore

/// 退货链路的诊断用例：先把可疑场景的实际数值打出来，确认是真 bug 还是误读。
/// 这些用例断言的是「应该正确的结果」，跑红即证明有问题。
final class ReturnAuditTests: XCTestCase {

    private func money(_ d: Decimal) -> Money { Money(d) }

    // MARK: 1. 与「销售退货」页混用后，流水页还能不能退掉剩下的件数

    func testEditSaleAfterAggregateReturnCanStillReturnRemainder() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "A1", name: "衬衫", category: "上装", price: 100, cost: 40, stock: 10)
        let sale = try ledger.recordSale(productID: product.id, quantity: 3, price: 100, at: TestSupport.date(2026, 10, 1, 10))

        // 顾客先在「销售退货」页按商品汇总退了 2 件（没有绑定流水）
        try ledger.recordReturn(key: .product(product.id), quantity: 2, price: 100)

        // 现在这单实际只剩 1 件可退，从流水上把净件数改成 0
        XCTAssertEqual(ledger.netQuantity(of: ledger.sales[0]), 1, "汇总退掉的 2 件也算在这条流水上")

        let outcome = try ledger.editSale(id: sale.id, quantity: 0, price: 100)
        print("【1】outcome.returnedQuantity =", outcome.returnedQuantity, "总退货件数 =", ledger.returns.reduce(0) { $0 + $1.quantity })
        XCTAssertEqual(ledger.returns.reduce(0) { $0 + $1.quantity }, 3, "卖 3 件最多退 3 件")
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 10, "3 件全退回后库存应回到 10")
    }

    // MARK: 2. 两次进货成本不同，从退货页退到清空，成本冲减是否还对得上

    func testAggregateReturnCostMatchesActualCogs() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "B1", name: "裤子", category: "下装", price: 200, cost: 10, stock: 0)

        try ledger.recordPurchase(productID: product.id, quantity: 1, cost: 10, at: TestSupport.date(2026, 9, 1, 9))
        _ = try ledger.recordSale(productID: product.id, quantity: 1, price: 200, at: TestSupport.date(2026, 9, 2, 10))

        try ledger.recordPurchase(productID: product.id, quantity: 1, cost: 30, at: TestSupport.date(2026, 9, 3, 9))
        _ = try ledger.recordSale(productID: product.id, quantity: 1, price: 200, at: TestSupport.date(2026, 9, 4, 10))

        // 两件全退（退货页按商品汇总，用最近一次成本 30）
        try ledger.recordReturn(key: .product(product.id), quantity: 2, price: 200)

        let all = Reporter.allTimeStats(for: ledger)
        print("【2】cogs =", all.cogs, "grossProfit =", all.grossProfit, "netSale =", all.netSale)
        XCTAssertEqual(all.cogs, .zero, "货全退光了，成本净额应为 0")
        XCTAssertEqual(all.grossProfit, .zero, "卖多少退多少，毛利应为 0")
    }

    // MARK: 3. 退货发生在另一个统计区间，商品排行是否还反映这笔退货

    func testRankingReflectsReturnInLaterRange() throws {
        var ledger = Ledger.empty
        _ = try ledger.addProduct(code: "C1", name: "外套", category: "外套", price: 300, cost: 100, stock: 5)
        let product = ledger.products[0]
        _ = try ledger.recordSale(productID: product.id, quantity: 1, price: 300, at: TestSupport.date(2026, 10, 5, 10))
        try ledger.recordReturn(key: .product(product.id), quantity: 1, price: 300, at: TestSupport.date(2026, 11, 2, 10))

        let novRange = DayMath.custom(from: TestSupport.date(2026, 11, 1, 0), to: TestSupport.date(2026, 11, 30, 0))
        let stats = Reporter.stats(for: ledger, in: novRange)
        let rows = Reporter.ranking(for: ledger, in: novRange)
        print("【3】11 月 returnAmount =", stats.returnAmount, "排行行数 =", rows.count)

        XCTAssertEqual(stats.returnAmount, money(300))
        XCTAssertEqual(rows.map(\.quantity).reduce(0, +), -1, "11 月退的这 1 件应在排行里体现为 -1")
    }

    // MARK: 4. 退货后 sale.profit 是否还会被首页当成当前毛利

    func testSaleProfitReflectsReturn() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "D1", name: "卫衣", category: "上装", price: 200, cost: 80, stock: 10)
        let sale = try ledger.recordSale(productID: product.id, quantity: 2, price: 200, at: TestSupport.date(2026, 10, 1, 10))
        _ = try ledger.editSale(id: sale.id, quantity: 1, price: 200)

        let stored = ledger.sales[0]
        let realProfit = Reporter.allTimeStats(for: ledger).grossProfit
        print("【4】sale.profit =", stored.profit, "真实毛利 =", realProfit)
        XCTAssertEqual(stored.profit, realProfit, "流水上的毛利应等于扣掉退货后的真实毛利")
    }

    // MARK: 5. 退了又改回来，成交件数会不会越改越多

    func testReturnThenRestoreKeepsSaleQuantity() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "E1", name: "毛衣", category: "上装", price: 100, cost: 50, stock: 10)
        let sale = try ledger.recordSale(productID: product.id, quantity: 2, price: 100, at: TestSupport.date(2026, 10, 1, 10))

        _ = try ledger.editSale(id: sale.id, quantity: 1, price: 100)   // 退 1
        _ = try ledger.editSale(id: sale.id, quantity: 2, price: 100)   // 顾客又说不退了

        print("【5】sale.quantity =", ledger.sales[0].quantity, "已退 =", ledger.returnedQuantity(saleID: sale.id), "库存 =", ledger.product(id: product.id)?.stock ?? -1)
        XCTAssertEqual(ledger.sales[0].quantity, 2, "成交件数不应因一次退一次恢复而变成 3")
        XCTAssertEqual(ledger.returnedQuantity(saleID: sale.id), 0, "顾客反悔后那笔退货应当撤销")
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 8)
    }

    // MARK: 6. 汇总退货之后再改单价，那笔退款会不会跟着改

    func testPriceEditUpdatesAggregateReturn() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "F1", name: "裙子", category: "下装", price: 300, cost: 100, stock: 10)
        let sale = try ledger.recordSale(productID: product.id, quantity: 3, price: 300, at: TestSupport.date(2026, 10, 1, 10))
        try ledger.recordReturn(key: .product(product.id), quantity: 1, price: 300)

        _ = try ledger.editSale(id: sale.id, quantity: 2, price: 250)

        let all = Reporter.allTimeStats(for: ledger)
        print("【6】销售合计 =", ledger.sales[0].total, "退款合计 =", ledger.returns.reduce(Money.zero) { $0 + $1.total }, "净销售 =", all.netSale)
        XCTAssertEqual(all.netSale, money(500), "3 件按 250 卖、退 1 件也按 250 退，净应收 500")
    }
}
