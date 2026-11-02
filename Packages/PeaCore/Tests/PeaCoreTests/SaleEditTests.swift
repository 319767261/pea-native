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

    func testReturnFromOtherSheetStillCapsTotal() throws {
        var (ledger, product, sale) = try fixture()

        // 先在「销售退货」页按商品汇总退了 2 件
        try ledger.recordReturn(key: .product(product.id), quantity: 2, price: 129)

        // 再从流水上把净件数改成 0，只剩 1 件可退，不能超退
        XCTAssertThrowsError(try ledger.editSale(id: sale.id, quantity: 0, price: 129)) { error in
            XCTAssertEqual(error as? LedgerError, .returnExceedsSold(left: 1))
        }
        XCTAssertEqual(ledger.returns.count, 1)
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
