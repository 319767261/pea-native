import Foundation

// MARK: - 业务错误

public enum LedgerError: Error, LocalizedError, Equatable, Sendable {
    case productNotFound
    case duplicateCode(String)
    case invalidQuantity
    case invalidPrice
    case invalidAmount
    case insufficientStock(available: Int)
    case returnExceedsSold(left: Int)

    public var errorDescription: String? {
        switch self {
        case .productNotFound:
            return "商品不存在，可能已被删除"
        case .duplicateCode(let code):
            return "货号 \(code) 已存在"
        case .invalidQuantity:
            return "数量至少为 1"
        case .invalidPrice:
            return "请填写有效的成交价"
        case .invalidAmount:
            return "请填写有效金额"
        case .insufficientStock(let available):
            return "库存不足，当前仅剩 \(available) 件"
        case .returnExceedsSold(let left):
            return "这件最多只能退 \(left) 件"
        }
    }
}

// MARK: - 可退商品池

/// 退货的检索键：优先用商品 ID；商品被删除后回落到货号，历史流水不会断。
public enum ReturnableKey: Hashable, Sendable {
    case product(UUID)
    case code(String)
}

public struct ReturnableItem: Identifiable, Hashable, Sendable {
    public var key: ReturnableKey
    public var productID: UUID?
    public var code: String
    public var name: String
    public var category: String
    public var sold: Int
    public var returned: Int
    public var lastPrice: Money
    public var lastCost: Money
    public var lastTime: Date

    public var id: ReturnableKey { key }
    /// 还能退几件
    public var left: Int { sold - returned }
}

// MARK: - 账本写入操作

extension Ledger {

    // MARK: 商品

    @discardableResult
    public mutating func addProduct(
        code: String,
        name: String,
        category: String,
        price: Money,
        cost: Money,
        stock: Int,
        lowStock: Int = 10,
        externalBarcode: Bool = false,
        at time: Date = .now
    ) throws -> Product {
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !trimmedCode.isEmpty else {
            throw LedgerError.productNotFound
        }
        guard price > .zero else { throw LedgerError.invalidPrice }
        guard self.product(code: trimmedCode) == nil else {
            throw LedgerError.duplicateCode(trimmedCode)
        }

        let product = Product(
            code: trimmedCode,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category,
            price: price,
            cost: cost,
            stock: max(0, stock),
            lowStock: lowStock,
            externalBarcode: externalBarcode,
            createdAt: time
        )
        products.append(product)
        if !categories.contains(category) { categories.append(category) }
        return product
    }

    public mutating func updateProduct(_ product: Product) throws {
        guard let index = products.firstIndex(where: { $0.id == product.id }) else {
            throw LedgerError.productNotFound
        }
        products[index] = product
        if !categories.contains(product.category) { categories.append(product.category) }
    }

    /// 删除商品不会删除历史销售与进货记录，报表口径保持不变。
    public mutating func deleteProduct(id: UUID) {
        products.removeAll { $0.id == id }
    }

    // MARK: 销售

    @discardableResult
    public mutating func recordSale(
        productID: UUID,
        quantity: Int,
        price: Money,
        at time: Date = .now
    ) throws -> Sale {
        guard quantity >= 1 else { throw LedgerError.invalidQuantity }
        guard let index = products.firstIndex(where: { $0.id == productID }) else {
            throw LedgerError.productNotFound
        }
        let product = products[index]
        guard quantity <= product.stock else {
            throw LedgerError.insufficientStock(available: product.stock)
        }
        guard price > .zero else { throw LedgerError.invalidPrice }

        let total = price * quantity
        let originalTotal = product.price * quantity
        let discount = max(.zero, originalTotal - total)
        let cost = product.cost
        let profit = total - cost * quantity

        let sale = Sale(
            time: time,
            productID: product.id,
            code: product.code,
            name: product.name,
            category: product.category,
            price: price,
            originalPrice: product.price,
            quantity: quantity,
            total: total,
            discount: discount,
            cost: cost,
            profit: profit
        )

        products[index].stock -= quantity
        sales.append(sale)
        return sale
    }

    // MARK: 退货池

    /// 只统计「卖出过、且还没退完」的货；商品已删除也能退。
    public func returnableItems() -> [ReturnableItem] {
        var map: [ReturnableKey: ReturnableItem] = [:]

        for sale in sales {
            let key: ReturnableKey = sale.productID.map { .product($0) } ?? .code(sale.code)
            if var item = map[key] {
                item.sold += sale.quantity
                if sale.time >= item.lastTime {
                    item.lastTime = sale.time
                    item.lastPrice = sale.price
                    item.lastCost = sale.cost
                }
                map[key] = item
            } else {
                map[key] = ReturnableItem(
                    key: key,
                    productID: sale.productID,
                    code: sale.code,
                    name: sale.name,
                    category: sale.category,
                    sold: sale.quantity,
                    returned: 0,
                    lastPrice: sale.price,
                    lastCost: sale.cost,
                    lastTime: sale.time
                )
            }
        }

        for record in returns {
            let key: ReturnableKey = record.productID.map { .product($0) } ?? .code(record.code)
            if var item = map[key] {
                item.returned += record.quantity
                map[key] = item
            }
        }

        return map.values
            .filter { $0.left > 0 }
            .sorted { $0.lastTime > $1.lastTime }
    }

    @discardableResult
    public mutating func recordReturn(
        key: ReturnableKey,
        quantity: Int,
        price: Money,
        at time: Date = .now
    ) throws -> SaleReturn {
        guard quantity >= 1 else { throw LedgerError.invalidQuantity }
        guard price > .zero else { throw LedgerError.invalidPrice }
        guard let item = returnableItems().first(where: { $0.key == key }) else {
            throw LedgerError.productNotFound
        }
        guard quantity <= item.left else {
            throw LedgerError.returnExceedsSold(left: item.left)
        }

        let total = price * quantity
        if let productID = item.productID, let index = products.firstIndex(where: { $0.id == productID }) {
            products[index].stock += quantity
        }

        let record = SaleReturn(
            time: time,
            productID: item.productID,
            code: item.code,
            name: item.name,
            category: item.category,
            price: price,
            quantity: quantity,
            total: total,
            cost: item.lastCost
        )
        returns.append(record)
        return record
    }

    // MARK: 进货

    /// 进货价会覆盖商品当前进价，之后的销售成本按新价计算。
    @discardableResult
    public mutating func recordPurchase(
        productID: UUID,
        quantity: Int,
        cost: Money,
        at time: Date = .now
    ) throws -> Purchase {
        guard quantity >= 1 else { throw LedgerError.invalidQuantity }
        guard cost > .zero else { throw LedgerError.invalidPrice }
        guard let index = products.firstIndex(where: { $0.id == productID }) else {
            throw LedgerError.productNotFound
        }

        let product = products[index]
        let total = cost * quantity
        products[index].stock += quantity
        products[index].cost = cost

        let record = Purchase(
            time: time,
            productID: product.id,
            code: product.code,
            name: product.name,
            category: product.category,
            cost: cost,
            quantity: quantity,
            total: total
        )
        purchases.append(record)
        return record
    }

    /// 扫到未知条码时建档 + 入库一步完成。
    @discardableResult
    public mutating func purchaseNewProduct(
        code: String,
        name: String,
        category: String,
        price: Money,
        cost: Money,
        quantity: Int,
        lowStock: Int = 10,
        at time: Date = .now
    ) throws -> Product {
        guard quantity >= 1 else { throw LedgerError.invalidQuantity }
        guard cost > .zero else { throw LedgerError.invalidPrice }
        let product = try addProduct(
            code: code,
            name: name,
            category: category,
            price: price,
            cost: cost,
            stock: 0,
            lowStock: lowStock,
            externalBarcode: true,
            at: time
        )
        try recordPurchase(productID: product.id, quantity: quantity, cost: cost, at: time)
        return product
    }

    // MARK: 费用

    @discardableResult
    public mutating func recordExpense(
        category: String,
        amount: Money,
        note: String = "",
        at time: Date = .now
    ) throws -> Expense {
        guard amount > .zero else { throw LedgerError.invalidAmount }
        let expense = Expense(time: time, category: category, amount: amount, note: note)
        expenses.append(expense)
        return expense
    }

    public mutating func updateExpense(_ expense: Expense) throws {
        guard expense.amount > .zero else { throw LedgerError.invalidAmount }
        guard let index = expenses.firstIndex(where: { $0.id == expense.id }) else {
            throw LedgerError.productNotFound
        }
        expenses[index] = expense
    }

    public mutating func deleteExpense(id: UUID) {
        expenses.removeAll { $0.id == id }
    }

    // MARK: 盘点

    /// 只记录有差异的行；盘点结果直接覆盖库存为实盘数。
    @discardableResult
    public mutating func applyStocktake(counts: [UUID: Int], at time: Date = .now) -> Stocktake {
        var lines: [StocktakeLine] = []
        for (productID, counted) in counts {
            guard let index = products.firstIndex(where: { $0.id == productID }) else { continue }
            let before = products[index].stock
            let after = max(0, counted)
            guard after != before else { continue }
            lines.append(
                StocktakeLine(
                    productID: productID,
                    name: products[index].name,
                    before: before,
                    after: after
                )
            )
            products[index].stock = after
        }
        lines.sort { $0.name < $1.name }
        let record = Stocktake(time: time, items: lines)
        stocktakes.append(record)
        return record
    }

    // MARK: 分类

    public mutating func addCategory(_ name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LedgerError.invalidAmount }
        guard !categories.contains(trimmed) else { throw LedgerError.duplicateCode(trimmed) }
        categories.append(trimmed)
    }

    /// 分类下还有商品时不允许删除，避免商品失去归属。
    public mutating func deleteCategory(_ name: String) throws {
        guard !products.contains(where: { $0.category == name }) else {
            throw LedgerError.duplicateCode(name)
        }
        categories.removeAll { $0 == name }
    }

    // MARK: 搜索

    public func searchProducts(keyword: String, category: String? = nil) -> [Product] {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return products.filter { product in
            let categoryOK = category == nil || product.category == category
            guard categoryOK else { return false }
            guard !key.isEmpty else { return true }
            return product.code.lowercased().contains(key) || product.name.lowercased().contains(key)
        }
    }
}
