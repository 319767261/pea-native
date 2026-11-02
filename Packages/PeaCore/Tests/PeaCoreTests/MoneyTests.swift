import XCTest
@testable import PeaCore

final class MoneyTests: XCTestCase {

    func testFormattedUsesGroupingAndCentPrecision() {
        XCTAssertEqual(Money(1284).formatted, "¥1,284.00")
        XCTAssertEqual(Money(string: "99.5")!.formatted, "¥99.50")
        XCTAssertEqual(Money(string: "1234567.891")!.formatted, "¥1,234,567.89")
    }

    func testNegativeSignComesBeforeCurrencySymbol() {
        XCTAssertEqual(Money(-1284).formatted, "-¥1,284.00")
        XCTAssertEqual(Money(string: "-0.05")!.formatted, "-¥0.05")
    }

    func testCompactDropsFraction() {
        XCTAssertEqual(Money(string: "12480.4")!.compactFormatted, "¥12,480")
        XCTAssertEqual(Money(string: "12480.6")!.compactFormatted, "¥12,481")
        XCTAssertEqual(Money(-99).compactFormatted, "-¥99")
    }

    func testArithmeticRoundsToCent() {
        // 0.1 + 0.2 用 Decimal 不会出现 0.30000000000000004
        let sum = Money(string: "0.1")! + Money(string: "0.2")!
        XCTAssertEqual(sum.plainString, "0.30")

        // 单价 × 件数
        XCTAssertEqual((Money(string: "19.99")! * 3).plainString, "59.97")

        // 三件均摊 100 元，每件 33.33
        XCTAssertEqual((Money(100) / 3).plainString, "33.33")

        // 除零返回 0 而不是崩溃
        XCTAssertEqual((Money(100) / 0).plainString, "0.00")
    }

    func testRoundingUsesBankersFreeHalfUp() {
        XCTAssertEqual(Money(string: "1.005")!.plainString, "1.01")
        XCTAssertEqual(Money(string: "1.004")!.plainString, "1.00")
        XCTAssertEqual(Money(string: "2.675")!.plainString, "2.68")
    }

    func testComparison() {
        XCTAssertTrue(Money(10) < Money(10.01))
        XCTAssertTrue(Money.zero.isZero)
        XCTAssertTrue(Money(-1).isNegative)
    }

    func testCodableStoresStringToKeepPrecision() throws {
        let value = Money(string: "1234567.89")!
        let data = try JSONEncoder().encode(value)
        let text = String(data: data, encoding: .utf8) ?? ""
        XCTAssertEqual(text, "\"1234567.89\"")

        let decoded = try JSONDecoder().decode(Money.self, from: data)
        XCTAssertEqual(decoded, value)
    }

    func testPlainStringForInputField() {
        XCTAssertEqual(Money(129).plainString, "129.00")
        XCTAssertEqual(Money(string: "0.7")!.plainString, "0.70")
    }
}
