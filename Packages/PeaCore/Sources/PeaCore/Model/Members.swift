import Foundation

// MARK: - 会员规则
//
// 店铺顾客会员的默认规则（改规则时只改这里，界面与账本共用同一口径）：
// - 等级手动选：普通会员 9.8 折、银卡 9.5 折、金卡 9 折、钻石 8.5 折。
// - 积分：实付（现金 + 储值）每满 ¥1 得 1 分；100 分抵 ¥1。
//   积分抵扣是一种支付方式，不改销售总额与毛利口径。
// - 储值：充值实收 + 赠送金额入余额；充值不计入销售收入（是店铺对顾客的负债），
//   余额消费时销售照常入账，避免同一笔钱记两次收入。
public enum MemberRules {
    /// 每实付满 1 元得的积分
    public static let pointsPerYuan = 1
    /// 抵扣 1 元需要的积分
    public static let pointsPerYuanRedemption = 100

    /// 实付金额能得多少积分：只算整元部分，不足 1 元不计。
    public static func pointsEarned(paidAmount: Money) -> Int {
        guard paidAmount > .zero else { return 0 }
        var rounded = Decimal()
        var value = paidAmount.amount
        NSDecimalRound(&rounded, &value, 0, .down)
        return NSDecimalNumber(decimal: rounded).intValue * pointsPerYuan
    }

    /// 积分抵扣值多少钱：100 分 = ¥1，所以 1 分正好是 1 分钱。
    public static func redemptionValue(points: Int) -> Money {
        Money(Decimal(points) / Decimal(pointsPerYuanRedemption))
    }

    /// 这单最多能抵扣多少积分：不超过可用积分（向下取整到 100 的倍数），
    /// 也不超过成交总额。界面步进与开单校验共用同一口径。
    public static func maxRedeemablePoints(availablePoints: Int, total: Money) -> Int {
        guard availablePoints > 0, total > .zero else { return 0 }
        let byPoints = availablePoints / pointsPerYuanRedemption * pointsPerYuanRedemption
        let totalCents = NSDecimalNumber(decimal: total.amount * 100).intValue
        let byTotal = totalCents / pointsPerYuanRedemption * pointsPerYuanRedemption
        return min(byPoints, byTotal)
    }
}

// MARK: - 会员等级

public enum MemberLevel: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case regular
    case silver
    case gold
    case diamond

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .regular: return "普通会员"
        case .silver: return "银卡"
        case .gold: return "金卡"
        case .diamond: return "钻石"
        }
    }

    /// 折扣文案，如「9.8折」
    public var discountText: String {
        switch self {
        case .regular: return "9.8折"
        case .silver: return "9.5折"
        case .gold: return "9折"
        case .diamond: return "8.5折"
        }
    }

    /// 折扣率。用 Decimal 分子/分母算，避免 Double 误差（0.98 这种数二进制存不准）。
    public var discountRate: Decimal {
        switch self {
        case .regular: return Decimal(98) / Decimal(100)
        case .silver: return Decimal(95) / Decimal(100)
        case .gold: return Decimal(90) / Decimal(100)
        case .diamond: return Decimal(85) / Decimal(100)
        }
    }

    /// 会员价：标价 × 折扣率，四舍五入到分（Money 初始化时统一处理）。
    public func memberPrice(for price: Money) -> Money {
        Money(price.amount * discountRate)
    }
}

// MARK: - 会员档案

public struct Member: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    /// 会员号，如 M0001，建档时自动生成，全店唯一
    public var memberNo: String
    public var name: String
    public var phone: String
    public var level: MemberLevel
    /// 储值余额。只能由充值/消费/退货/手动调整改变，编辑档案改不了它。
    public var balance: Money
    /// 当前积分。退货扣回已得积分时允许为负：顾客已经把积分花掉又退货，
    /// 欠的积分记在这里，之后消费先补上，不另设「欠分」字段。
    public var points: Int
    /// 累计消费：挂该会员的销售净额（成交总额 − 退款）之和。
    /// 积分抵扣的那部分也算消费（货确实卖出去了），所以按成交总额累计。
    public var totalSpent: Money
    public var note: String
    public var createdAt: Date
    /// 停用的会员不能开单、不能充值，但历史流水与余额都保留，可随时启用。
    public var isActive: Bool

    public init(
        id: UUID = UUID(),
        memberNo: String,
        name: String,
        phone: String = "",
        level: MemberLevel = .regular,
        balance: Money = .zero,
        points: Int = 0,
        totalSpent: Money = .zero,
        note: String = "",
        createdAt: Date = .now,
        isActive: Bool = true
    ) {
        self.id = id
        self.memberNo = memberNo
        self.name = name
        self.phone = phone
        self.level = level
        self.balance = balance
        self.points = points
        self.totalSpent = totalSpent
        self.note = note
        self.createdAt = createdAt
        self.isActive = isActive
    }
}

// MARK: - 会员流水

public enum MemberTransactionType: String, Codable, Hashable, Sendable, CaseIterable {
    /// 储值充值（实收 + 赠送）
    case recharge
    /// 开单消费（扣储值、扣抵扣积分、发新积分）
    case sale
    /// 退货 / 撤销退货 / 改价退回储值等与退货、编辑成交相关的冲减
    case saleReturn
    /// 店员手动调整余额或积分（必须填备注）
    case manualAdjust

    public var displayName: String {
        switch self {
        case .recharge: return "充值"
        case .sale: return "消费"
        case .saleReturn: return "退货"
        case .manualAdjust: return "手动调整"
        }
    }
}

/// 一笔会员账务流水：余额与积分每一次变动都留一条，带变动后余额，方便对账。
public struct MemberTransaction: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var memberID: UUID
    public var time: Date
    public var type: MemberTransactionType
    /// 余额变动：正数入账（充值/退货退回），负数出账（储值支付/撤销退货扣回）
    public var balanceDelta: Money
    /// 积分变动：正数增加（消费得积分/退回已抵扣），负数减少（抵扣/退货扣回）
    public var pointsDelta: Int
    /// 这笔之后会员的余额与积分快照
    public var balanceAfter: Money
    public var pointsAfter: Int
    /// 关联的销售流水（消费/退货时有，充值/手动调整时为 nil）
    public var relatedSaleID: UUID?
    public var note: String

    public init(
        id: UUID = UUID(),
        memberID: UUID,
        time: Date = .now,
        type: MemberTransactionType,
        balanceDelta: Money,
        pointsDelta: Int,
        balanceAfter: Money,
        pointsAfter: Int,
        relatedSaleID: UUID? = nil,
        note: String = ""
    ) {
        self.id = id
        self.memberID = memberID
        self.time = time
        self.type = type
        self.balanceDelta = balanceDelta
        self.pointsDelta = pointsDelta
        self.balanceAfter = balanceAfter
        self.pointsAfter = pointsAfter
        self.relatedSaleID = relatedSaleID
        self.note = note
    }
}
