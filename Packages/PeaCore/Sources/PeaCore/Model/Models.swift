import Foundation

// MARK: - 商品

public struct Product: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var code: String
    public var name: String
    public var category: String
    /// 标价（吊牌价）
    public var price: Money
    /// 进价，用于毛利与库存占用计算
    public var cost: Money
    public var stock: Int
    /// 低库存预警线，低于等于它就标红
    public var lowStock: Int
    /// 是否使用厂家自带条码（进货时扫到未知条码会自动标记）
    public var externalBarcode: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        code: String,
        name: String,
        category: String,
        price: Money,
        cost: Money = .zero,
        stock: Int = 0,
        lowStock: Int = 3,
        externalBarcode: Bool = false,
        createdAt: Date = .now
    ) {
        self.id = id
        self.code = code
        self.name = name
        self.category = category
        self.price = price
        self.cost = cost
        self.stock = stock
        self.lowStock = lowStock
        self.externalBarcode = externalBarcode
        self.createdAt = createdAt
    }

    public var isLowStock: Bool { stock <= lowStock }
}

// MARK: - 销售

public struct Sale: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var time: Date
    /// 商品被删除后仍保留流水，因此是可选
    public var productID: UUID?
    public var code: String
    public var name: String
    public var category: String
    /// 实际成交单价
    public var price: Money
    /// 当时的标价，用于计算让利
    public var originalPrice: Money
    public var quantity: Int
    public var total: Money
    public var discount: Money
    /// 成交那一刻的成本快照，之后改商品进价不影响历史毛利
    public var cost: Money
    public var profit: Money

    public init(
        id: UUID = UUID(),
        time: Date = .now,
        productID: UUID?,
        code: String,
        name: String,
        category: String,
        price: Money,
        originalPrice: Money,
        quantity: Int,
        total: Money,
        discount: Money,
        cost: Money,
        profit: Money
    ) {
        self.id = id
        self.time = time
        self.productID = productID
        self.code = code
        self.name = name
        self.category = category
        self.price = price
        self.originalPrice = originalPrice
        self.quantity = quantity
        self.total = total
        self.discount = discount
        self.cost = cost
        self.profit = profit
    }
}

// MARK: - 退货

public struct SaleReturn: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var time: Date
    /// 这笔退货对应的成交流水。
    ///
    /// 从「成交记录」里点开某一条流水退货时会写上它，这样同一件商品卖过好几次
    /// 也能分清退的是哪一单；从「销售退货」页按商品汇总退货时为 nil。
    /// 旧备份里没有这个字段，解码出来就是 nil，不影响历史数据。
    public var saleID: UUID?
    public var productID: UUID?
    public var code: String
    public var name: String
    public var category: String
    /// 退款单价
    public var price: Money
    public var quantity: Int
    public var total: Money
    /// 退货冲减成本时用的成本快照
    public var cost: Money

    public init(
        id: UUID = UUID(),
        time: Date = .now,
        saleID: UUID? = nil,
        productID: UUID?,
        code: String,
        name: String,
        category: String,
        price: Money,
        quantity: Int,
        total: Money,
        cost: Money
    ) {
        self.id = id
        self.time = time
        self.saleID = saleID
        self.productID = productID
        self.code = code
        self.name = name
        self.category = category
        self.price = price
        self.quantity = quantity
        self.total = total
        self.cost = cost
    }
}

// MARK: - 进货

public struct Purchase: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var time: Date
    public var productID: UUID?
    public var code: String
    public var name: String
    public var category: String
    /// 进货单价
    public var cost: Money
    public var quantity: Int
    public var total: Money

    public init(
        id: UUID = UUID(),
        time: Date = .now,
        productID: UUID?,
        code: String,
        name: String,
        category: String,
        cost: Money,
        quantity: Int,
        total: Money
    ) {
        self.id = id
        self.time = time
        self.productID = productID
        self.code = code
        self.name = name
        self.category = category
        self.cost = cost
        self.quantity = quantity
        self.total = total
    }
}

// MARK: - 费用

public struct Expense: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var time: Date
    public var category: String
    public var amount: Money
    public var note: String

    public init(
        id: UUID = UUID(),
        time: Date = .now,
        category: String,
        amount: Money,
        note: String = ""
    ) {
        self.id = id
        self.time = time
        self.category = category
        self.amount = amount
        self.note = note
    }

    public static let defaultCategories = ["房租", "水电", "人工工资", "物流运费", "营销推广", "耗材", "其他"]
}

// MARK: - 盘点

public struct StocktakeLine: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var productID: UUID
    public var name: String
    public var before: Int
    public var after: Int
    public var difference: Int { after - before }

    public init(id: UUID = UUID(), productID: UUID, name: String, before: Int, after: Int) {
        self.id = id
        self.productID = productID
        self.name = name
        self.before = before
        self.after = after
    }
}

public struct Stocktake: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var time: Date
    public var items: [StocktakeLine]
    public var note: String

    public init(id: UUID = UUID(), time: Date = .now, items: [StocktakeLine], note: String? = nil) {
        self.id = id
        self.time = time
        self.items = items
        self.note = note ?? (items.isEmpty ? "无差异" : "\(items.count) 项差异")
    }
}

// MARK: - 账本（全部数据的聚合根）

public struct Ledger: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 3
    public static let defaultCategories = ["内衣", "睡衣", "家居服"]

    public var products: [Product]
    public var sales: [Sale]
    public var returns: [SaleReturn]
    public var purchases: [Purchase]
    public var expenses: [Expense]
    public var stocktakes: [Stocktake]
    public var categories: [String]
    public var schemaVersion: Int

    public init(
        products: [Product] = [],
        sales: [Sale] = [],
        returns: [SaleReturn] = [],
        purchases: [Purchase] = [],
        expenses: [Expense] = [],
        stocktakes: [Stocktake] = [],
        categories: [String] = Ledger.defaultCategories,
        schemaVersion: Int = Ledger.currentSchemaVersion
    ) {
        self.products = products
        self.sales = sales
        self.returns = returns
        self.purchases = purchases
        self.expenses = expenses
        self.stocktakes = stocktakes
        self.categories = categories
        self.schemaVersion = schemaVersion
    }

    public static let empty = Ledger()

    // MARK: 查询

    public func product(id: UUID) -> Product? {
        products.first { $0.id == id }
    }

    public func product(code: String) -> Product? {
        products.first { $0.code == code }
    }

    /// 商品被删掉后，历史流水靠货号还能还原成本
    public func costBackfill(productID: UUID?, code: String) -> Money {
        if let productID, let product = product(id: productID) { return product.cost }
        if let product = product(code: code) { return product.cost }
        return .zero
    }

    public var totalStockQuantity: Int {
        products.reduce(0) { $0 + max(0, $1.stock) }
    }

    /// 按进价计算的库存占用资金
    public var stockValueAtCost: Money {
        products.reduce(Money.zero) { partial, product in
            partial + product.cost * max(0, product.stock)
        }
    }

    /// 按零售价计算的库存标价总额
    public var stockValueAtRetail: Money {
        products.reduce(Money.zero) { partial, product in
            partial + product.price * max(0, product.stock)
        }
    }
}
