import Foundation

// MARK: - 业务错误

public enum LedgerError: Error, LocalizedError, Equatable, Sendable {
    case productNotFound
    case saleNotFound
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
        case .saleNotFound:
            return "这条流水已经不存在了"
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
    /// 「先卖先退」时下一件要退的货，当时卖多少钱。
    /// 同款卖过两个价位时，退货页的默认退款额得按这一件算，而不是最近一次的价格。
    public var nextPrice: Money
    /// 还能退的每一件各自的成交价，按先卖先退排好队；退货页用它预估退款总额。
    public var pendingPrices: [Money]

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
        lowStock: Int = 3,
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
        // 每条成交已经退了几件
        var returnedBySale: [UUID: Int] = [:]
        for record in returns {
            if let id = record.saleID { returnedBySale[id, default: 0] += record.quantity }
        }

        // 按「先卖先退」，把还能退的每一件的成交价排成队
        var pending: [ReturnableKey: [Money]] = [:]
        for sale in sales.sorted(by: { $0.time < $1.time }) {
            let key: ReturnableKey = sale.productID.map { .product($0) } ?? .code(sale.code)
            let left = sale.quantity - (returnedBySale[sale.id] ?? 0)
            guard left > 0 else { continue }
            pending[key, default: []].append(contentsOf: Array(repeating: sale.price, count: left))
        }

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
                    lastTime: sale.time,
                    nextPrice: sale.price,
                    pendingPrices: []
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

        for key in map.keys {
            guard let prices = pending[key] else { continue }
            map[key]?.pendingPrices = prices
            if let first = prices.first { map[key]?.nextPrice = first }
        }

        return map.values
            .filter { $0.left > 0 }
            .sorted { $0.lastTime > $1.lastTime }
    }

    /// 记一笔退货。
    ///
    /// - 指定了 `saleID`（从成交记录里退）：整笔挂在那一单上，成本用那一单的快照。
    /// - 没指定（从「销售退货」页按商品汇总退）：按**先卖先退**摊到当时的几笔成交上，
    ///   每一件都用它自己那一单的成本冲减。同一件货两次进货价不同、又全部退光时，
    ///   成本才不会多冲或漏冲（以前统一按最近一次成本算，会把毛利算成正的）。
    /// - `useSalePrice` 为真时，每件按它当时卖出的价格退（退货页没改价时的默认行为）；
    ///   为假时统一按 `price` 退（用户手填了退款额）。
    ///
    /// 摊派后每笔退货都带着 `saleID`，所以流水页看到的「已退几件」和报表口径一致。
    @discardableResult
    public mutating func recordReturn(
        key: ReturnableKey,
        quantity: Int,
        price: Money,
        cost: Money? = nil,
        saleID: UUID? = nil,
        useSalePrice: Bool = false,
        at time: Date = .now
    ) throws -> [SaleReturn] {
        guard quantity >= 1 else { throw LedgerError.invalidQuantity }
        guard price > .zero else { throw LedgerError.invalidPrice }
        guard let item = returnableItems().first(where: { $0.key == key }) else {
            throw LedgerError.productNotFound
        }
        guard quantity <= item.left else {
            throw LedgerError.returnExceedsSold(left: item.left)
        }

        // 先算出这笔退货摊到哪几单、每单几件，全部校验通过后再动数据
        var plan: [(sale: Sale, quantity: Int)] = []
        if let saleID {
            guard let sale = sales.first(where: { $0.id == saleID }) else {
                throw LedgerError.saleNotFound
            }
            let left = max(0, sale.quantity - returnedQuantity(saleID: saleID))
            guard quantity <= left else {
                throw LedgerError.returnExceedsSold(left: left)
            }
            plan = [(sale, quantity)]
        } else {
            var remaining = quantity
            for sale in sales.sorted(by: { $0.time < $1.time }) {
                let saleKey: ReturnableKey = sale.productID.map { .product($0) } ?? .code(sale.code)
                guard saleKey == key else { continue }
                let left = max(0, sale.quantity - returnedQuantity(saleID: sale.id))
                guard left > 0 else { continue }
                let take = min(left, remaining)
                plan.append((sale, take))
                remaining -= take
                if remaining == 0 { break }
            }
            guard remaining == 0 else {
                throw LedgerError.returnExceedsSold(left: item.left)
            }
        }

        if let productID = item.productID, let index = products.firstIndex(where: { $0.id == productID }) {
            products[index].stock += quantity
        }

        var records: [SaleReturn] = []
        for entry in plan {
            let unitPrice = useSalePrice ? entry.sale.price : price
            records.append(
                SaleReturn(
                    time: time,
                    saleID: entry.sale.id,
                    productID: item.productID,
                    code: item.code,
                    name: item.name,
                    category: item.category,
                    price: unitPrice,
                    quantity: entry.quantity,
                    total: unitPrice * entry.quantity,
                    cost: cost ?? entry.sale.cost
                )
            )
        }
        returns.append(contentsOf: records)
        for record in records {
            if let id = record.saleID { refreshProfit(saleID: id) }
        }
        return records
    }

    /// 重算一条流水的净毛利：成交额 − 这一单退掉的款 − 成本 × 净件数。
    ///
    /// 不管退货是从流水页改件数来的，还是从「销售退货」页来的，都会走这里，
    /// 所以首页流水上那行「毛利」始终是扣掉退货之后的真实值。
    mutating func refreshProfit(saleID: UUID) {
        guard let index = sales.firstIndex(where: { $0.id == saleID }) else { return }
        var refund = Money.zero
        var returned = 0
        for record in returns where record.saleID == saleID {
            refund += record.total
            returned += record.quantity
        }
        let net = max(0, sales[index].quantity - returned)
        sales[index].profit = sales[index].total - refund - sales[index].cost * net
    }

    // MARK: 编辑成交

    /// 一条销售流水被编辑后的结果。
    public struct SaleEditOutcome: Sendable {
        /// 编辑后的流水（件数是原始成交件数，不减去退货）
        public var sale: Sale
        /// 件数改少时自动生成的那笔退货
        public var returnRecord: SaleReturn?
        /// 这次编辑净退掉了几件
        public var returnedQuantity: Int
        /// 编辑时这条流水原本已退过几件
        public var alreadyReturned: Int
    }

    /// 这条流水已经退掉几件（只看绑定到它身上的退货记录）。
    public func returnedQuantity(saleID: UUID) -> Int {
        returns.reduce(0) { $0 + ($1.saleID == saleID ? $1.quantity : 0) }
    }

    /// 这条流水当前净成交件数 = 成交件数 − 已退件数。
    public func netQuantity(of sale: Sale) -> Int {
        max(0, sale.quantity - returnedQuantity(saleID: sale.id))
    }

    /// 这条流水退掉的钱
    public func refundAmount(on saleID: UUID) -> Money {
        returns.reduce(Money.zero) { $0 + ($1.saleID == saleID ? $1.total : .zero) }
    }

    /// 这条流水当前实收 = 成交额 − 退款
    public func netAmount(of sale: Sale) -> Money {
        sale.total - refundAmount(on: sale.id)
    }

    /// 编辑一条成交：改件数、改单价。
    ///
    /// `quantity` 传的是**净成交件数**：
    /// - 改少 —— 差额按退货处理，生成一笔绑定到这条流水的退货记录，库存同步退回。
    ///   这样原始成交记录保持不动，「退货」页和报表里也能看到这笔退货，
    ///   净销售额、毛利、库存三者一起对上。
    /// - 改多 —— 相当于补录，直接加在流水上并扣掉相应用库存。
    public mutating func editSale(
        id: UUID,
        quantity: Int,
        price: Money,
        at time: Date? = nil
    ) throws -> SaleEditOutcome {
        guard let index = sales.firstIndex(where: { $0.id == id }) else {
            throw LedgerError.saleNotFound
        }
        guard quantity >= 0 else { throw LedgerError.invalidQuantity }
        guard price > .zero else { throw LedgerError.invalidPrice }

        var sale = sales[index]
        let oldPrice = sale.price
        let alreadyReturned = returnedQuantity(saleID: id)
        let net = max(0, sale.quantity - alreadyReturned)
        var returnRecord: SaleReturn?
        var returnedNow = 0

        if quantity < net {
            // 退掉差额：走退货记录，钱按这次填的单价退
            let back = net - quantity
            let key: ReturnableKey = sale.productID.map { .product($0) } ?? .code(sale.code)
            returnRecord = try recordReturn(
                key: key,
                quantity: back,
                price: price,
                cost: sale.cost,
                saleID: sale.id
            ).first
            returnedNow = back
        } else if quantity > net {
            // 顾客又说不退了 / 记漏了件数。先撤销这单已有的退货，剩下的才是真的补录，
            // 这样「退 1 件又反悔」不会把成交件数从 2 悄悄改成 3。
            let extra = quantity - net
            var cancellable = 0
            for record in returns where record.saleID == id {
                cancellable += record.quantity
            }
            let addBack = max(0, extra - cancellable)

            if let productID = sale.productID,
               let productIndex = products.firstIndex(where: { $0.id == productID }) {
                guard extra <= products[productIndex].stock else {
                    throw LedgerError.insufficientStock(available: products[productIndex].stock)
                }
                products[productIndex].stock -= extra
            } else if addBack > 0 {
                throw LedgerError.productNotFound
            }

            var toCancel = extra
            for i in returns.indices.reversed() where returns[i].saleID == id && toCancel > 0 {
                let take = min(returns[i].quantity, toCancel)
                returns[i].quantity -= take
                returns[i].total = returns[i].price * returns[i].quantity
                toCancel -= take
            }
            returns.removeAll { $0.saleID == id && $0.quantity <= 0 }

            if addBack > 0 { sale.quantity += addBack }
        }

        // 改单价时，这条流水之前退过的款也跟着改成新单价，
        // 否则「卖了 3 件、退过 1 件、把单价从 99 改成 89」会算出 3×89 − 1×99 的怪数
        if price != oldPrice {
            for i in returns.indices where returns[i].saleID == id {
                returns[i].price = price
                returns[i].total = price * returns[i].quantity
            }
        }

        // 当时记错日子的话，把这条流水整体挪到正确的日期。件数、退款、成本都不动，
        // 只是换一天入账——报表的日结、区间统计会跟着变。
        if let time { sale.time = time }

        sale.price = price
        sale.total = price * sale.quantity
        sale.discount = max(.zero, sale.originalPrice * sale.quantity - sale.total)
        sales[index] = sale
        // 毛利要带上这单的退货一起算，不能只按成交额减成本
        refreshProfit(saleID: id)

        return SaleEditOutcome(
            sale: sale,
            returnRecord: returnRecord,
            returnedQuantity: returnedNow,
            alreadyReturned: alreadyReturned
        )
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
        lowStock: Int = 3,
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
