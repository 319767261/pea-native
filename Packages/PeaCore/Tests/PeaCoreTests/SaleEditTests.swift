import XCTest
@testable import PeaCore

/// 成交流水编辑：卖出去两天后顾客退货，从流水上直接改件数。
final class SaleEditTests: XCTestCase {

    /// 一件 129 的衣服，进价 60，库存 10，先卖 3 件
    private func fixture() throws -> (ledger: Ledger, product: Product, sale: Sale) {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "E1", name: "家居服", category: "家居服", price: 129, cost: 60, stock: 10)
        let sale = try ledger.recordSale(productID: product.id, quantity: 3, price: 129, at: TestSupport.date(2026, 10, 1, 10))
        return (ledger, product, sale)
    }

    func testReduceQuantityCreatesBoundReturnAndRestoresStock() throws {
        var (ledger, product, sale) = try fixture()
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 7)

        // 顾客退了 1 件：净成交从 3 改成 2
        let outcome = try ledger.editSale(id: sale.id, quantity: 2, price: 129)

        XCTAssertEqual(outcome.returnedQuantity, 1)
        XCTAssertEqual(outcome.returnRecord?.quantity, 1)
        XCTAssertEqual(outcome.returnRecord?.saleID, sale.id)
        XCTAssertEqual(outcome.returnRecord?.total, Money(129))
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 8)
        // 原始成交记录不动，退货单独留痕
        XCTAssertEqual(ledger.sales.count, 1)
        XCTAssertEqual(ledger.sales[0].quantity, 3)
        XCTAssertEqual(ledger.returns.count, 1)
        XCTAssertEqual(ledger.netQuantity(of: ledger.sales[0]), 2)
    }

    func testReducedQuantityKeepsReportsConsistent() throws {
        var (ledger, _, sale) = try fixture()
        let before = Reporter.stats(for: ledger, in: DayMath.day(containing: sale.time))
        XCTAssertEqual(before.netSale, Money(387))
        XCTAssertEqual(before.returnedQuantity, 0)

        // 退 1 件，退款按原价；退货记在「今天」，销售仍留在 10-01
        let outcome = try ledger.editSale(id: sale.id, quantity: 2, price: 129)
        let returnTime = try XCTUnwrap(outcome.returnRecord?.time)

        let saleDay = Reporter.stats(for: ledger, in: DayMath.day(containing: sale.time))
        let returnDay = Reporter.stats(for: ledger, in: DayMath.day(containing: returnTime))
        XCTAssertEqual(saleDay.saleAmount, Money(387))
        XCTAssertEqual(returnDay.returnAmount, Money(129))
        XCTAssertEqual(returnDay.returnedQuantity, 1)

        let all = Reporter.allTimeStats(for: ledger)
        XCTAssertEqual(all.netSale, Money(258))
        XCTAssertEqual(all.grossProfit, Money(138))
    }

    func testIncreaseQuantityTakesStock() throws {
        var (ledger, product, sale) = try fixture()

        // 原来记漏了 1 件：净成交从 3 改成 4
        let outcome = try ledger.editSale(id: sale.id, quantity: 4, price: 129)

        XCTAssertNil(outcome.returnRecord)
        XCTAssertEqual(ledger.sales[0].quantity, 4)
        XCTAssertEqual(ledger.sales[0].total, Money(516))
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 6)
    }

    func testIncreaseBeyondStockThrows() throws {
        var (ledger, product, sale) = try fixture()

        XCTAssertThrowsError(try ledger.editSale(id: sale.id, quantity: 18, price: 129)) { error in
            XCTAssertEqual(error as? LedgerError, .insufficientStock(available: 7))
        }
        XCTAssertEqual(ledger.sales[0].quantity, 3)
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 7)
    }

    func testChangePriceOnlyRecomputesTotals() throws {
        var (ledger, product, sale) = try fixture()

        _ = try ledger.editSale(id: sale.id, quantity: 3, price: 99)

        XCTAssertEqual(ledger.sales[0].quantity, 3)
        XCTAssertEqual(ledger.sales[0].price, Money(99))
        XCTAssertEqual(ledger.sales[0].total, Money(297))
        XCTAssertEqual(ledger.sales[0].discount, Money(90))
        XCTAssertEqual(ledger.sales[0].profit, Money(297 - 180))
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 7)
        XCTAssertTrue(ledger.returns.isEmpty)
    }

    func testSecondReturnOnSameSaleAccumulates() throws {
        var (ledger, product, sale) = try fixture()

        _ = try ledger.editSale(id: sale.id, quantity: 2, price: 129)
        // 再退一件：净成交 2 → 1
        let second = try ledger.editSale(id: sale.id, quantity: 1, price: 129)

        XCTAssertEqual(second.alreadyReturned, 1)
        XCTAssertEqual(second.returnedQuantity, 1)
        XCTAssertEqual(ledger.returns.count, 2)
        XCTAssertEqual(ledger.returnedQuantity(saleID: sale.id), 2)
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 9)
        XCTAssertEqual(ledger.netQuantity(of: ledger.sales[0]), 1)
    }

    func testReturnAllLeavesNetZero() throws {
        var (ledger, product, sale) = try fixture()

        _ = try ledger.editSale(id: sale.id, quantity: 0, price: 129)

        XCTAssertEqual(ledger.netQuantity(of: ledger.sales[0]), 0)
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 10)
        let all = Reporter.allTimeStats(for: ledger)
        XCTAssertEqual(all.netSale, .zero)
        XCTAssertEqual(all.returnedQuantity, 3)
    }

    /// 整单退掉后顾客又反悔：退货记录应被撤销，件数和库存都回到原样
    func testUndoReturnAllRestoresSale() throws {
        var (ledger, product, sale) = try fixture()

        _ = try ledger.editSale(id: sale.id, quantity: 0, price: 129)
        XCTAssertEqual(ledger.returns.count, 1)
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 10)

        _ = try ledger.editSale(id: sale.id, quantity: 3, price: 129)

        XCTAssertTrue(ledger.returns.isEmpty, "顾客反悔后这笔退货应当消失")
        XCTAssertEqual(ledger.sales[0].quantity, 3, "成交件数保持原样")
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 7, "库存重新扣回")
        XCTAssertEqual(ledger.sales[0].profit, Money(387 - 180))
        XCTAssertEqual(Reporter.allTimeStats(for: ledger).netSale, Money(387))
    }

    /// 只撤销一部分：退 2 件后改回 3 件，只冲掉 1 件退货
    func testUndoPartOfReturnCancelsOnlyDifference() throws {
        var (ledger, product, sale) = try fixture()

        _ = try ledger.editSale(id: sale.id, quantity: 1, price: 129)
        XCTAssertEqual(ledger.returnedQuantity(saleID: sale.id), 2)
        let firstReturn = try XCTUnwrap(ledger.returns.first)

        // 退的那 2 件里，有 1 件顾客又要了
        _ = try ledger.editSale(id: sale.id, quantity: 2, price: 129)

        XCTAssertEqual(ledger.returnedQuantity(saleID: sale.id), 1)
        XCTAssertEqual(ledger.returns.count, 1, "同一笔退货只减件数，不新开记录")
        XCTAssertEqual(ledger.returns[0].id, firstReturn.id)
        XCTAssertEqual(ledger.returns[0].total, Money(129), "退款额随件数一起减")
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 8)
        XCTAssertEqual(ledger.sales[0].quantity, 3)
    }

    /// 退货的货已经卖掉了，撤销时库存不够，应拦住而不是把库存做成负数
    func testUndoReturnFailsWhenStockSoldOut() throws {
        var (ledger, product, sale) = try fixture()

        _ = try ledger.editSale(id: sale.id, quantity: 0, price: 129)
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 10)

        // 退回来的 10 件又卖出 9 件，只剩 1 件
        _ = try ledger.recordSale(productID: product.id, quantity: 9, price: 129)
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 1)

        XCTAssertThrowsError(try ledger.editSale(id: sale.id, quantity: 3, price: 129)) { error in
            XCTAssertEqual(error as? LedgerError, .insufficientStock(available: 1))
        }
        XCTAssertEqual(ledger.returns.count, 1, "抛错后不能留下改了一半的数据")
        XCTAssertEqual(ledger.sales[0].quantity, 3)
    }

    /// 记错日子：整条流水挪到前一天，件数、金额、库存都不受影响，
    /// 只是报表里从原来那天移到目标那天。
    func testMoveSaleToAnotherDay() throws {
        var (ledger, product, sale) = try fixture()
        let from = TestSupport.date(2026, 10, 1, 10)
        let to = TestSupport.date(2026, 9, 30, 19)

        let outcome = try ledger.editSale(id: sale.id, quantity: 3, price: 129, at: to)

        XCTAssertEqual(outcome.sale.time, to)
        XCTAssertEqual(ledger.sales[0].time, to)
        XCTAssertEqual(ledger.sales[0].quantity, 3)
        XCTAssertEqual(ledger.sales[0].total, Money(387))
        XCTAssertEqual(ledger.sales[0].profit, Money(387 - 180))
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 7, "挪日期不动库存")

        let oldDay = Reporter.stats(for: ledger, in: DayMath.day(containing: from))
        let newDay = Reporter.stats(for: ledger, in: DayMath.day(containing: to))
        XCTAssertEqual(oldDay.netSale, Money.zero)
        XCTAssertEqual(newDay.netSale, Money(387))
    }

    /// 挪日期时已经退过货的单：退货记录留在退货当天，成交额整体搬家，净额不变
    func testMoveSaleKeepsItsReturns() throws {
        var (ledger, _, sale) = try fixture()
        _ = try ledger.editSale(id: sale.id, quantity: 2, price: 129)
        let netBefore = Reporter.allTimeStats(for: ledger).netSale
        let profitBefore = Reporter.allTimeStats(for: ledger).grossProfit

        let to = TestSupport.date(2026, 9, 28, 15)
        _ = try ledger.editSale(id: sale.id, quantity: 2, price: 129, at: to)

        XCTAssertEqual(ledger.sales[0].time, to)
        XCTAssertEqual(ledger.returns.count, 1)
        XCTAssertEqual(Reporter.allTimeStats(for: ledger).netSale, netBefore)
        XCTAssertEqual(Reporter.allTimeStats(for: ledger).grossProfit, profitBefore)
    }

    func testChangingPriceAlsoUpdatesEarlierRefunds() throws {
        var (ledger, _, sale) = try fixture()

        _ = try ledger.editSale(id: sale.id, quantity: 2, price: 129)
        XCTAssertEqual(ledger.returns[0].price, Money(129))

        // 发现单价记错了：129 应为 99
        _ = try ledger.editSale(id: sale.id, quantity: 2, price: 99)
        XCTAssertEqual(ledger.sales[0].price, Money(99))
        XCTAssertEqual(ledger.returns[0].price, Money(99))
        XCTAssertEqual(ledger.returns[0].total, Money(99))

        let all = Reporter.allTimeStats(for: ledger)
        XCTAssertEqual(all.netSale, Money(198))
        XCTAssertEqual(all.grossProfit, Money(198 - 120))
    }

    func testEditMissingSaleThrows() throws {
        var (ledger, _, _) = try fixture()
        XCTAssertThrowsError(try ledger.editSale(id: UUID(), quantity: 1, price: 100)) { error in
            XCTAssertEqual(error as? LedgerError, .saleNotFound)
        }
    }

    /// 先在「销售退货」页按商品汇总退 2 件，再从流水上退剩余 1 件：
    /// 汇总退的件数会落到具体成交上，页面看到净成交 1 件，退完为止，不会超退也不会卡死。
    func testReturnFromOtherSheetThenEditReturnsRemainder() throws {
        var (ledger, product, sale) = try fixture()

        try ledger.recordReturn(key: .product(product.id), quantity: 2, price: 129)
        XCTAssertEqual(ledger.netQuantity(of: ledger.sales[0]), 1)

        let outcome = try ledger.editSale(id: sale.id, quantity: 0, price: 129)
        XCTAssertEqual(outcome.returnedQuantity, 1)
        XCTAssertEqual(ledger.returns.reduce(0) { $0 + $1.quantity }, 3)
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 10)
        XCTAssertEqual(ledger.netQuantity(of: ledger.sales[0]), 0)

        // 已经退光，退货池里不再有这件货
        XCTAssertThrowsError(try ledger.recordReturn(key: .product(product.id), quantity: 1, price: 129)) { error in
            XCTAssertEqual(error as? LedgerError, .productNotFound)
        }
    }

    func testBackupKeepsSaleLink() throws {
        var (ledger, _, sale) = try fixture()
        _ = try ledger.editSale(id: sale.id, quantity: 1, price: 129)

        let data = try BackupCodec.encode(ledger)
        let restored = try BackupCodec.decode(data)

        XCTAssertEqual(restored.returns.count, 1)
        XCTAssertEqual(restored.returns[0].saleID, sale.id)
    }

    /// 旧备份没有 saleID 字段，解码后应为 nil，且不能因此丢数据
    func testOldBackupWithoutSaleLinkStillDecodes() throws {
        let json = """
        {
          "products": [],
          "sales": [],
          "returns": [{
            "id": "8B1F0E4C-2C1A-4F9E-9E0B-8A6D6F1C1234",
            "time": "2026-10-03T03:00:00Z",
            "code": "R1",
            "name": "旧退货",
            "category": "内衣",
            "price": "99.00",
            "quantity": 1,
            "total": "99.00",
            "cost": "40.00"
          }],
          "purchases": [],
          "expenses": [],
          "stocktakes": [],
          "categories": ["内衣"],
          "schemaVersion": 3
        }
        """
        let ledger = try BackupCodec.decode(Data(json.utf8))
        XCTAssertEqual(ledger.returns.count, 1)
        XCTAssertNil(ledger.returns[0].saleID)
        XCTAssertEqual(ledger.returns[0].total, Money(99))
    }
}
