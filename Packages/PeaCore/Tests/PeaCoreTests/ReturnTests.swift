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
        let record = try ledger.recordReturn(key: key, quantity: 2, price: 199)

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

    func testMultipleSalesAccumulateAndLastCostWins() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "R5", name: "家居套装", category: "家居服", price: 100, cost: 40, stock: 20)
        _ = try ledger.recordSale(productID: product.id, quantity: 2, price: 100, at: TestSupport.date(2026, 10, 1, 10))
        // 第二次进货后成本升到 55，再卖一件
        try ledger.recordPurchase(productID: product.id, quantity: 10, cost: 55, at: TestSupport.date(2026, 10, 2, 9))
        _ = try ledger.recordSale(productID: product.id, quantity: 1, price: 100, at: TestSupport.date(2026, 10, 3, 10))

        let pool = ledger.returnableItems()
        XCTAssertEqual(pool.count, 1)
        XCTAssertEqual(pool[0].sold, 3)
        // 最近一次成交成本是 55
        XCTAssertEqual(pool[0].lastCost, Money(55))

        let record = try ledger.recordReturn(key: pool[0].key, quantity: 1, price: 100, at: TestSupport.date(2026, 10, 4, 11))
        XCTAssertEqual(record.cost, Money(55))
    }

    func testReturnWorksAfterProductDeleted() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "R6", name: "已下架", category: "内衣", price: 80, cost: 30, stock: 3)
        _ = try ledger.recordSale(productID: product.id, quantity: 2, price: 80)
        ledger.deleteProduct(id: product.id)

        // 商品删了，但卖出去的货还能退；用货号作为键
        let key = ReturnableKey.product(product.id)
        XCTAssertNotNil(ledger.returnableItems().first { $0.key == key })
        let record = try ledger.recordReturn(key: key, quantity: 1, price: 80)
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
