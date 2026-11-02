import XCTest
@testable import PeaCore

final class LedgerOpsTests: XCTestCase {

    // MARK: 进货

    func testPurchaseAddsStockAndOverridesCost() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(
            code: "I1", name: "家居服", category: "家居服",
            price: 129, cost: 60, stock: 2
        )
        let record = try ledger.recordPurchase(
            productID: product.id, quantity: 10, cost: 65,
            at: TestSupport.date(2026, 11, 2, 10)
        )

        XCTAssertEqual(record.total, Money(650))
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 12)
        XCTAssertEqual(ledger.product(id: product.id)?.cost, Money(65))
    }

    func testPurchaseRejectsNonPositiveValues() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "I2", name: "睡衣", category: "睡衣", price: 99, cost: 40, stock: 0)
        XCTAssertThrowsError(try ledger.recordPurchase(productID: product.id, quantity: 0, cost: 40))
        XCTAssertThrowsError(try ledger.recordPurchase(productID: product.id, quantity: 1, cost: 0))
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 0)
    }

    func testPurchaseNewProductCreatesRecordAndStock() throws {
        var ledger = Ledger.empty
        let product = try ledger.purchaseNewProduct(
            code: "6901234567890", name: "自带条码商品", category: "家居服",
            price: 159, cost: 70, quantity: 6,
            at: TestSupport.date(2026, 11, 2, 11)
        )

        XCTAssertTrue(product.externalBarcode)
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 6)
        XCTAssertEqual(ledger.purchases.count, 1)
        XCTAssertEqual(ledger.purchases[0].total, Money(420))
    }

    // MARK: 费用

    func testExpenseLifecycle() throws {
        var ledger = Ledger.empty
        let expense = try ledger.recordExpense(
            category: "房租", amount: 3000, note: "11 月",
            at: TestSupport.date(2026, 11, 1, 9)
        )
        XCTAssertEqual(ledger.expenses.count, 1)

        var edited = expense
        edited.amount = 3200
        try ledger.updateExpense(edited)
        XCTAssertEqual(ledger.expenses[0].amount, Money(3200))

        ledger.deleteExpense(id: expense.id)
        XCTAssertTrue(ledger.expenses.isEmpty)
    }

    func testExpenseRejectsZero() {
        var ledger = Ledger.empty
        XCTAssertThrowsError(try ledger.recordExpense(category: "其他", amount: .zero)) { error in
            XCTAssertEqual(error as? LedgerError, .invalidAmount)
        }
    }

    // MARK: 盘点

    func testStocktakeOnlyRecordsDifferences() throws {
        var ledger = Ledger.empty
        let a = try ledger.addProduct(code: "T1", name: "甲", category: "内衣", price: 10, cost: 3, stock: 10)
        let b = try ledger.addProduct(code: "T2", name: "乙", category: "内衣", price: 10, cost: 3, stock: 5)

        let record = ledger.applyStocktake(
            counts: [a.id: 7, b.id: 5],
            at: TestSupport.date(2026, 11, 2, 20)
        )

        XCTAssertEqual(record.items.count, 1)
        XCTAssertEqual(record.items[0].name, "甲")
        XCTAssertEqual(record.items[0].before, 10)
        XCTAssertEqual(record.items[0].after, 7)
        XCTAssertEqual(record.items[0].difference, -3)
        XCTAssertEqual(record.note, "1 项差异")
        XCTAssertEqual(ledger.product(id: a.id)?.stock, 7)
        XCTAssertEqual(ledger.product(id: b.id)?.stock, 5)
    }

    func testStocktakeWithNoDifferenceIsRecordedAsBalanced() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "T3", name: "丙", category: "内衣", price: 10, cost: 3, stock: 4)
        let record = ledger.applyStocktake(counts: [product.id: 4])
        XCTAssertTrue(record.items.isEmpty)
        XCTAssertEqual(record.note, "无差异")
        XCTAssertEqual(ledger.stocktakes.count, 1)
    }

    func testStocktakeNeverGoesNegative() throws {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(code: "T4", name: "丁", category: "内衣", price: 10, cost: 3, stock: 4)
        let record = ledger.applyStocktake(counts: [product.id: -5])
        XCTAssertEqual(record.items[0].after, 0)
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 0)
    }

    // MARK: 分类

    func testCategoryAddAndDeleteRules() throws {
        var ledger = Ledger.empty
        try ledger.addCategory("外套")
        XCTAssertTrue(ledger.categories.contains("外套"))

        XCTAssertThrowsError(try ledger.addCategory("外套"))

        let product = try ledger.addProduct(code: "K1", name: "外套 A", category: "外套", price: 200, cost: 90, stock: 1)
        // 分类下还有商品，不允许删
        XCTAssertThrowsError(try ledger.deleteCategory("外套"))

        ledger.deleteProduct(id: product.id)
        try ledger.deleteCategory("外套")
        XCTAssertFalse(ledger.categories.contains("外套"))
    }

    // MARK: 搜索与统计

    func testSearchByCodeOrName() throws {
        var ledger = Ledger.empty
        _ = try ledger.addProduct(code: "690111", name: "纯棉家居服", category: "家居服", price: 129, cost: 60, stock: 3)
        _ = try ledger.addProduct(code: "690222", name: "真丝睡裙", category: "睡衣", price: 199, cost: 90, stock: 2)

        XCTAssertEqual(ledger.searchProducts(keyword: "睡").count, 1)
        XCTAssertEqual(ledger.searchProducts(keyword: "6902").count, 1)
        XCTAssertEqual(ledger.searchProducts(keyword: "", category: "家居服").count, 1)
        XCTAssertEqual(ledger.searchProducts(keyword: "").count, 2)
    }

    func testStockValueSums() throws {
        var ledger = Ledger.empty
        _ = try ledger.addProduct(code: "V1", name: "甲", category: "内衣", price: 100, cost: 40, stock: 5)
        _ = try ledger.addProduct(code: "V2", name: "乙", category: "内衣", price: 200, cost: 80, stock: 3)

        XCTAssertEqual(ledger.stockValueAtCost, Money(440))     // 40×5 + 80×3
        XCTAssertEqual(ledger.stockValueAtRetail, Money(1100))  // 100×5 + 200×3
        XCTAssertEqual(ledger.totalStockQuantity, 8)
    }

    func testLowStockFlag() throws {
        let product = Product(code: "L1", name: "低库存", category: "内衣", price: 10, cost: 3, stock: 3, lowStock: 5)
        XCTAssertTrue(product.isLowStock)
        let healthy = Product(code: "L2", name: "正常", category: "内衣", price: 10, cost: 3, stock: 8, lowStock: 5)
        XCTAssertFalse(healthy.isLowStock)
    }
}
