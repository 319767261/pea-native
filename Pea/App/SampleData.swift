import Foundation
import PeaCore

#if DEBUG
/// 只在 Debug 构建、且本机没有数据时填充，方便在模拟器里直接看到界面效果。
enum SampleData {
    static func seed(into store: AppStore) {
        var ledger = Ledger.empty
        let calendar = Calendar.current
        let now = Date()

        let catalog: [(String, String, String, Int, Int, Int)] = [
            ("6901000000011", "纯棉长袖家居服", "家居服", 129, 60, 18),
            ("6901000000028", "珊瑚绒睡袍", "睡衣", 199, 95, 6),
            ("6901000000035", "无痕内衣套装", "内衣", 89, 38, 24),
            ("6901000000042", "真丝睡裙", "睡衣", 259, 120, 3),
            ("6901000000059", "莫代尔家居裤", "家居服", 79, 32, 12)
        ]

        for (index, item) in catalog.enumerated() {
            let created = calendar.date(byAdding: .day, value: -30 + index, to: now) ?? now
            if let product = try? ledger.addProduct(
                code: item.0, name: item.1, category: item.2,
                price: Money(item.3), cost: Money(item.4), stock: item.5,
                at: created
            ) {
                // 近几天各卖几单，让报表有内容
                let salesPattern = [(1, 2), (2, 1), (4, 3), (6, 1)]
                for (dayOffset, quantity) in salesPattern where product.stock > quantity {
                    let time = calendar.date(byAdding: .day, value: -dayOffset, to: now) ?? now
                    _ = try? ledger.recordSale(
                        productID: product.id,
                        quantity: quantity,
                        price: Money(item.3 - 10 * dayOffset),
                        at: time
                    )
                }
            }
        }

        if let first = ledger.products.first {
            _ = try? ledger.recordPurchase(
                productID: first.id, quantity: 10, cost: first.cost,
                at: calendar.date(byAdding: .day, value: -3, to: now) ?? now
            )
            _ = try? ledger.recordExpense(
                category: "房租", amount: Money(3000), note: "本月门店租金",
                at: calendar.date(byAdding: .day, value: -5, to: now) ?? now
            )
            _ = try? ledger.recordExpense(
                category: "水电", amount: Money(268), note: "",
                at: calendar.date(byAdding: .day, value: -2, to: now) ?? now
            )
        }

        store.replaceAll(ledger)
    }
}
#endif
