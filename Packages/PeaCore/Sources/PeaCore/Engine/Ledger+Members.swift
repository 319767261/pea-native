import Foundation

// MARK: - 会员档案与账务操作
//
// 口径速记（详见 README「会员系统」一节）：
// - 充值不算销售收入，只是把钱变成店铺欠顾客的储值负债；
//   余额消费时销售照常入账，同一笔钱不会记两次收入。
// - 积分抵扣是支付方式：成交总额与毛利不变，现金 + 储值 + 抵扣额 = 成交总额。
// - 退货按原单累计比例退储值、退已抵扣积分、扣已得积分（累计比例法，
//   多次退货不产生舍入漂移，全退恰好退完）。扣回后积分允许为负。

extension Ledger {

    // MARK: 查询

    public func member(id: UUID) -> Member? {
        members.first { $0.id == id }
    }

    /// 按姓名 / 手机号 / 会员号搜索（大小写不敏感，空关键词返回全部）。
    /// 排序：启用的在前，其次按会员号，列表顺序稳定不跳。
    public func searchMembers(keyword: String) -> [Member] {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matched = members.filter { member in
            guard !key.isEmpty else { return true }
            return member.name.lowercased().contains(key)
                || member.phone.lowercased().contains(key)
                || member.memberNo.lowercased().contains(key)
        }
        return matched.sorted { lhs, rhs in
            if lhs.isActive != rhs.isActive { return lhs.isActive }
            return lhs.memberNo < rhs.memberNo
        }
    }

    /// 全部会员储值余额合计（店铺欠顾客的钱）
    public var totalMemberBalance: Money {
        members.reduce(Money.zero) { $0 + $1.balance }
    }

    /// 全部会员积分合计（可能含负积分会员）
    public var totalMemberPoints: Int {
        members.reduce(0) { $0 + $1.points }
    }

    public var activeMemberCount: Int {
        members.filter { $0.isActive }.count
    }

    /// 某会员的账务流水，新的在前
    public func memberTransactions(for memberID: UUID) -> [MemberTransaction] {
        memberTransactions
            .filter { $0.memberID == memberID }
            .sorted { $0.time > $1.time }
    }

    /// 某会员的消费记录，新的在前
    public func memberSales(for memberID: UUID) -> [Sale] {
        sales
            .filter { $0.memberID == memberID }
            .sorted { $0.time > $1.time }
    }

    /// 该会员能不能删除：有余额、积分、累计消费或任何历史流水都不能删，
    /// 只能停用；只有误建且从未发生账务的会员可以删。
    public func canDeleteMember(id: UUID) -> Bool {
        guard let member = self.member(id: id) else { return false }
        guard member.balance.isZero, member.points == 0, member.totalSpent.isZero else {
            return false
        }
        if memberTransactions.contains(where: { $0.memberID == id }) { return false }
        if sales.contains(where: { $0.memberID == id }) { return false }
        if returns.contains(where: { $0.memberID == id }) { return false }
        return true
    }

    // MARK: 建档 / 编辑 / 删除

    /// 下一个会员号：取现有 M 开头编号最大值 +1，如 M0001。
    /// 手工改过的非 M 编号不参与计算；删掉最高号的误建会员后号码可能被复用，
    /// 但那种会员没有任何账务，不会和历史流水撞号。
    func nextMemberNo() -> String {
        var maxNumber = 0
        for member in members {
            let no = member.memberNo
            guard no.hasPrefix("M") else { continue }
            if let number = Int(no.dropFirst()), number > maxNumber {
                maxNumber = number
            }
        }
        return String(format: "M%04d", maxNumber + 1)
    }

    /// 手机号唯一性比较时忽略空格与连字符，避免「138 0000」和「1380000」建两个档。
    static func normalizedPhone(_ phone: String) -> String {
        phone.filter { $0 != " " && $0 != "-" }
    }

    @discardableResult
    public mutating func addMember(
        name: String,
        phone: String = "",
        level: MemberLevel = .regular,
        note: String = "",
        at time: Date = .now
    ) throws -> Member {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw LedgerError.invalidMemberName }
        let trimmedPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPhone.isEmpty {
            let normalized = Ledger.normalizedPhone(trimmedPhone)
            guard !members.contains(where: { Ledger.normalizedPhone($0.phone) == normalized }) else {
                throw LedgerError.duplicateMemberPhone(trimmedPhone)
            }
        }
        let member = Member(
            memberNo: nextMemberNo(),
            name: trimmedName,
            phone: trimmedPhone,
            level: level,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            createdAt: time
        )
        members.append(member)
        return member
    }

    /// 更新会员档案（姓名/手机号/等级/备注/停用启用）。
    /// 余额、积分、累计消费、建档时间以账本里的为准，传进来的值会被忽略——
    /// 账务只能走充值/消费/退货/手动调整，不允许借编辑档案改账。
    @discardableResult
    public mutating func updateMember(_ member: Member) throws -> Member {
        guard let index = members.firstIndex(where: { $0.id == member.id }) else {
            throw LedgerError.memberNotFound
        }
        let trimmedName = member.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw LedgerError.invalidMemberName }
        let trimmedPhone = member.phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNo = member.memberNo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedNo.isEmpty else { throw LedgerError.invalidMemberField("会员号不能为空") }
        for other in members where other.id != member.id {
            if other.memberNo == trimmedNo {
                throw LedgerError.duplicateMemberNo(trimmedNo)
            }
            if !trimmedPhone.isEmpty,
               Ledger.normalizedPhone(other.phone) == Ledger.normalizedPhone(trimmedPhone) {
                throw LedgerError.duplicateMemberPhone(trimmedPhone)
            }
        }
        var updated = members[index]
        updated.memberNo = trimmedNo
        updated.name = trimmedName
        updated.phone = trimmedPhone
        updated.level = member.level
        updated.note = member.note.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.isActive = member.isActive
        members[index] = updated
        return updated
    }

    public mutating func deleteMember(id: UUID) throws {
        guard self.member(id: id) != nil else { throw LedgerError.memberNotFound }
        guard canDeleteMember(id: id) else {
            throw LedgerError.memberCannotDelete("该会员有余额、积分或历史流水，不能删除，只能停用")
        }
        members.removeAll { $0.id == id }
    }

    // MARK: 充值 / 手动调整

    /// 储值充值：实收 + 赠送一起入余额，记一笔流水。
    /// 充值不计入销售收入（负债），之后用余额消费时销售才入账。
    @discardableResult
    public mutating func rechargeMember(
        id: UUID,
        paidAmount: Money,
        bonusAmount: Money = .zero,
        note: String = "",
        at time: Date = .now
    ) throws -> MemberTransaction {
        guard let member = self.member(id: id) else { throw LedgerError.memberNotFound }
        guard member.isActive else { throw LedgerError.memberInactive(member.name) }
        guard paidAmount > .zero else { throw LedgerError.invalidAmount }
        guard bonusAmount >= .zero else { throw LedgerError.invalidAmount }

        var text = "充值 \(paidAmount.formatted)"
        if bonusAmount > .zero { text += "，赠送 \(bonusAmount.formatted)" }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNote.isEmpty { text += "（\(trimmedNote)）" }

        return try applyMemberDelta(
            memberID: id,
            balanceDelta: paidAmount + bonusAmount,
            pointsDelta: 0,
            type: .recharge,
            relatedSaleID: nil,
            note: text,
            at: time
        )
    }

    /// 手动调整余额/积分（纠错、活动赠分等）。备注必填，调整后余额不得为负；
    /// 积分调整后允许为负（与退货扣回同一口径）。
    /// 停用会员也允许调整，方便停用后纠错对账。
    @discardableResult
    public mutating func adjustMember(
        id: UUID,
        balanceDelta: Money = .zero,
        pointsDelta: Int = 0,
        note: String,
        at time: Date = .now
    ) throws -> MemberTransaction {
        guard self.member(id: id) != nil else { throw LedgerError.memberNotFound }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedNote.isEmpty else {
            throw LedgerError.invalidMemberField("手动调整必须填写备注")
        }
        guard !balanceDelta.isZero || pointsDelta != 0 else {
            throw LedgerError.invalidAmount
        }
        return try applyMemberDelta(
            memberID: id,
            balanceDelta: balanceDelta,
            pointsDelta: pointsDelta,
            type: .manualAdjust,
            relatedSaleID: nil,
            note: trimmedNote,
            at: time
        )
    }

    // MARK: 内部账务工具（开单/退货/编辑成交共用）

    /// 给会员记一笔账：改余额/积分/累计消费，并写一条带变动后快照的流水。
    /// 余额扣成负数时抛错且不改数据——调用方应先校验，这里是最后一道防线。
    @discardableResult
    mutating func applyMemberDelta(
        memberID: UUID,
        balanceDelta: Money,
        pointsDelta: Int,
        type: MemberTransactionType,
        relatedSaleID: UUID?,
        note: String,
        at time: Date,
        totalSpentDelta: Money = .zero
    ) throws -> MemberTransaction {
        guard let index = members.firstIndex(where: { $0.id == memberID }) else {
            throw LedgerError.memberNotFound
        }
        let newBalance = members[index].balance + balanceDelta
        guard newBalance >= .zero else {
            throw LedgerError.insufficientMemberBalance(available: members[index].balance)
        }
        members[index].balance = newBalance
        members[index].points += pointsDelta
        members[index].totalSpent += totalSpentDelta
        let transaction = MemberTransaction(
            memberID: memberID,
            time: time,
            type: type,
            balanceDelta: balanceDelta,
            pointsDelta: pointsDelta,
            balanceAfter: members[index].balance,
            pointsAfter: members[index].points,
            relatedSaleID: relatedSaleID,
            note: note
        )
        memberTransactions.append(transaction)
        return transaction
    }

    /// 累计比例（金额版）：total × numerator/denominator，四舍五入到分。
    /// numerator 达到 denominator 时恰好等于 total，全退不多退一分。
    static func memberMoneyProportion(total: Money, numerator: Int, denominator: Int) -> Money {
        guard denominator > 0, numerator > 0 else { return .zero }
        if numerator >= denominator { return total }
        return Money(total.amount * Decimal(numerator) / Decimal(denominator))
    }

    /// 累计比例（积分版）：四舍五入到整数分，全退恰好等于 total。
    static func memberPointsProportion(total: Int, numerator: Int, denominator: Int) -> Int {
        guard denominator > 0, numerator > 0, total != 0 else { return 0 }
        if numerator >= denominator { return total }
        // (2×total×numerator + denominator) / (2×denominator)，整数运算实现四舍五入
        let sign = total < 0 ? -1 : 1
        let magnitude = abs(total)
        let rounded = (2 * magnitude * numerator + denominator) / (2 * denominator)
        return sign * rounded
    }

    /// 某条销售已经退掉的会员账合计（各退货记录字段之和）
    func memberReturnSums(saleID: UUID) -> (balanceRefund: Money, pointsDeducted: Int, pointsRefunded: Int) {
        var balance = Money.zero
        var deducted = 0
        var refunded = 0
        for record in returns where record.saleID == saleID {
            balance += record.balanceRefund
            deducted += record.pointsDeducted
            refunded += record.pointsRefunded
        }
        return (balance, deducted, refunded)
    }

    /// 把某条销售的退货会员账总额重新摊到各退货记录上（按件数累计比例）。
    /// 撤销退货、编辑成交改价后用它保持「各记录之和 = 累计应退」不变式。
    mutating func redistributeMemberReturnAllocation(
        saleID: UUID,
        balanceRefundTotal: Money,
        pointsDeductedTotal: Int,
        pointsRefundedTotal: Int
    ) {
        let indices = returns.indices.filter { returns[$0].saleID == saleID }
        let totalQuantity = indices.reduce(0) { $0 + returns[$1].quantity }
        guard totalQuantity > 0 else { return }
        var cumulativeQuantity = 0
        var previousBalance = Money.zero
        var previousDeducted = 0
        var previousRefunded = 0
        for index in indices {
            cumulativeQuantity += returns[index].quantity
            let balanceTarget = Ledger.memberMoneyProportion(
                total: balanceRefundTotal, numerator: cumulativeQuantity, denominator: totalQuantity
            )
            let deductedTarget = Ledger.memberPointsProportion(
                total: pointsDeductedTotal, numerator: cumulativeQuantity, denominator: totalQuantity
            )
            let refundedTarget = Ledger.memberPointsProportion(
                total: pointsRefundedTotal, numerator: cumulativeQuantity, denominator: totalQuantity
            )
            returns[index].balanceRefund = balanceTarget - previousBalance
            returns[index].pointsDeducted = deductedTarget - previousDeducted
            returns[index].pointsRefunded = refundedTarget - previousRefunded
            previousBalance = balanceTarget
            previousDeducted = deductedTarget
            previousRefunded = refundedTarget
        }
    }
}
