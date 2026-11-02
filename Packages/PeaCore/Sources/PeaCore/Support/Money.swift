import Foundation

/// 金额。内部用 `Decimal` 保存，避免原版 JS 浮点数 `0.1 + 0.2` 这类误差；
/// 所有对外运算都先四舍五入到「分」，与店铺实际收付一致。
public struct Money: Hashable, Sendable, Comparable, Codable, AdditiveArithmetic {

    public let amount: Decimal

    public init(_ amount: Decimal) {
        self.amount = Money.roundToCent(amount)
    }

    public init(_ int: Int) {
        self.init(Decimal(int))
    }

    public init?(string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              let value = Decimal(string: trimmed, locale: Locale(identifier: "en_US_POSIX"))
        else { return nil }
        self.init(value)
    }

    public static let zero = Money(Decimal.zero)

    public var isZero: Bool { amount == 0 }
    public var isNegative: Bool { amount < 0 }

    // MARK: - 运算

    public static func + (lhs: Money, rhs: Money) -> Money { Money(lhs.amount + rhs.amount) }
    public static func - (lhs: Money, rhs: Money) -> Money { Money(lhs.amount - rhs.amount) }
    public static func * (lhs: Money, rhs: Int) -> Money { Money(lhs.amount * Decimal(rhs)) }
    public static func * (lhs: Money, rhs: Money) -> Money { Money(lhs.amount * rhs.amount) }

    /// 按件数均摊、折扣比例等场景使用；除数为 0 时返回 0 而不是崩溃。
    public static func / (lhs: Money, rhs: Int) -> Money {
        guard rhs != 0 else { return .zero }
        var result = Decimal()
        var value = lhs.amount
        var divisor = Decimal(rhs)
        _ = NSDecimalDivide(&result, &value, &divisor, .plain)
        return Money(result)
    }

    public static func < (lhs: Money, rhs: Money) -> Bool { lhs.amount < rhs.amount }

    public static prefix func - (value: Money) -> Money { Money(-value.amount) }

    // MARK: - 格式化

    /// 带货币符号与千分位，负数把负号放在符号前：`-¥1,284.00`
    public var formatted: String {
        let negative = amount < 0
        let text = Money.groupedString(from: negative ? -amount : amount)
        return (negative ? "-¥" : "¥") + text
    }

    /// 用于合计、卡片等需要省略小数的位置：`¥12,480`
    public var compactFormatted: String {
        var rounded = Decimal()
        var value = amount
        NSDecimalRound(&rounded, &value, 0, .plain)
        let negative = rounded < 0
        let text = Money.groupedString(from: negative ? -rounded : rounded, fractionDigits: 0)
        return (negative ? "-¥" : "¥") + text
    }

    /// 不带货币符号、固定两位小数，用于导出文件与输入回填
    public var plainString: String {
        Money.fixedString(from: amount)
    }

    // MARK: - Codable

    /// 以字符串形式写盘（`"1284.00"`），避免 Decimal 经 Double 中转丢精度。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "金额不是合法数字：\(text)"
            )
        }
        self.init(value)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(plainString)
    }

    // MARK: - 内部工具

    static func roundToCent(_ value: Decimal) -> Decimal {
        var result = Decimal()
        var input = value
        NSDecimalRound(&result, &input, 2, .plain)
        return result
    }

    private static func fixedString(from value: Decimal) -> String {
        let negative = value < 0
        let absolute = negative ? -value : value
        var integerPart = Decimal()
        var working = absolute
        NSDecimalRound(&integerPart, &working, 0, .down)
        let fraction = absolute - integerPart
        let cents = NSDecimalNumber(decimal: fraction * 100).intValue
        let integerText = NSDecimalNumber(decimal: integerPart).stringValue
        return (negative ? "-" : "") + integerText + "." + String(format: "%02d", cents)
    }

    private static func groupedString(from value: Decimal, fractionDigits: Int = 2) -> String {
        let fixed = fixedString(from: value)
        let parts = fixed.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        let integerText = String(parts.first ?? "0")
        let fractionText = parts.count > 1 ? String(parts[1]) : "00"

        var grouped = ""
        for (offset, character) in integerText.reversed().enumerated() {
            if offset > 0 && offset % 3 == 0 { grouped.append(",") }
            grouped.append(character)
        }
        grouped = String(grouped.reversed())

        guard fractionDigits > 0 else { return grouped }
        let shown = String(fractionText.prefix(fractionDigits))
        let padded = shown + String(repeating: "0", count: max(0, fractionDigits - shown.count))
        return grouped + "." + padded
    }
}

extension Money: ExpressibleByIntegerLiteral {
    public init(integerLiteral value: Int) { self.init(value) }
}
