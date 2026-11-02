import XCTest
@testable import PeaCore

final class TestSupport {
    /// 固定时区与日历，测试结果不受运行环境影响
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.firstWeekday = 2
        return calendar
    }()

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        return calendar.date(from: components)!
    }

    /// 造一个有货的商品
    static func product(
        code: String = "A001",
        name: String = "纯棉家居服",
        price: Money = 129,
        cost: Money = 60,
        stock: Int = 10
    ) -> Product {
        Product(code: code, name: name, category: "家居服", price: price, cost: cost, stock: stock)
    }
}
