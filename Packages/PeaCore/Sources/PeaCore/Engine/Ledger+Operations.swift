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
    case memberNotFound
    case memberInactive(String)
    case invalidMemberName
    case invalidMemberField(String)
    case duplicateMemberPhone(String)
    case duplicateMemberNo(String)
    case insufficientMemberBalance(available: Money)
    case insufficientMemberPoints(available: Int)
    case invalidPointsRedemption
    case memberCannotDelete(String)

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
        case .memberNotFound:
            return "会员不存在，可能已被删除"
        case .memberInactive(let name):
            return "会员「\(name)」已停用，不能开单或充值"
        case .invalidMemberName:
            return "请填写会员姓名"
        case .invalidMemberField(let message):
            return message
        case .duplicateMemberPhone(let phone):
            return "手机号 \(phone) 已有会员档案"
        case .duplicateMemberNo(let memberNo):
            return "会员号 \(memberNo) 已存在"
        case .insufficientMemberBalance(let available):
            return "储值余额不足，当前余额 \(available.formatted)"
        case .insufficientMemberPoints(let available):
            return "积分不足，当前积分 \(available) 分"
        case .invalidPointsRedemption:
            return "积分抵扣须为 100 的倍数（100 分抵 ¥1）"
        case .memberCannotDelete(let message):
            return message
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

    /// 开单。挂会员时可同时用储值支付、积分抵扣：
    /// 现金 + 储值支付 + 积分抵扣额 = 成交总额，抵扣不改总额与毛利口径；
    /// 积分按实付（现金 + 储值）的整元数发放。散客（memberID 为 nil）流程与原来一致。
    @discardableResult
    public mutating func recordSale(
        productID: UUID,
        quantity: Int,
        price: Money,
        memberID: UUID? = nil,
        balancePayment: Money = .zero,
        pointsToRedeem: Int = 0,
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

        // 会员校验全部在动数据之前做完，抛错不留半截账
        var member: Member?
        var pointsEarned = 0
        if let memberID {
            guard let found = self.member(id: memberID) else {
                throw LedgerError.memberNotFound
            }
            guard found.isActive else { throw LedgerError.memberInactive(found.name) }
            guard balancePayment >= .zero else { throw LedgerError.invalidAmount }
            guard pointsToRedeem >= 0,
                  pointsToRedeem % MemberRules.pointsPerYuanRedemption == 0 else {
                throw LedgerError.invalidPointsRedemption
            }
            guard balancePayment <= found.balance else {
                throw LedgerError.insufficientMemberBalance(available: found.balance)
            }
            guard pointsToRedeem <= found.points else {
                throw LedgerError.insufficientMemberPoints(available: found.points)
            }
            let redemptionValue = MemberRules.redemptionValue(points: pointsToRedeem)
            guard balancePayment + redemptionValue <= total else {
                throw LedgerError.invalidAmount
            }
            member = found
            // 实付 = 现金 + 储值 = 总额 − 抵扣额，每满 ¥1 得 1 分
            pointsEarned = MemberRules.pointsEarned(paidAmount: total - redemptionValue)
        } else {
            guard balancePayment.isZero, pointsToRedeem == 0 else {
                throw LedgerError.invalidMemberField("散客开单不能使用储值或积分，请先选择会员")
            }
        }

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
            profit: profit,
            memberID: member?.id,
            memberName: member?.name,
            // 会员让利口径：标价总额 − 成交总额（手动改价低于会员价也算在内）
            memberDiscount: member == nil ? .zero : discount,
            balancePaid: member == nil ? .zero : balancePayment,
            pointsEarned: pointsEarned,
            pointsRedeemed: member == nil ? 0 : pointsToRedeem
        )

        products[index].stock -= quantity
        sales.append(sale)

        if let member {
            var note = "消费 \(product.name) ×\(quantity)"
            if balancePayment > .zero { note += "，储值支付 \(balancePayment.formatted)" }
            if pointsToRedeem > 0 { note += "，积分抵扣 \(pointsToRedeem) 分" }
            if pointsEarned > 0 { note += "，得 \(pointsEarned) 分" }
            // 前面已校验余额足，这里不会抛错；用 try 保持账务入口统一
            try applyMemberDelta(
                memberID: member.id,
                balanceDelta: -balancePayment,
                pointsDelta: pointsEarned - pointsToRedeem,
                type: .sale,
                relatedSaleID: sale.id,
                note: note,
                at: time,
                totalSpentDelta: total
            )
        }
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
        // 在副本上算，任何一步抛错都不改原账本（会员账多步落账时尤其重要）
        var working = self
        let records = try working.recordReturnInternal(
            key: key, quantity: quantity, price: price, cost: cost,
            saleID: saleID, useSalePrice: useSalePrice, at: time
        )
        self = working
        return records
    }

    @discardableResult
    mutating func recordReturnInternal(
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

        // 会员单先确认会员还在（正常情况下有历史流水的会员删不掉，
        // 这里防的是导入了不一致的备份），确认完再动数据
        for entry in plan {
            if let memberID = entry.sale.memberID, self.member(id: memberID) == nil {
                throw LedgerError.memberNotFound
            }
        }

        if let productID = item.productID, let index = products.firstIndex(where: { $0.id == productID }) {
            products[index].stock += quantity
        }

        var records: [SaleReturn] = []
        // 每摊到一单的会员冲减，先算好再统一落账
        var memberSettlements: [(memberID: UUID, sale: Sale, quantity: Int, balanceRefund: Money, pointsDelta: Int, totalSpentDelta: Money)] = []
        for entry in plan {
            let unitPrice = useSalePrice ? entry.sale.price : price
            var balanceRefund = Money.zero
            var pointsDeducted = 0
            var pointsRefunded = 0
            if let memberID = entry.sale.memberID {
                // 累计比例法：先算「累计退到现在一共应退多少」，再减掉之前已退的，
                // 多次退货不产生舍入漂移，全退恰好退完储值/积分。
                // 比例按件数算（退款单价手填得与原价不同时，会员账仍按原单比例冲减，
                // 累计消费也按原单总额比例冲减，不跟手填退款额走）。
                let returnedBefore = returnedQuantity(saleID: entry.sale.id)
                let returnedAfter = returnedBefore + entry.quantity
                let sums = memberReturnSums(saleID: entry.sale.id)
                balanceRefund = Ledger.memberMoneyProportion(
                    total: entry.sale.balancePaid, numerator: returnedAfter, denominator: entry.sale.quantity
                ) - sums.balanceRefund
                pointsDeducted = Ledger.memberPointsProportion(
                    total: entry.sale.pointsEarned, numerator: returnedAfter, denominator: entry.sale.quantity
                ) - sums.pointsDeducted
                pointsRefunded = Ledger.memberPointsProportion(
                    total: entry.sale.pointsRedeemed, numerator: returnedAfter, denominator: entry.sale.quantity
                ) - sums.pointsRefunded
                let spentBefore = Ledger.memberMoneyProportion(
                    total: entry.sale.total, numerator: returnedBefore, denominator: entry.sale.quantity
                )
                let spentAfter = Ledger.memberMoneyProportion(
                    total: entry.sale.total, numerator: returnedAfter, denominator: entry.sale.quantity
                )
                memberSettlements.append((
                    memberID: memberID,
                    sale: entry.sale,
                    quantity: entry.quantity,
                    balanceRefund: balanceRefund,
                    // 退回已抵扣积分、扣回已得积分；扣回后积分允许为负
                    // （顾客已把积分花掉又退货时，欠分记在积分余额里）
                    pointsDelta: pointsRefunded - pointsDeducted,
                    totalSpentDelta: -(spentAfter - spentBefore)
                ))
            }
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
                    cost: cost ?? entry.sale.cost,
                    memberID: entry.sale.memberID,
                    balanceRefund: balanceRefund,
                    pointsDeducted: pointsDeducted,
                    pointsRefunded: pointsRefunded
                )
            )
        }
        returns.append(contentsOf: records)
        for record in records {
            if let id = record.saleID { refreshProfit(saleID: id) }
        }
        for settlement in memberSettlements {
            var note = "退货 \(settlement.sale.name) ×\(settlement.quantity)"
            if settlement.balanceRefund > .zero {
                note += "，退回储值 \(settlement.balanceRefund.formatted)"
            }
            if settlement.pointsDelta != 0 {
                note += settlement.pointsDelta > 0
                    ? "，积分 +\(settlement.pointsDelta)"
                    : "，积分 \(settlement.pointsDelta)"
            }
            // balanceRefund 为正（入账），不会把余额扣成负数
            try applyMemberDelta(
                memberID: settlement.memberID,
                balanceDelta: settlement.balanceRefund,
                pointsDelta: settlement.pointsDelta,
                type: .saleReturn,
                relatedSaleID: settlement.sale.id,
                note: note,
                at: time,
                totalSpentDelta: settlement.totalSpentDelta
            )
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
    ///   净销售额、毛利、库存三者一起对上。会员单的储值/积分由退货逻辑冲减。
    /// - 改多 —— 先撤销这单已有的退货（会员账反向扣回储值、恢复积分，
    ///   余额不足以扣回时抛错且不改数据），剩下的才是补录，按现金补得积分。
    /// - 改价 —— 会员积分按净额差调整；储值净支付超过新净额的部分退回余额；
    ///   积分抵扣超过新净额的部分退回积分。Sale 上的会员字段随之重定基，
    ///   之后再退货仍按累计比例对得上。
    ///
    /// 整个编辑在账本副本上算，全部成功才写回，抛错不留半截数据。
    public mutating func editSale(
        id: UUID,
        quantity: Int,
        price: Money,
        at time: Date? = nil
    ) throws -> SaleEditOutcome {
        var working = self
        let outcome = try working.editSaleInternal(id: id, quantity: quantity, price: price, at: time)
        self = working
        return outcome
    }

    mutating func editSaleInternal(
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
        var addBackQuantity = 0

        // 会员单的编辑前快照：最后统一校正累计消费，并判断会员是否还在
        let memberID = sale.memberID
        var memberTotalSpentBefore = Money.zero
        let oldNetAmount = netAmount(of: sale)
        if let memberID {
            guard let member = self.member(id: memberID) else {
                throw LedgerError.memberNotFound
            }
            memberTotalSpentBefore = member.totalSpent
        }

        if quantity < net {
            // 退掉差额：走退货记录，钱按这次填的单价退；
            // 会员储值/积分冲减在 recordReturn 里按累计比例处理
            let back = net - quantity
            let key: ReturnableKey = sale.productID.map { .product($0) } ?? .code(sale.code)
            returnRecord = try recordReturnInternal(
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
            let cancelled = min(extra, cancellable)
            let addBack = max(0, extra - cancellable)
            addBackQuantity = addBack

            if let productID = sale.productID,
               let productIndex = products.firstIndex(where: { $0.id == productID }) {
                guard extra <= products[productIndex].stock else {
                    throw LedgerError.insufficientStock(available: products[productIndex].stock)
                }
            } else if addBack > 0 {
                throw LedgerError.productNotFound
            }

            // 撤销退货的会员账先算清：要从余额扣回多少、积分怎么恢复。
            // 余额不足（退回的储值已经被花掉）时抛错，整笔编辑不生效，
            // 而不是把余额扣成负数或静默少扣。
            var undoBalanceDeduction = Money.zero
            var undoPointsDelta = 0
            var newBalanceRefundTotal = Money.zero
            var newPointsDeductedTotal = 0
            var newPointsRefundedTotal = 0
            if let memberID, cancelled > 0 {
                guard let member = self.member(id: memberID) else {
                    throw LedgerError.memberNotFound
                }
                let sums = memberReturnSums(saleID: id)
                let remainingReturned = alreadyReturned - cancelled
                newBalanceRefundTotal = Ledger.memberMoneyProportion(
                    total: sale.balancePaid, numerator: remainingReturned, denominator: sale.quantity
                )
                newPointsDeductedTotal = Ledger.memberPointsProportion(
                    total: sale.pointsEarned, numerator: remainingReturned, denominator: sale.quantity
                )
                newPointsRefundedTotal = Ledger.memberPointsProportion(
                    total: sale.pointsRedeemed, numerator: remainingReturned, denominator: sale.quantity
                )
                undoBalanceDeduction = sums.balanceRefund - newBalanceRefundTotal
                // 恢复被扣回的已得积分，重新扣掉当时退回的已抵扣积分
                undoPointsDelta = (sums.pointsDeducted - newPointsDeductedTotal)
                    - (sums.pointsRefunded - newPointsRefundedTotal)
                guard undoBalanceDeduction <= member.balance else {
                    throw LedgerError.insufficientMemberBalance(available: member.balance)
                }
            }

            if let productID = sale.productID,
               let productIndex = products.firstIndex(where: { $0.id == productID }) {
                products[productIndex].stock -= extra
            }

            var toCancel = extra
            for i in returns.indices.reversed() where returns[i].saleID == id && toCancel > 0 {
                let take = min(returns[i].quantity, toCancel)
                returns[i].quantity -= take
                returns[i].total = returns[i].price * returns[i].quantity
                toCancel -= take
            }
            returns.removeAll { $0.saleID == id && $0.quantity <= 0 }

            if let memberID, cancelled > 0 {
                // 剩余退货记录的会员字段重新摊平，保持累计比例不变式
                redistributeMemberReturnAllocation(
                    saleID: id,
                    balanceRefundTotal: newBalanceRefundTotal,
                    pointsDeductedTotal: newPointsDeductedTotal,
                    pointsRefundedTotal: newPointsRefundedTotal
                )
                var note = "撤销退货 \(sale.name) ×\(cancelled)"
                if undoBalanceDeduction > .zero {
                    note += "，扣回储值 \(undoBalanceDeduction.formatted)"
                }
                if undoPointsDelta != 0 {
                    note += undoPointsDelta > 0
                        ? "，积分 +\(undoPointsDelta)"
                        : "，积分 \(undoPointsDelta)"
                }
                try applyMemberDelta(
                    memberID: memberID,
                    balanceDelta: -undoBalanceDeduction,
                    pointsDelta: undoPointsDelta,
                    type: .saleReturn,
                    relatedSaleID: id,
                    note: note,
                    at: time ?? .now,
                    totalSpentDelta: oldPrice * cancelled
                )
            }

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
        if memberID != nil {
            sale.memberDiscount = sale.discount
        }
        sales[index] = sale
        // 毛利要带上这单的退货一起算，不能只按成交额减成本
        refreshProfit(saleID: id)

        // 改价 / 补录后的会员账校正。纯改件数（退货或撤销退货）已在上面
        // 按累计比例处理完，这里只处理净额本身变了的情形。
        if let memberID, price != oldPrice || addBackQuantity > 0 {
            try adjustMemberAccountAfterEdit(
                saleIndex: index,
                memberID: memberID,
                memberTotalSpentBefore: memberTotalSpentBefore,
                oldNetAmount: oldNetAmount,
                addBackQuantity: addBackQuantity,
                at: time ?? .now
            )
        }

        // 结果以账本里的最终流水为准（毛利、会员字段都已校正）
        let finalSale = sales[index]
        if let record = returnRecord {
            returnRecord = returns.first { $0.id == record.id } ?? record
        }
        return SaleEditOutcome(
            sale: finalSale,
            returnRecord: returnRecord,
            returnedQuantity: returnedNow,
            alreadyReturned: alreadyReturned
        )
    }

    /// 编辑成交改价/补录后，把会员账校正到新净额：
    /// - 储值净支付（已付 − 已退）超过新净额可容纳的部分，退回余额；
    /// - 积分抵扣净额超过新净额的部分，退回积分；
    /// - 已得积分按新净额重算（补录件数按现金付，净额增加自然补得积分；
    ///   改价则按净额差增减），差额记到会员积分上，允许扣成负数；
    /// - 累计消费校正为「编辑前 + 新净额 − 旧净额」，与退货/撤销步骤的
    ///   增减合并后恰好等于这单净额的变化，不重复记账；
    /// - Sale 上的 balancePaid / pointsEarned / pointsRedeemed 重定基为
    ///   当前有效口径，各退货记录字段重新摊平，之后再退货仍按累计比例对账。
    mutating func adjustMemberAccountAfterEdit(
        saleIndex: Int,
        memberID: UUID,
        memberTotalSpentBefore: Money,
        oldNetAmount: Money,
        addBackQuantity: Int,
        at time: Date
    ) throws {
        let sale = sales[saleIndex]
        let returned = returnedQuantity(saleID: sale.id)
        let netQuantity = max(0, sale.quantity - returned)
        let newNetAmount = netAmount(of: sale)
        let sums = memberReturnSums(saleID: sale.id)

        let balanceNetBefore = sale.balancePaid - sums.balanceRefund
        let redeemedNetBefore = sale.pointsRedeemed - sums.pointsRefunded
        let earnedNetBefore = sale.pointsEarned - sums.pointsDeducted

        // 新净额最多能容纳多少积分抵扣（1 分 = 1 分钱）
        let netCents = newNetAmount > .zero
            ? NSDecimalNumber(decimal: newNetAmount.amount * 100).intValue
            : 0
        let redeemedNetTarget = min(redeemedNetBefore, max(0, netCents))
        let redeemedValueTarget = MemberRules.redemptionValue(points: redeemedNetTarget)
        // 现金应收不能为负：储值净支付最多到「新净额 − 抵扣额」
        let balanceCapacity = max(.zero, newNetAmount - redeemedValueTarget)
        let balanceNetTarget = min(balanceNetBefore, balanceCapacity)
        let earnedNetTarget = MemberRules.pointsEarned(
            paidAmount: max(.zero, newNetAmount - redeemedValueTarget)
        )

        let balanceDelta = balanceNetBefore - balanceNetTarget
        let pointsDelta = (earnedNetTarget - earnedNetBefore)
            + (redeemedNetBefore - redeemedNetTarget)

        guard let member = self.member(id: memberID) else {
            throw LedgerError.memberNotFound
        }
        let desiredTotalSpent = memberTotalSpentBefore + (newNetAmount - oldNetAmount)
        let totalSpentCorrection = desiredTotalSpent - member.totalSpent

        var note = addBackQuantity > 0 ? "补录件数 \(sale.name) ×\(addBackQuantity)" : "编辑成交改价 \(sale.name)"
        if balanceDelta > .zero { note += "，退回储值 \(balanceDelta.formatted)" }
        if pointsDelta != 0 {
            note += pointsDelta > 0 ? "，积分 +\(pointsDelta)" : "，积分 \(pointsDelta)"
        }
        try applyMemberDelta(
            memberID: memberID,
            balanceDelta: balanceDelta,
            pointsDelta: pointsDelta,
            type: balanceDelta > .zero ? .saleReturn : .sale,
            relatedSaleID: sale.id,
            note: note,
            at: time,
            totalSpentDelta: totalSpentCorrection
        )

        // 重定基：让「字段值 − 已退合计 = 目标净额」，且已退合计恰好是
        // 字段值按已退件数的累计比例，之后退货的累计比例公式继续成立。
        if netQuantity > 0 {
            let newBalancePaid = Money(
                balanceNetTarget.amount * Decimal(sale.quantity) / Decimal(netQuantity)
            )
            let newPointsRedeemed = Ledger.memberPointsProportion(
                total: redeemedNetTarget * sale.quantity,
                numerator: 1,
                denominator: netQuantity
            )
            let newPointsEarned = Ledger.memberPointsProportion(
                total: earnedNetTarget * sale.quantity,
                numerator: 1,
                denominator: netQuantity
            )
            sales[saleIndex].balancePaid = newBalancePaid
            sales[saleIndex].pointsRedeemed = newPointsRedeemed
            sales[saleIndex].pointsEarned = newPointsEarned
            redistributeMemberReturnAllocation(
                saleID: sale.id,
                balanceRefundTotal: Ledger.memberMoneyProportion(
                    total: newBalancePaid, numerator: returned, denominator: sale.quantity
                ),
                pointsDeductedTotal: Ledger.memberPointsProportion(
                    total: newPointsEarned, numerator: returned, denominator: sale.quantity
                ),
                pointsRefundedTotal: Ledger.memberPointsProportion(
                    total: newPointsRedeemed, numerator: returned, denominator: sale.quantity
                )
            )
        } else {
            // 已全退：净额为 0，字段值收敛到已退合计，净支付恰好为 0
            sales[saleIndex].balancePaid = sums.balanceRefund
            sales[saleIndex].pointsRedeemed = sums.pointsRefunded
            sales[saleIndex].pointsEarned = sums.pointsDeducted
        }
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
