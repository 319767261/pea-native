import XCTest
@testable import PeaCore

/// 网页版（v1.x）备份导入的回归测试：字段名、金额精度、时间单位、关联关系。
final class WebBackupImporterTests: XCTestCase {

    private let sample = """
    {
      "app": "clothing-pos",
      "v": 3,
      "exportedAt": "2026-11-01T10:00:00.000Z",
      "data": {
        "products": [
          {"id": "p1", "code": "6901", "name": "纯棉家居服", "category": "家居服",
           "price": 129, "cost": 60, "stock": 8, "low": 3, "createdAt": 1762000000000},
          {"id": "p2", "code": "6902", "name": "真丝睡裙", "category": "睡衣",
           "price": 199, "cost": 90.5, "stock": 3, "low": 2, "external": true,
           "createdAt": 1762000001000}
        ],
        "sales": [
          {"id": "s1", "time": 1762050000000, "productId": "p1", "code": "6901",
           "name": "纯棉家居服", "category": "家居服", "price": 100, "origPrice": 129,
           "qty": 2, "total": 200, "discount": 58, "cost": 60, "profit": 80}
        ],
        "returns": [
          {"id": "r1", "time": 1762060000000, "productId": "p1", "code": "6901",
           "name": "纯棉家居服", "category": "家居服", "price": 100, "qty": 1,
           "total": 100, "cost": 60}
        ],
        "purchases": [
          {"id": "g1", "time": 1762040000000, "productId": "p2", "code": "6902",
           "name": "真丝睡裙", "category": "睡衣", "cost": 90.5, "qty": 5, "total": 452.5}
        ],
        "expenses": [
          {"id": "e1", "time": 1762070000000, "category": "房租", "amount": 300, "note": "11月"}
        ],
        "stocktakes": [
          {"id": "k1", "time": 1762080000000,
           "items": [{"productId": "p1", "name": "纯棉家居服", "before": 8, "after": 6, "diff": -2}],
           "note": "1 项差异"}
        ],
        "categories": ["家居服", "睡衣"]
      }
    }
    """

    func testRecognisesWebBackup() throws {
        let data = try XCTUnwrap(sample.data(using: .utf8))
        XCTAssertTrue(WebBackupImporter.looksLikeWebBackup(data))
    }

    func testImportsAllSections() throws {
        let data = try XCTUnwrap(sample.data(using: .utf8))
        let ledger = try BackupCodec.decode(data)

        XCTAssertEqual(ledger.products.count, 2)
        XCTAssertEqual(ledger.sales.count, 1)
        XCTAssertEqual(ledger.returns.count, 1)
        XCTAssertEqual(ledger.purchases.count, 1)
        XCTAssertEqual(ledger.expenses.count, 1)
        XCTAssertEqual(ledger.stocktakes.count, 1)
        XCTAssertEqual(ledger.categories, ["家居服", "睡衣"])
    }

    func testKeepsAmountPrecision() throws {
        let data = try XCTUnwrap(sample.data(using: .utf8))
        let ledger = try BackupCodec.decode(data)

        let sale = try XCTUnwrap(ledger.sales.first)
        XCTAssertEqual(sale.total, Money(200))
        XCTAssertEqual(sale.originalPrice, Money(129))
        XCTAssertEqual(sale.discount, Money(58))
        XCTAssertEqual(sale.profit, Money(80))
        XCTAssertEqual(sale.quantity, 2)

        // 90.5 这种带角分的进价不能变成 90 或 91
        let dress = try XCTUnwrap(ledger.products.first { $0.code == "6902" })
        XCTAssertEqual(dress.cost, Money(Decimal(string: "90.5")!))
        XCTAssertEqual(ledger.purchases.first?.total, Money(Decimal(string: "452.5")!))
    }

    func testLinksFlowToProduct() throws {
        let data = try XCTUnwrap(sample.data(using: .utf8))
        let ledger = try BackupCodec.decode(data)

        let shirt = try XCTUnwrap(ledger.products.first { $0.code == "6901" })
        XCTAssertEqual(ledger.sales.first?.productID, shirt.id)
        XCTAssertEqual(ledger.returns.first?.productID, shirt.id)
        XCTAssertEqual(ledger.stocktakes.first?.items.first?.productID, shirt.id)
    }

    func testConvertsMillisecondTimestamps() throws {
        let data = try XCTUnwrap(sample.data(using: .utf8))
        let ledger = try BackupCodec.decode(data)

        let time = try XCTUnwrap(ledger.sales.first?.time)
        XCTAssertEqual(time.timeIntervalSince1970, 1_762_050_000, accuracy: 1)
    }

    func testUUIDMappingIsStable() {
        let a = WebBackupImporter.uuid(from: "p1")
        let b = WebBackupImporter.uuid(from: "p1")
        let c = WebBackupImporter.uuid(from: "p2")
        XCTAssertEqual(a, b, "同一个字符串 id 必须每次映射到同一个 UUID")
        XCTAssertNotEqual(a, c)
        XCTAssertNil(a.uuidString.range(of: "[^0-9A-Fa-f-]", options: .regularExpression))
    }

    func testRejectsUnrelatedJSON() throws {
        let data = try XCTUnwrap(#"{"hello": "world"}"#.data(using: .utf8))
        XCTAssertFalse(WebBackupImporter.looksLikeWebBackup(data))
        XCTAssertThrowsError(try BackupCodec.decode(data))
    }
}
