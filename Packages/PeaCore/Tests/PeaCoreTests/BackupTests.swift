import XCTest
@testable import PeaCore

final class BackupTests: XCTestCase {

    private func sampleLedger() throws -> Ledger {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(
            code: "B001", name: "纯棉家居服", category: "家居服",
            price: 129, cost: 60, stock: 8,
            at: TestSupport.date(2026, 10, 1, 9)
        )
        _ = try ledger.recordSale(
            productID: product.id, quantity: 2, price: 100,
            at: TestSupport.date(2026, 10, 2, 14)
        )
        _ = try ledger.recordReturn(
            key: .product(product.id), quantity: 1, price: 100,
            at: TestSupport.date(2026, 10, 3, 10)
        )
        try ledger.recordPurchase(
            productID: product.id, quantity: 5, cost: 62,
            at: TestSupport.date(2026, 10, 4, 11)
        )
        _ = try ledger.recordExpense(
            category: "房租", amount: 3000, note: "十月",
            at: TestSupport.date(2026, 10, 5, 9)
        )
        _ = ledger.applyStocktake(counts: [product.id: 10], at: TestSupport.date(2026, 10, 6, 20))
        return ledger
    }

    func testRoundTripKeepsEveryField() throws {
        let ledger = try sampleLedger()
        let data = try BackupCodec.encode(ledger, exportedAt: TestSupport.date(2026, 11, 2, 12))
        let restored = try BackupCodec.decode(data)

        XCTAssertEqual(restored, ledger)
        XCTAssertEqual(restored.products.count, 1)
        XCTAssertEqual(restored.sales.count, 1)
        XCTAssertEqual(restored.returns.count, 1)
        XCTAssertEqual(restored.purchases.count, 1)
        XCTAssertEqual(restored.expenses.count, 1)
        XCTAssertEqual(restored.stocktakes.count, 1)
        // 金额精度原样保留
        XCTAssertEqual(restored.sales[0].total.plainString, "200.00")
        XCTAssertEqual(restored.products[0].cost.plainString, "62.00")
    }

    func testEncodeWritesMoneyAsString() throws {
        let ledger = try sampleLedger()
        let data = try BackupCodec.encode(ledger)
        let text = String(data: data, encoding: .utf8) ?? ""
        XCTAssertTrue(text.contains("\"format\" : \"pea-ledger-backup\""))
        XCTAssertTrue(text.contains("\"total\" : \"200.00\""))
        XCTAssertFalse(text.contains("\"total\" : 200"))
    }

    func testRejectsForeignJSON() {
        let foreign = Data(#"{"hello":"world"}"#.utf8)
        XCTAssertThrowsError(try BackupCodec.decode(foreign))
    }

    func testRejectsFutureVersion() throws {
        let ledger = try sampleLedger()
        var document = BackupDocument(ledger: ledger, version: 99)
        document.format = BackupDocument.formatIdentifier
        let data = try BackupCodec.makeEncoder().encode(document)

        XCTAssertThrowsError(try BackupCodec.decode(data)) { error in
            XCTAssertEqual(error as? BackupError, .unsupportedVersion(99))
        }
    }

    func testAcceptsRawLedgerJSON() throws {
        let ledger = try sampleLedger()
        let data = try BackupCodec.makeEncoder().encode(ledger)
        let restored = try BackupCodec.decode(data)
        XCTAssertEqual(restored.products.count, ledger.products.count)
    }

    func testChecksumIsStableAcrossRuns() {
        let data = Data("peapos".utf8)
        XCTAssertEqual(Checksum.fnv1a(data), Checksum.fnv1a(data))
        XCTAssertNotEqual(Checksum.fnv1a(data), Checksum.fnv1a(Data("peapos2".utf8)))
        XCTAssertEqual(Checksum.fnv1a(Data()).count, 8)
    }

    func testSuggestedFileNameFormat() {
        let name = BackupCodec.suggestedFileName(for: TestSupport.date(2026, 11, 2, 23, 10), calendar: TestSupport.calendar)
        XCTAssertEqual(name, "豌豆备份-20261102-2310.json")
    }
}
