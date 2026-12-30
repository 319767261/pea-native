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
    /// 挂的会员（散客为 nil）。会员被停用/改名后历史流水仍靠它对账。
    public var memberID: UUID?
    /// 成交那一刻的会员姓名快照，会员改名不改写历史流水
    public var memberName: String?
    /// 会员让利：标价总额 − 成交总额（与 discount 同口径，散客为 0）。
    /// 手动改价低于会员价时也一并算在这里，它表示「这单总共让了多少」。
    public var memberDiscount: Money
    /// 这单用储值余额支付的金额（编辑成交改价后为当前有效口径，见 editSale）
    public var balancePaid: Money
    /// 这单获得的积分（按现金 + 储值实付的整元数算）
    public var pointsEarned: Int
    /// 这单用积分抵扣掉的积分（100 分抵 ¥1，作为支付方式，不改 total）
    public var pointsRedeemed: Int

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
        profit: Money,
        memberID: UUID? = nil,
        memberName: String? = nil,
        memberDiscount: Money = .zero,
        balancePaid: Money = .zero,
        pointsEarned: Int = 0,
        pointsRedeemed: Int = 0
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
        self.memberID = memberID
        self.memberName = memberName
        self.memberDiscount = memberDiscount
        self.balancePaid = balancePaid
        self.pointsEarned = pointsEarned
        self.pointsRedeemed = pointsRedeemed
    }

    // 自定义 Codable：旧备份没有会员字段。Swift 合成的解码对非可选属性
    // 即使给了默认值，缺字段仍会抛错，所以这里用 decodeIfPresent 兜底。
    private enum CodingKeys: String, CodingKey {
        case id, time, productID, code, name, category, price, originalPrice
        case quantity, total, discount, cost, profit
        case memberID, memberName, memberDiscount, balancePaid
        case pointsEarned, pointsRedeemed
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        time = try container.decode(Date.self, forKey: .time)
        productID = try container.decodeIfPresent(UUID.self, forKey: .productID)
        code = try container.decode(String.self, forKey: .code)
        name = try container.decode(String.self, forKey: .name)
        category = try container.decode(String.self, forKey: .category)
        price = try container.decode(Money.self, forKey: .price)
        originalPrice = try container.decode(Money.self, forKey: .originalPrice)
        quantity = try container.decode(Int.self, forKey: .quantity)
        total = try container.decode(Money.self, forKey: .total)
        discount = try container.decode(Money.self, forKey: .discount)
        cost = try container.decode(Money.self, forKey: .cost)
        profit = try container.decode(Money.self, forKey: .profit)
        memberID = try container.decodeIfPresent(UUID.self, forKey: .memberID)
        memberName = try container.decodeIfPresent(String.self, forKey: .memberName)
        memberDiscount = try container.decodeIfPresent(Money.self, forKey: .memberDiscount) ?? .zero
        balancePaid = try container.decodeIfPresent(Money.self, forKey: .balancePaid) ?? .zero
        pointsEarned = try container.decodeIfPresent(Int.self, forKey: .pointsEarned) ?? 0
        pointsRedeemed = try container.decodeIfPresent(Int.self, forKey: .pointsRedeemed) ?? 0
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(time, forKey: .time)
        try container.encodeIfPresent(productID, forKey: .productID)
        try container.encode(code, forKey: .code)
        try container.encode(name, forKey: .name)
        try container.encode(category, forKey: .category)
        try container.encode(price, forKey: .price)
        try container.encode(originalPrice, forKey: .originalPrice)
        try container.encode(quantity, forKey: .quantity)
        try container.encode(total, forKey: .total)
        try container.encode(discount, forKey: .discount)
        try container.encode(cost, forKey: .cost)
        try container.encode(profit, forKey: .profit)
        try container.encodeIfPresent(memberID, forKey: .memberID)
        try container.encodeIfPresent(memberName, forKey: .memberName)
        try container.encode(memberDiscount, forKey: .memberDiscount)
        try container.encode(balancePaid, forKey: .balancePaid)
        try container.encode(pointsEarned, forKey: .pointsEarned)
        try container.encode(pointsRedeemed, forKey: .pointsRedeemed)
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
    /// 原单挂的会员（散客单为 nil）
    public var memberID: UUID?
    /// 这笔退货退回储值余额的金额（按原单累计比例算，见 recordReturn）
    public var balanceRefund: Money
    /// 这笔退货扣回的已得积分
    public var pointsDeducted: Int
    /// 这笔退货退回的已抵扣积分
    public var pointsRefunded: Int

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
        cost: Money,
        memberID: UUID? = nil,
        balanceRefund: Money = .zero,
        pointsDeducted: Int = 0,
        pointsRefunded: Int = 0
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
        self.memberID = memberID
        self.balanceRefund = balanceRefund
        self.pointsDeducted = pointsDeducted
        self.pointsRefunded = pointsRefunded
    }

    // 同 Sale：旧备份没有会员字段，必须 decodeIfPresent 兜底。
    private enum CodingKeys: String, CodingKey {
        case id, time, saleID, productID, code, name, category, price
        case quantity, total, cost
        case memberID, balanceRefund, pointsDeducted, pointsRefunded
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        time = try container.decode(Date.self, forKey: .time)
        saleID = try container.decodeIfPresent(UUID.self, forKey: .saleID)
        productID = try container.decodeIfPresent(UUID.self, forKey: .productID)
        code = try container.decode(String.self, forKey: .code)
        name = try container.decode(String.self, forKey: .name)
        category = try container.decode(String.self, forKey: .category)
        price = try container.decode(Money.self, forKey: .price)
        quantity = try container.decode(Int.self, forKey: .quantity)
        total = try container.decode(Money.self, forKey: .total)
        cost = try container.decode(Money.self, forKey: .cost)
        memberID = try container.decodeIfPresent(UUID.self, forKey: .memberID)
        balanceRefund = try container.decodeIfPresent(Money.self, forKey: .balanceRefund) ?? .zero
        pointsDeducted = try container.decodeIfPresent(Int.self, forKey: .pointsDeducted) ?? 0
        pointsRefunded = try container.decodeIfPresent(Int.self, forKey: .pointsRefunded) ?? 0
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(time, forKey: .time)
        try container.encodeIfPresent(saleID, forKey: .saleID)
        try container.encodeIfPresent(productID, forKey: .productID)
        try container.encode(code, forKey: .code)
        try container.encode(name, forKey: .name)
        try container.encode(category, forKey: .category)
        try container.encode(price, forKey: .price)
        try container.encode(quantity, forKey: .quantity)
        try container.encode(total, forKey: .total)
        try container.encode(cost, forKey: .cost)
        try container.encodeIfPresent(memberID, forKey: .memberID)
        try container.encode(balanceRefund, forKey: .balanceRefund)
        try container.encode(pointsDeducted, forKey: .pointsDeducted)
        try container.encode(pointsRefunded, forKey: .pointsRefunded)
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
    /// 4 起带会员档案与会员流水；旧版本备份靠下面的自定义解码兼容。
    public static let currentSchemaVersion = 4
    public static let defaultCategories = ["内衣", "睡衣", "家居服"]

    public var products: [Product]
    public var sales: [Sale]
    public var returns: [SaleReturn]
    public var purchases: [Purchase]
    public var expenses: [Expense]
    public var stocktakes: [Stocktake]
    /// 店铺顾客会员档案
    public var members: [Member]
    /// 会员余额/积分流水（充值、消费、退货、手动调整）
    public var memberTransactions: [MemberTransaction]
    public var categories: [String]
    public var schemaVersion: Int

    public init(
        products: [Product] = [],
        sales: [Sale] = [],
        returns: [SaleReturn] = [],
        purchases: [Purchase] = [],
        expenses: [Expense] = [],
        stocktakes: [Stocktake] = [],
        members: [Member] = [],
        memberTransactions: [MemberTransaction] = [],
        categories: [String] = Ledger.defaultCategories,
        schemaVersion: Int = Ledger.currentSchemaVersion
    ) {
        self.products = products
        self.sales = sales
        self.returns = returns
        self.purchases = purchases
        self.expenses = expenses
        self.stocktakes = stocktakes
        self.members = members
        self.memberTransactions = memberTransactions
        self.categories = categories
        self.schemaVersion = schemaVersion
    }

    // 自定义 Codable：schema 3 及更早的备份没有 members / memberTransactions，
    // 解码时给空数组，并把 schemaVersion 升到当前版本，下次落盘就是新格式。
    private enum CodingKeys: String, CodingKey {
        case products, sales, returns, purchases, expenses, stocktakes
        case members, memberTransactions, categories, schemaVersion
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        products = try container.decode([Product].self, forKey: .products)
        sales = try container.decode([Sale].self, forKey: .sales)
        returns = try container.decode([SaleReturn].self, forKey: .returns)
        purchases = try container.decode([Purchase].self, forKey: .purchases)
        expenses = try container.decode([Expense].self, forKey: .expenses)
        stocktakes = try container.decode([Stocktake].self, forKey: .stocktakes)
        members = try container.decodeIfPresent([Member].self, forKey: .members) ?? []
        memberTransactions = try container.decodeIfPresent([MemberTransaction].self, forKey: .memberTransactions) ?? []
        categories = try container.decodeIfPresent([String].self, forKey: .categories) ?? Ledger.defaultCategories
        let decodedVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Ledger.currentSchemaVersion
        schemaVersion = max(decodedVersion, Ledger.currentSchemaVersion)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(products, forKey: .products)
        try container.encode(sales, forKey: .sales)
        try container.encode(returns, forKey: .returns)
        try container.encode(purchases, forKey: .purchases)
        try container.encode(expenses, forKey: .expenses)
        try container.encode(stocktakes, forKey: .stocktakes)
        try container.encode(members, forKey: .members)
        try container.encode(memberTransactions, forKey: .memberTransactions)
        try container.encode(categories, forKey: .categories)
        try container.encode(schemaVersion, forKey: .schemaVersion)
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
