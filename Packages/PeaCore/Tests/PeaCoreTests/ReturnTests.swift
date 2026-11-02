import XCTest
@testable import PeaCore

final class ReturnTests: XCTestCase {

    func testReturnPoolOnlyContainsSoldItems() throws {
        var ledger = Ledger.empty
        let sold = try ledger.addProduct(code: "R1", name: "已卖出", category: "家居服", price: 100, cost: 40, stock: 10)
        _ = try ledger.addProduct(code: "R2", name: "从未卖出", category: "家居服", price: 200, cost: 80, stock: 10)
        _ = try ledger.recordSale(productID: sold.id, quantity: 2, price: 100)

        let pool = ledger.returnableItems()
        XCTAssertEqual(pool.count, 1)
        XCTAssertEqual(pool[0].name, "已卖出")
        XCTAssertEqual(pool[0].sold, 2)
        XCTAssertEqual(pool[0].left, 2)
    }

    func testReturnRestoresStockAndReducesLeft() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "R3", name: "睡衣", category: "睡衣", price: 199, cost: 90, stock: 5)
        _ = try ledger.recordSale(productID: product.id, quantity: 3, price: 199)
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 2)

        let key = ReturnableKey.product(product.id)
        let records = try ledger.recordReturn(key: key, quantity: 2, price: 199)
        XCTAssertEqual(records.count, 1)
        let record = try XCTUnwrap(records.first)

        XCTAssertEqual(record.total, Money(398))
        XCTAssertEqual(record.cost, Money(90))
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 4)
        XCTAssertEqual(ledger.returnableItems().first?.left, 1)
    }

    func testReturnCannotExceedSoldQuantity() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "R4", name: "浴袍", category: "家居服", price: 120, cost: 50, stock: 5)
        _ = try ledger.recordSale(productID: product.id, quantity: 1, price: 120)

        let key = ReturnableKey.product(product.id)
        XCTAssertThrowsError(try ledger.recordReturn(key: key, quantity: 2, price: 120)) { error in
            XCTAssertEqual(error as? LedgerError, .returnExceedsSold(left: 1))
        }
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 4)
    }

    /// 汇总退货按「先卖先退」摊：退掉的是最早那两件之一，成本取那一单的 40，
    /// 而不是最近一次成交的 55。否则两次进货价不同时，成本会多冲、毛利虚高。
    func testMultipleSalesReturnUsesFirstInFirstOutCost() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "R5", name: "家居套装", category: "家居服", price: 100, cost: 40, stock: 20)
        _ = try ledger.recordSale(productID: product.id, quantity: 2, price: 100, at: TestSupport.date(2026, 10, 1, 10))
        // 第二次进货后成本升到 55，再卖一件
        try ledger.recordPurchase(productID: product.id, quantity: 10, cost: 55, at: TestSupport.date(2026, 10, 2, 9))
        _ = try ledger.recordSale(productID: product.id, quantity: 1, price: 100, at: TestSupport.date(2026, 10, 3, 10))

        let pool = ledger.returnableItems()
        XCTAssertEqual(pool.count, 1)
        XCTAssertEqual(pool[0].sold, 3)
        // 最近一次成交成本是 55（列表上显示用）
        XCTAssertEqual(pool[0].lastCost, Money(55))

        let records = try ledger.recordReturn(key: pool[0].key, quantity: 1, price: 100, at: TestSupport.date(2026, 10, 4, 11))
        let record = try XCTUnwrap(records.first)
        XCTAssertEqual(record.cost, Money(40), "退的是最早那单的货，成本 40")
        XCTAssertNotNil(record.saleID, "汇总退货也要落到具体成交上")
    }

    /// 同款卖过两个价位：先卖先退，默认退款额按最早那件算，而不是最近的价格
    func testReturnPriceFollowsFirstInFirstOut() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "R7", name: "连衣裙", category: "裙装", price: 100, cost: 40, stock: 10)
        _ = try ledger.recordSale(productID: product.id, quantity: 1, price: 100, at: TestSupport.date(2026, 8, 1, 10))
        _ = try ledger.recordSale(productID: product.id, quantity: 1, price: 90, at: TestSupport.date(2026, 10, 1, 10))

        let item = try XCTUnwrap(ledger.returnableItems().first)
        XCTAssertEqual(item.nextPrice, Money(100), "8 月那件先卖出去，退它就该退 100")
        XCTAssertEqual(item.pendingPrices, [Money(100), Money(90)])

        let records = try ledger.recordReturn(
            key: item.key,
            quantity: 2,
            price: item.nextPrice,
            useSalePrice: true
        )
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records.reduce(Money.zero) { $0 + $1.total }, Money(190), "两件各按各自成交价退")
        XCTAssertEqual(records.map(\.cost), [Money(40), Money(40)])
    }

    /// 用户手填了退款额，就统一按手填的价格退，不再逐件取原价
    func testManualRefundPriceOverridesSalePrices() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "R8", name: "半身裙", category: "裙装", price: 100, cost: 40, stock: 10)
        _ = try ledger.recordSale(productID: product.id, quantity: 2, price: 100)
        let item = try XCTUnwrap(ledger.returnableItems().first)

        let records = try ledger.recordReturn(
            key: item.key,
            quantity: 2,
            price: Money(50),
            useSalePrice: false
        )
        XCTAssertEqual(records.reduce(Money.zero) { $0 + $1.total }, Money(100))
        XCTAssertEqual(records.reduce(0) { $0 + $1.quantity }, 2)
    }

    func testReturnWorksAfterProductDeleted() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "R6", name: "已下架", category: "内衣", price: 80, cost: 30, stock: 3)
        _ = try ledger.recordSale(productID: product.id, quantity: 2, price: 80)
        ledger.deleteProduct(id: product.id)

        // 商品删了，但卖出去的货还能退；用货号作为键
        let key = ReturnableKey.product(product.id)
        XCTAssertNotNil(ledger.returnableItems().first { $0.key == key })
        let records = try ledger.recordReturn(key: key, quantity: 1, price: 80)
        let record = try XCTUnwrap(records.first)
        XCTAssertEqual(record.code, "R6")
        XCTAssertEqual(ledger.returns.count, 1)
    }

    func testReturnPoolSortsByMostRecentSale() throws {
        var ledger = Ledger.empty
        let first = try ledger.addProduct(code: "S1", name: "早卖的", category: "内衣", price: 10, cost: 2, stock: 5)
        let second = try ledger.addProduct(code: "S2", name: "晚卖的", category: "内衣", price: 10, cost: 2, stock: 5)
        _ = try ledger.recordSale(productID: first.id, quantity: 1, price: 10, at: TestSupport.date(2026, 10, 1))
        _ = try ledger.recordSale(productID: second.id, quantity: 1, price: 10, at: TestSupport.date(2026, 10, 5))

        let pool = ledger.returnableItems()
        XCTAssertEqual(pool.map(\.name), ["晚卖的", "早卖的"])
    }
}
