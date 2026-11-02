import XCTest
@testable import PeaCore

final class SaleTests: XCTestCase {

    func testSaleDeductsStockAndComputesTotals() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(
            code: "A001", name: "纯棉家居服", category: "家居服",
            price: 129, cost: 60, stock: 8
        )

        // 标价 129，成交 100，买 2 件
        let sale = try ledger.recordSale(
            productID: product.id,
            quantity: 2,
            price: 100,
            at: TestSupport.date(2026, 11, 2, 14, 30)
        )

        XCTAssertEqual(sale.total, Money(200))
        XCTAssertEqual(sale.discount, Money(58))       // 129×2 - 200
        XCTAssertEqual(sale.profit, Money(80))         // 200 - 60×2
        XCTAssertEqual(sale.cost, Money(60))
        XCTAssertEqual(sale.originalPrice, Money(129))
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 6)
        XCTAssertEqual(ledger.sales.count, 1)
    }

    func testSaleAtFullPriceHasNoDiscount() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(
            code: "B002", name: "真丝睡裙", category: "睡衣", price: 199, cost: 90, stock: 3
        )
        let sale = try ledger.recordSale(productID: product.id, quantity: 1, price: 199)
        XCTAssertTrue(sale.discount.isZero)
        XCTAssertEqual(sale.profit, Money(109))
    }

    func testSaleRejectsQuantityAboveStock() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(
            code: "C003", name: "浴袍", category: "家居服", price: 99, cost: 40, stock: 2
        )

        XCTAssertThrowsError(try ledger.recordSale(productID: product.id, quantity: 3, price: 99)) { error in
            XCTAssertEqual(error as? LedgerError, .insufficientStock(available: 2))
        }
        // 失败不应改动任何数据
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 2)
        XCTAssertTrue(ledger.sales.isEmpty)
    }

    func testSaleRejectsZeroPriceAndZeroQuantity() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(
            code: "D004", name: "口罩", category: "耗材", price: 10, cost: 2, stock: 5
        )

        XCTAssertThrowsError(try ledger.recordSale(productID: product.id, quantity: 0, price: 10)) { error in
            XCTAssertEqual(error as? LedgerError, .invalidQuantity)
        }
        XCTAssertThrowsError(try ledger.recordSale(productID: product.id, quantity: 1, price: 0)) { error in
            XCTAssertEqual(error as? LedgerError, .invalidPrice)
        }
    }

    func testSaleKeepsCostSnapshotAfterPriceChange() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(
            code: "E005", name: "睡衣套装", category: "睡衣", price: 159, cost: 70, stock: 10
        )
        _ = try ledger.recordSale(
            productID: product.id, quantity: 1, price: 159,
            at: TestSupport.date(2026, 11, 1, 10, 0)
        )

        // 后来进货价涨到 90，历史订单毛利不应被改写
        try ledger.recordPurchase(
            productID: product.id, quantity: 5, cost: 90,
            at: TestSupport.date(2026, 11, 2, 9, 0)
        )

        XCTAssertEqual(ledger.sales[0].cost, Money(70))
        XCTAssertEqual(ledger.sales[0].profit, Money(89))
        XCTAssertEqual(ledger.product(id: product.id)?.cost, Money(90))
    }

    func testDeletingProductKeepsHistory() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(
            code: "F006", name: "临时商品", category: "家居服", price: 50, cost: 20, stock: 3
        )
        _ = try ledger.recordSale(productID: product.id, quantity: 1, price: 50)
        ledger.deleteProduct(id: product.id)

        XCTAssertTrue(ledger.products.isEmpty)
        XCTAssertEqual(ledger.sales.count, 1)
        // 商品已删，报表仍能用流水里记的成本
        XCTAssertEqual(ledger.sales[0].cost, Money(20))
    }

    func testDuplicateCodeRejected() throws {
        var ledger = Ledger.empty
        _ = try ledger.addProduct(code: "G007", name: "甲", category: "内衣", price: 10, cost: 5, stock: 1)
        XCTAssertThrowsError(
            try ledger.addProduct(code: "G007", name: "乙", category: "内衣", price: 20, cost: 8, stock: 1)
        ) { error in
            XCTAssertEqual(error as? LedgerError, .duplicateCode("G007"))
        }
    }
}
