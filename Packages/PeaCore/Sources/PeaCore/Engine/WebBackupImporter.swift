import Foundation

/// 读取网页版（v1.x）导出的备份，转成原生账本。
///
/// 网页版的备份是 `{ app:"clothing-pos", v:3, data:{...} }`，
/// 与原生格式的差别有三处，都在这里抹平：
/// 1. id 是自增字符串，原生用 UUID —— 用确定性哈希换算，保证流水指向的商品不变；
/// 2. 金额是浮点数字，原生是字符串化的 Decimal —— 逐条转成定点；
/// 3. 时间是毫秒时间戳，原生用 Date —— 除以 1000。
public enum WebBackupImporter {

    public static let formatIdentifier = "clothing-pos"

    /// 判断一份 JSON 是不是网页版导出的备份
    public static func looksLikeWebBackup(_ data: Data) -> Bool {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        return (root["app"] as? String) == formatIdentifier
    }

    public static func importLedger(from data: Data) throws -> Ledger {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BackupError.corrupted("不是合法的 JSON")
        }
        guard (root["app"] as? String) == formatIdentifier else {
            throw BackupError.notPeaBackup
        }
        guard let payload = root["data"] as? [String: Any] else {
            throw BackupError.corrupted("备份里没有 data 字段")
        }

        // 商品先建，后面流水要用它的 id 建索引
        let rawProducts = payload["products"] as? [[String: Any]] ?? []
        var idMap: [String: UUID] = [:]
        var products: [Product] = []
        products.reserveCapacity(rawProducts.count)

        for item in rawProducts {
            let legacyID = text(item["id"])
            let uuid = self.uuid(from: legacyID)
            if !legacyID.isEmpty { idMap[legacyID] = uuid }
            products.append(
                Product(
                    id: uuid,
                    code: text(item["code"]),
                    name: text(item["name"]),
                    category: text(item["category"], fallback: "未分类"),
                    price: money(item["price"]),
                    cost: money(item["cost"]),
                    stock: integer(item["stock"]),
                    lowStock: integer(item["low"], fallback: 10),
                    externalBarcode: boolean(item["external"]),
                    createdAt: date(item["createdAt"])
                )
            )
        }

        // 流水里的 productId 换成新 UUID；商品已删除时保持 nil，靠货号回填成本
        func mappedProductID(_ raw: Any?) -> UUID? {
            let key = text(raw)
            if key.isEmpty { return nil }
            return idMap[key] ?? uuid(from: key)
        }

        let sales = (payload["sales"] as? [[String: Any]] ?? []).map { item in
            Sale(
                id: uuid(from: text(item["id"])),
                time: date(item["time"]),
                productID: mappedProductID(item["productId"]),
                code: text(item["code"]),
                name: text(item["name"]),
                category: text(item["category"], fallback: "未分类"),
                price: money(item["price"]),
                originalPrice: money(item["origPrice"], fallback: money(item["price"])),
                quantity: integer(item["qty"], fallback: 1),
                total: money(item["total"]),
                discount: money(item["discount"]),
                cost: money(item["cost"]),
                profit: money(item["profit"])
            )
        }

        let returns = (payload["returns"] as? [[String: Any]] ?? []).map { item in
            SaleReturn(
                id: uuid(from: text(item["id"])),
                time: date(item["time"]),
                productID: mappedProductID(item["productId"]),
                code: text(item["code"]),
                name: text(item["name"]),
                category: text(item["category"], fallback: "未分类"),
                price: money(item["price"]),
                quantity: integer(item["qty"], fallback: 1),
                total: money(item["total"]),
                cost: money(item["cost"])
            )
        }

        let purchases = (payload["purchases"] as? [[String: Any]] ?? []).map { item in
            Purchase(
                id: uuid(from: text(item["id"])),
                time: date(item["time"]),
                productID: mappedProductID(item["productId"]),
                code: text(item["code"]),
                name: text(item["name"]),
                category: text(item["category"], fallback: "未分类"),
                cost: money(item["cost"]),
                quantity: integer(item["qty"], fallback: 1),
                total: money(item["total"])
            )
        }

        let expenses = (payload["expenses"] as? [[String: Any]] ?? []).map { item in
            Expense(
                id: uuid(from: text(item["id"])),
                time: date(item["time"]),
                category: text(item["category"], fallback: "其他"),
                amount: money(item["amount"]),
                note: text(item["note"])
            )
        }

        let stocktakes = (payload["stocktakes"] as? [[String: Any]] ?? []).map { item in
            let lines = (item["items"] as? [[String: Any]] ?? []).map { line in
                StocktakeLine(
                    id: uuid(from: text(item["productId"]) + "#" + text(item["name"])),
                    productID: mappedProductID(line["productId"]) ?? uuid(from: text(line["productId"])),
                    name: text(line["name"]),
                    before: integer(line["before"]),
                    after: integer(line["after"])
                )
            }
            return Stocktake(
                id: uuid(from: text(item["id"])),
                time: date(item["time"]),
                items: lines,
                note: text(item["note"])
            )
        }

        var categories = (payload["categories"] as? [String]) ?? []
        // 商品里出现但分类表里没有的，补进去，避免筛选时丢项
        for product in products where !product.category.isEmpty {
            if !categories.contains(product.category) { categories.append(product.category) }
        }
        if categories.isEmpty { categories = Ledger.defaultCategories }

        return Ledger(
            products: products,
            sales: sales,
            returns: returns,
            purchases: purchases,
            expenses: expenses,
            stocktakes: stocktakes,
            categories: categories
        )
    }

    // MARK: - 字段转换

    private static func text(_ any: Any?, fallback: String = "") -> String {
        if let value = any as? String { return value }
        if let value = any as? NSNumber { return value.stringValue }
        return fallback
    }

    private static func integer(_ any: Any?, fallback: Int = 0) -> Int {
        if let value = any as? Int { return value }
        if let value = any as? Double { return Int(value) }
        if let value = any as? NSNumber { return value.intValue }
        if let value = any as? String, let parsed = Int(value) { return parsed }
        return fallback
    }

    private static func boolean(_ any: Any?) -> Bool {
        if let value = any as? Bool { return value }
        if let value = any as? NSNumber { return value.boolValue }
        if let value = any as? String { return value == "true" || value == "1" }
        return false
    }

    private static func money(_ any: Any?, fallback: Money = .zero) -> Money {
        if let value = any as? NSNumber { return Money(Decimal(string: value.stringValue) ?? .zero) }
        if let value = any as? String, let parsed = Money(string: value) { return parsed }
        return fallback
    }

    private static func date(_ any: Any?) -> Date {
        if let value = any as? NSNumber {
            return dateFromEpoch(value.doubleValue)
        }
        if let value = any as? String {
            if let ms = Double(value) { return dateFromEpoch(ms) }
            if let parsed = ISO8601DateFormatter().date(from: value) { return parsed }
        }
        return .now
    }

    private static func dateFromEpoch(_ raw: Double) -> Date {
        // 毫秒时间戳在 1e12 量级，秒级在 1e9，据此判断单位
        let seconds = raw > 1_000_000_000_000 ? raw / 1000 : raw
        return Date(timeIntervalSince1970: seconds)
    }

    /// 把网页版的字符串 id 稳定地换算成 UUID：同一串永远得到同一个 UUID，
    /// 这样销售流水指向的商品在多次导入后依然对得上。
    static func uuid(from key: String) -> UUID {
        if let existing = UUID(uuidString: key) { return existing }

        var h1: UInt64 = 14_695_981_039_346_656_037
        for byte in key.utf8 {
            h1 = (h1 ^ UInt64(byte)) &* 1_099_511_628_211
        }
        var h2: UInt64 = 14_695_981_039_346_656_037
        for byte in key.utf8.reversed() {
            h2 = (h2 ^ UInt64(byte)) &* 1_099_511_628_211
        }
        // 拼成 32 位十六进制，再按 8-4-4-4-12 断开
        let hex = String(format: "%016llx%016llx", h1, h2)
        var chars = Array(hex)
        chars[12] = "4"                                   // 版本位固定为 4
        let variants: [Character] = ["8", "9", "a", "b"]  // 变体位取 8/9/a/b 之一
        chars[16] = variants[Int(chars[16].hexDigitValue ?? 0) % 4]
        let s = String(chars)
        let formatted = "\(s.prefix(8))-\(s.dropFirst(8).prefix(4))-\(s.dropFirst(12).prefix(4))-\(s.dropFirst(16).prefix(4))-\(s.dropFirst(20))"
        return UUID(uuidString: formatted) ?? UUID()
    }
}
