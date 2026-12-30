import XCTest
@testable import PeaCore

/// 店铺顾客会员：档案、等级折扣、储值、积分、退货与编辑成交的会员账。
final class MemberTests: XCTestCase {

    /// 一件标价 200、进价 80、库存 20 的商品
    private func fixture() throws -> (ledger: Ledger, product: Product) {
        var ledger = Ledger.empty
        let product = try ledger.addProduct(
            code: "M1", name: "家居服", category: "家居服",
            price: 200, cost: 80, stock: 20,
            at: TestSupport.date(2026, 10, 1, 9)
        )
        return (ledger, product)
    }

    // MARK: 建档与唯一性

    func testAddMemberGeneratesSequentialNumbersAndSearches() throws {
        var ledger = Ledger.empty
        let first = try ledger.addMember(name: "张小妹", phone: "13800000001", level: .gold)
        let second = try ledger.addMember(name: "李阿姨", phone: "13900000002")

        XCTAssertEqual(first.memberNo, "M0001")
        XCTAssertEqual(second.memberNo, "M0002")
        XCTAssertEqual(first.level, .gold)
        XCTAssertTrue(first.balance.isZero)
        XCTAssertEqual(first.points, 0)
        XCTAssertTrue(first.isActive)

        XCTAssertEqual(ledger.searchMembers(keyword: "张小").map { $0.id }, [first.id])
        XCTAssertEqual(ledger.searchMembers(keyword: "1390000").map { $0.id }, [second.id])
        XCTAssertEqual(ledger.searchMembers(keyword: "m0001").map { $0.id }, [first.id])
        XCTAssertEqual(ledger.searchMembers(keyword: "").count, 2)
    }

    func testAddMemberRejectsEmptyNameAndDuplicatePhone() throws {
        var ledger = Ledger.empty
        _ = try ledger.addMember(name: "张小妹", phone: "13800000001")

        XCTAssertThrowsError(try ledger.addMember(name: "  ", phone: "13700000003")) { error in
            XCTAssertEqual(error as? LedgerError, .invalidMemberName)
        }
        // 带空格的同一手机号也算重复
        XCTAssertThrowsError(try ledger.addMember(name: "另一个人", phone: "138 0000 0001")) { error in
            XCTAssertEqual(error as? LedgerError, .duplicateMemberPhone("138 0000 0001"))
        }
        // 没填手机号的会员可以有多个
        _ = try ledger.addMember(name: "无手机号甲")
        _ = try ledger.addMember(name: "无手机号乙")
        XCTAssertEqual(ledger.members.count, 3)
    }

    func testUpdateMemberKeepsAccountFieldsAndValidatesUniqueness() throws {
        var ledger = Ledger.empty
        let member = try ledger.addMember(name: "张小妹", phone: "13800000001")
        _ = try ledger.addMember(name: "李阿姨", phone: "13900000002")
        _ = try ledger.rechargeMember(id: member.id, paidAmount: 300)

        var edited = try XCTUnwrap(ledger.member(id: member.id))
        edited.name = "张小妹（新）"
        edited.level = .diamond
        edited.balance = Money(9999)   // 借编辑档案改余额应被忽略
        edited.points = 9999
        let updated = try ledger.updateMember(edited)
        XCTAssertEqual(updated.name, "张小妹（新）")
        XCTAssertEqual(updated.level, .diamond)
        XCTAssertEqual(updated.balance, Money(300))
        XCTAssertEqual(updated.points, 0)

        var clash = updated
        clash.phone = "13900000002"
        XCTAssertThrowsError(try ledger.updateMember(clash)) { error in
            XCTAssertEqual(error as? LedgerError, .duplicateMemberPhone("13900000002"))
        }
    }

    func testDeleteMemberRules() throws {
        var ledger = Ledger.empty
        let mistaken = try ledger.addMember(name: "误建的")
        XCTAssertTrue(ledger.canDeleteMember(id: mistaken.id))
        try ledger.deleteMember(id: mistaken.id)
        XCTAssertTrue(ledger.members.isEmpty)

        // 有余额不能删；把余额调回 0 后仍有历史流水，还是不能删，只能停用
        let member = try ledger.addMember(name: "张小妹", phone: "13800000001")
        _ = try ledger.rechargeMember(id: member.id, paidAmount: 100)
        XCTAssertFalse(ledger.canDeleteMember(id: member.id))
        XCTAssertThrowsError(try ledger.deleteMember(id: member.id))
        _ = try ledger.adjustMember(id: member.id, balanceDelta: Money(-100), note: "退还储值")
        XCTAssertEqual(ledger.member(id: member.id)?.balance, .zero)
        XCTAssertThrowsError(try ledger.deleteMember(id: member.id))
        XCTAssertEqual(ledger.members.count, 1)
    }

    // MARK: 等级与会员价

    func testMemberLevelPrices() {
        XCTAssertEqual(MemberLevel.regular.memberPrice(for: Money(129)), Money(string: "126.42"))
        XCTAssertEqual(MemberLevel.silver.memberPrice(for: Money(129)), Money(string: "122.55"))
        XCTAssertEqual(MemberLevel.gold.memberPrice(for: Money(129)), Money(string: "116.10"))
        XCTAssertEqual(MemberLevel.diamond.memberPrice(for: Money(129)), Money(string: "109.65"))
        // 四舍五入到分：99.99 × 0.9 = 89.991 → 89.99
        XCTAssertEqual(MemberLevel.gold.memberPrice(for: Money(string: "99.99")!), Money(string: "89.99"))
        XCTAssertEqual(MemberLevel.gold.displayName, "金卡")
        XCTAssertEqual(MemberLevel.gold.discountText, "9折")
        XCTAssertEqual(MemberLevel.regular.discountText, "9.8折")
    }

    // MARK: 充值与手动调整

    func testRechargeWithBonusAndManualAdjust() throws {
        var ledger = Ledger.empty
        let member = try ledger.addMember(name: "张小妹", phone: "13800000001")

        let transaction = try ledger.rechargeMember(
            id: member.id, paidAmount: 500, bonusAmount: 50, note: "开业活动"
        )
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(550))
        XCTAssertEqual(transaction.type, .recharge)
        XCTAssertEqual(transaction.balanceDelta, Money(550))
        XCTAssertEqual(transaction.balanceAfter, Money(550))
        XCTAssertTrue(transaction.note.contains("赠送"))

        // 充值不计入销售收入
        XCTAssertEqual(Reporter.allTimeStats(for: ledger).saleAmount, .zero)
        XCTAssertEqual(ledger.totalMemberBalance, Money(550))

        _ = try ledger.adjustMember(id: member.id, pointsDelta: 200, note: "活动赠分")
        XCTAssertEqual(ledger.member(id: member.id)?.points, 200)
        XCTAssertEqual(ledger.totalMemberPoints, 200)

        // 调整备注必填、余额不能调成负数
        XCTAssertThrowsError(try ledger.adjustMember(id: member.id, pointsDelta: 10, note: " "))
        XCTAssertThrowsError(
            try ledger.adjustMember(id: member.id, balanceDelta: Money(-600), note: "纠错")
        ) { error in
            XCTAssertEqual(error as? LedgerError, .insufficientMemberBalance(available: Money(550)))
        }
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(550))
    }

    func testInactiveMemberCannotRechargeOrBuy() throws {
        var (ledger, product) = try fixture()
        var member = try ledger.addMember(name: "张小妹", phone: "13800000001")
        member.isActive = false
        _ = try ledger.updateMember(member)

        XCTAssertThrowsError(try ledger.rechargeMember(id: member.id, paidAmount: 100)) { error in
            XCTAssertEqual(error as? LedgerError, .memberInactive("张小妹"))
        }
        XCTAssertThrowsError(
            try ledger.recordSale(productID: product.id, quantity: 1, price: 200, memberID: member.id)
        ) { error in
            XCTAssertEqual(error as? LedgerError, .memberInactive("张小妹"))
        }
        XCTAssertTrue(ledger.sales.isEmpty)
    }

    // MARK: 开单：折扣 + 储值部分支付 + 积分

    func testMemberSaleWithDiscountBalancePaymentAndPoints() throws {
        var (ledger, product) = try fixture()
        let member = try ledger.addMember(name: "张小妹", phone: "13800000001", level: .gold)
        _ = try ledger.rechargeMember(id: member.id, paidAmount: 500, bonusAmount: 50)

        // 金卡 9 折：标价 200 → 会员价 180，买 2 件共 360，储值付 200、现金 160
        let memberPrice = MemberLevel.gold.memberPrice(for: product.price)
        let sale = try ledger.recordSale(
            productID: product.id, quantity: 2, price: memberPrice,
            memberID: member.id, balancePayment: Money(200)
        )

        XCTAssertEqual(sale.total, Money(360))
        XCTAssertEqual(sale.memberID, member.id)
        XCTAssertEqual(sale.memberName, "张小妹")
        XCTAssertEqual(sale.memberDiscount, Money(40))
        XCTAssertEqual(sale.balancePaid, Money(200))
        XCTAssertEqual(sale.pointsEarned, 360)
        XCTAssertEqual(sale.pointsRedeemed, 0)
        // 毛利口径不变：360 − 80×2
        XCTAssertEqual(sale.profit, Money(200))

        let after = try XCTUnwrap(ledger.member(id: member.id))
        XCTAssertEqual(after.balance, Money(350))
        XCTAssertEqual(after.points, 360)
        XCTAssertEqual(after.totalSpent, Money(360))
        XCTAssertEqual(ledger.memberTransactions(for: member.id).count, 2)
        XCTAssertEqual(ledger.memberSales(for: member.id).count, 1)
    }

    func testPointsRedemptionIsPaymentNotDiscount() throws {
        var (ledger, product) = try fixture()
        let member = try ledger.addMember(name: "张小妹", phone: "13800000001")
        _ = try ledger.adjustMember(id: member.id, pointsDelta: 1000, note: "活动赠分")

        // 成交 100 元，200 分抵 2 元，现金 98；积分按实付 98 元发 98 分
        let sale = try ledger.recordSale(
            productID: product.id, quantity: 1, price: 100,
            memberID: member.id, pointsToRedeem: 200
        )
        XCTAssertEqual(sale.total, Money(100), "抵扣不改成交总额")
        XCTAssertEqual(sale.profit, Money(20), "抵扣不改毛利")
        XCTAssertEqual(sale.pointsRedeemed, 200)
        XCTAssertEqual(sale.pointsEarned, 98)
        XCTAssertEqual(ledger.member(id: member.id)?.points, 898)
        XCTAssertEqual(ledger.member(id: member.id)?.totalSpent, Money(100))
    }

    func testMemberSaleValidation() throws {
        var (ledger, product) = try fixture()
        let member = try ledger.addMember(name: "张小妹", phone: "13800000001")
        _ = try ledger.rechargeMember(id: member.id, paidAmount: 50)
        _ = try ledger.adjustMember(id: member.id, pointsDelta: 300, note: "赠分")

        // 余额不足
        XCTAssertThrowsError(
            try ledger.recordSale(
                productID: product.id, quantity: 1, price: 200,
                memberID: member.id, balancePayment: Money(100)
            )
        ) { error in
            XCTAssertEqual(error as? LedgerError, .insufficientMemberBalance(available: Money(50)))
        }
        // 积分不是 100 的倍数
        XCTAssertThrowsError(
            try ledger.recordSale(
                productID: product.id, quantity: 1, price: 200,
                memberID: member.id, pointsToRedeem: 150
            )
        ) { error in
            XCTAssertEqual(error as? LedgerError, .invalidPointsRedemption)
        }
        // 积分不足
        XCTAssertThrowsError(
            try ledger.recordSale(
                productID: product.id, quantity: 1, price: 200,
                memberID: member.id, pointsToRedeem: 400
            )
        ) { error in
            XCTAssertEqual(error as? LedgerError, .insufficientMemberPoints(available: 300))
        }
        // 储值 + 抵扣超过总额
        XCTAssertThrowsError(
            try ledger.recordSale(
                productID: product.id, quantity: 1, price: 10,
                memberID: member.id, balancePayment: Money(50)
            )
        )
        // 散客不能用储值
        XCTAssertThrowsError(
            try ledger.recordSale(
                productID: product.id, quantity: 1, price: 200,
                balancePayment: Money(10)
            )
        )
        // 全部失败都不应改数据
        XCTAssertTrue(ledger.sales.isEmpty)
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(50))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 300)
        XCTAssertEqual(ledger.product(id: product.id)?.stock, 20)
    }

    // MARK: 退货冲减

    func testReturnRefundsBalanceAndPointsProportionallyInParts() throws {
        var (ledger, product) = try fixture()
        let member = try ledger.addMember(name: "张小妹", phone: "13800000001")
        _ = try ledger.rechargeMember(id: member.id, paidAmount: 200)
        _ = try ledger.adjustMember(id: member.id, pointsDelta: 1000, note: "赠分")

        // 3 件 × 100 = 300，储值付 150，300 分抵 3 元，现金 147
        // 实付 297 元得 297 分
        _ = try ledger.recordSale(
            productID: product.id, quantity: 3, price: 100,
            memberID: member.id, balancePayment: Money(150), pointsToRedeem: 300
        )
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(50))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 997)
        XCTAssertEqual(ledger.member(id: member.id)?.totalSpent, Money(300))

        // 退第 1 件：退储值 50、扣已得 99 分、退已抵扣 100 分
        let first = try ledger.recordReturn(key: .product(product.id), quantity: 1, price: 100)
        XCTAssertEqual(first.first?.memberID, member.id)
        XCTAssertEqual(first.first?.balanceRefund, Money(50))
        XCTAssertEqual(first.first?.pointsDeducted, 99)
        XCTAssertEqual(first.first?.pointsRefunded, 100)
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(100))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 998)
        XCTAssertEqual(ledger.member(id: member.id)?.totalSpent, Money(200))

        // 退第 2 件：累计比例，数字与第一件对称
        _ = try ledger.recordReturn(key: .product(product.id), quantity: 1, price: 100)
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(150))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 999)
        XCTAssertEqual(ledger.member(id: member.id)?.totalSpent, Money(100))

        // 退完：储值、积分、累计消费全部恰好回到开单前
        _ = try ledger.recordReturn(key: .product(product.id), quantity: 1, price: 100)
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(200))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 1000)
        XCTAssertEqual(ledger.member(id: member.id)?.totalSpent, .zero)
    }

    func testReturnRoundingHasNoDrift() throws {
        var (ledger, product) = try fixture()
        let member = try ledger.addMember(name: "张小妹", phone: "13800000001")
        _ = try ledger.rechargeMember(id: member.id, paidAmount: 100)

        // 3 件共 300，储值付 100（除不尽的数）
        _ = try ledger.recordSale(
            productID: product.id, quantity: 3, price: 100,
            memberID: member.id, balancePayment: Money(100)
        )
        let first = try ledger.recordReturn(key: .product(product.id), quantity: 1, price: 100)
        XCTAssertEqual(first.first?.balanceRefund, Money(string: "33.33"))
        let second = try ledger.recordReturn(key: .product(product.id), quantity: 1, price: 100)
        XCTAssertEqual(second.first?.balanceRefund, Money(string: "33.34"))
        let third = try ledger.recordReturn(key: .product(product.id), quantity: 1, price: 100)
        XCTAssertEqual(third.first?.balanceRefund, Money(string: "33.33"))
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(100))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 0)
    }

    func testReturnPointsCanGoNegative() throws {
        var (ledger, product) = try fixture()
        let member = try ledger.addMember(name: "张小妹", phone: "13800000001")

        // 买 200 元得 200 分，再把积分花掉，最后退货扣回 → 积分变负
        _ = try ledger.recordSale(
            productID: product.id, quantity: 1, price: 200, memberID: member.id
        )
        XCTAssertEqual(ledger.member(id: member.id)?.points, 200)
        _ = try ledger.recordSale(
            productID: product.id, quantity: 1, price: 10,
            memberID: member.id, pointsToRedeem: 200
        )
        XCTAssertEqual(ledger.member(id: member.id)?.points, 8)
        _ = try ledger.recordReturn(key: .product(product.id), quantity: 1, price: 200)
        XCTAssertEqual(ledger.member(id: member.id)?.points, -192)
    }

    // MARK: 编辑成交的会员账

    func testEditSaleReduceQuantitySettlesMemberAccount() throws {
        var (ledger, product) = try fixture()
        let member = try ledger.addMember(name: "张小妹", phone: "13800000001")
        _ = try ledger.rechargeMember(id: member.id, paidAmount: 150)
        let sale = try ledger.recordSale(
            productID: product.id, quantity: 2, price: 100,
            memberID: member.id, balancePayment: Money(100)
        )
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(50))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 200)

        // 净成交 2 → 1：退储值 50、扣积分 100
        _ = try ledger.editSale(id: sale.id, quantity: 1, price: 100)
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(100))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 100)
        XCTAssertEqual(ledger.member(id: member.id)?.totalSpent, Money(100))
    }

    func testEditSaleUndoReturnRestoresMemberAccount() throws {
        var (ledger, product) = try fixture()
        let member = try ledger.addMember(name: "张小妹", phone: "13800000001")
        _ = try ledger.rechargeMember(id: member.id, paidAmount: 200)
        let sale = try ledger.recordSale(
            productID: product.id, quantity: 2, price: 100,
            memberID: member.id, balancePayment: Money(200)
        )
        _ = try ledger.editSale(id: sale.id, quantity: 1, price: 100)
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(100))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 100)

        // 顾客反悔不退了：储值重新扣回、积分恢复
        _ = try ledger.editSale(id: sale.id, quantity: 2, price: 100)
        XCTAssertTrue(ledger.returns.isEmpty)
        XCTAssertEqual(ledger.member(id: member.id)?.balance, .zero)
        XCTAssertEqual(ledger.member(id: member.id)?.points, 200)
        XCTAssertEqual(ledger.member(id: member.id)?.totalSpent, Money(200))
    }

    func testEditSaleUndoReturnFailsWhenBalanceSpent() throws {
        var (ledger, product) = try fixture()
        let member = try ledger.addMember(name: "张小妹", phone: "13800000001")
        _ = try ledger.rechargeMember(id: member.id, paidAmount: 200)
        let sale = try ledger.recordSale(
            productID: product.id, quantity: 2, price: 100,
            memberID: member.id, balancePayment: Money(200)
        )
        _ = try ledger.editSale(id: sale.id, quantity: 1, price: 100)
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(100))

        // 退回的储值又花掉了，撤销退货时扣不回来 → 抛错且不改数据
        _ = try ledger.recordSale(
            productID: product.id, quantity: 1, price: 100,
            memberID: member.id, balancePayment: Money(100)
        )
        XCTAssertEqual(ledger.member(id: member.id)?.balance, .zero)
        let returnsBefore = ledger.returns.count
        XCTAssertThrowsError(try ledger.editSale(id: sale.id, quantity: 2, price: 100)) { error in
            XCTAssertEqual(error as? LedgerError, .insufficientMemberBalance(available: .zero))
        }
        XCTAssertEqual(ledger.returns.count, returnsBefore)
        XCTAssertEqual(ledger.netQuantity(of: ledger.sales[0]), 1)
        XCTAssertEqual(ledger.member(id: member.id)?.balance, .zero)
    }

    func testEditSaleAddBackEarnsPointsForCash() throws {
        var (ledger, product) = try fixture()
        let member = try ledger.addMember(name: "张小妹", phone: "13800000001")
        let sale = try ledger.recordSale(
            productID: product.id, quantity: 2, price: 100, memberID: member.id
        )
        XCTAssertEqual(ledger.member(id: member.id)?.points, 200)

        // 补录 1 件按现金付，补得 100 分
        _ = try ledger.editSale(id: sale.id, quantity: 3, price: 100)
        XCTAssertEqual(ledger.sales[0].quantity, 3)
        XCTAssertEqual(ledger.member(id: member.id)?.points, 300)
        XCTAssertEqual(ledger.member(id: member.id)?.totalSpent, Money(300))
    }

    func testEditSalePriceDropRefundsExcessBalance() throws {
        var (ledger, product) = try fixture()
        let member = try ledger.addMember(name: "张小妹", phone: "13800000001")
        _ = try ledger.rechargeMember(id: member.id, paidAmount: 200)
        let sale = try ledger.recordSale(
            productID: product.id, quantity: 1, price: 200,
            memberID: member.id, balancePayment: Money(150)
        )
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(50))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 200)

        // 单价记错了：200 应为 100。储值净支付 150 超过新净额 100，
        // 超出的 50 退回余额；积分按新净额重算为 100
        _ = try ledger.editSale(id: sale.id, quantity: 1, price: 100)
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(100))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 100)
        XCTAssertEqual(ledger.member(id: member.id)?.totalSpent, Money(100))
        XCTAssertEqual(ledger.sales[0].balancePaid, Money(100))

        // 之后全退：储值恰好全部退回，不多不少
        _ = try ledger.recordReturn(key: .product(product.id), quantity: 1, price: 100)
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(200))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 0)
        XCTAssertEqual(ledger.member(id: member.id)?.totalSpent, .zero)
    }

    func testEditSalePriceDropAfterPartialReturnThenReturnRest() throws {
        var (ledger, product) = try fixture()
        let member = try ledger.addMember(name: "张小妹", phone: "13800000001")
        _ = try ledger.rechargeMember(id: member.id, paidAmount: 300)
        let sale = try ledger.recordSale(
            productID: product.id, quantity: 3, price: 100,
            memberID: member.id, balancePayment: Money(150)
        )
        // 先退 1 件
        _ = try ledger.recordReturn(key: .product(product.id), quantity: 1, price: 100)
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(200))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 200)
        XCTAssertEqual(ledger.member(id: member.id)?.totalSpent, Money(200))

        // 单价改成 50：净额从 200 变 100，积分重算为 100，储值净支付 100 不超额
        _ = try ledger.editSale(id: sale.id, quantity: 2, price: 50)
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(200))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 100)
        XCTAssertEqual(ledger.member(id: member.id)?.totalSpent, Money(100))

        // 再逐件退完：储值与积分恰好清零回到充值后状态
        _ = try ledger.recordReturn(key: .product(product.id), quantity: 1, price: 50)
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(250))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 50)
        _ = try ledger.recordReturn(key: .product(product.id), quantity: 1, price: 50)
        XCTAssertEqual(ledger.member(id: member.id)?.balance, Money(300))
        XCTAssertEqual(ledger.member(id: member.id)?.points, 0)
        XCTAssertEqual(ledger.member(id: member.id)?.totalSpent, .zero)
    }

    // MARK: 数据兼容

    func testOldBackupWithoutMemberFieldsStillDecodes() throws {
        // schema 3 的备份：没有 members / memberTransactions，
        // Sale 与 SaleReturn 也没有会员字段
        let json = """
        {
          "products": [],
          "sales": [{
            "id": "8B1F0E4C-2C1A-4F9E-9E0B-8A6D6F1C1235",
            "time": "2026-10-02T03:00:00Z",
            "code": "S1",
            "name": "旧销售",
            "category": "内衣",
            "price": "99.00",
            "originalPrice": "129.00",
            "quantity": 2,
            "total": "198.00",
            "discount": "60.00",
            "cost": "40.00",
            "profit": "118.00"
          }],
          "returns": [{
            "id": "8B1F0E4C-2C1A-4F9E-9E0B-8A6D6F1C1234",
            "time": "2026-10-03T03:00:00Z",
            "code": "R1",
            "name": "旧退货",
            "category": "内衣",
            "price": "99.00",
            "quantity": 1,
            "total": "99.00",
            "cost": "40.00"
          }],
          "purchases": [],
          "expenses": [],
          "stocktakes": [],
          "categories": ["内衣"],
          "schemaVersion": 3
        }
        """
        let ledger = try BackupCodec.decode(Data(json.utf8))
        XCTAssertTrue(ledger.members.isEmpty)
        XCTAssertTrue(ledger.memberTransactions.isEmpty)
        XCTAssertEqual(ledger.schemaVersion, Ledger.currentSchemaVersion)
        XCTAssertEqual(ledger.sales.count, 1)
        XCTAssertNil(ledger.sales[0].memberID)
        XCTAssertTrue(ledger.sales[0].memberDiscount.isZero)
        XCTAssertTrue(ledger.sales[0].balancePaid.isZero)
        XCTAssertEqual(ledger.sales[0].pointsEarned, 0)
        XCTAssertEqual(ledger.sales[0].pointsRedeemed, 0)
        XCTAssertNil(ledger.returns[0].memberID)
        XCTAssertTrue(ledger.returns[0].balanceRefund.isZero)
        XCTAssertEqual(ledger.returns[0].pointsDeducted, 0)
        XCTAssertEqual(ledger.returns[0].pointsRefunded, 0)
    }

    func testBackupRoundTripKeepsMemberData() throws {
        var (ledger, product) = try fixture()
        let member = try ledger.addMember(
            name: "张小妹", phone: "13800000001", level: .gold,
            at: TestSupport.date(2026, 10, 1, 10)
        )
        _ = try ledger.rechargeMember(
            id: member.id, paidAmount: 500, bonusAmount: 50,
            at: TestSupport.date(2026, 10, 1, 11)
        )
        _ = try ledger.recordSale(
            productID: product.id, quantity: 1, price: 180,
            memberID: member.id, balancePayment: Money(100),
            at: TestSupport.date(2026, 10, 2, 14)
        )
        _ = try ledger.recordReturn(
            key: .product(product.id), quantity: 1, price: 180,
            at: TestSupport.date(2026, 10, 3, 10)
        )

        let data = try BackupCodec.encode(ledger, exportedAt: TestSupport.date(2026, 11, 2, 12))
        let restored = try BackupCodec.decode(data)
        XCTAssertEqual(restored, ledger)
        XCTAssertEqual(restored.members.count, 1)
        XCTAssertEqual(restored.members[0].level, .gold)
        XCTAssertEqual(restored.memberTransactions.count, 3)
        XCTAssertEqual(restored.schemaVersion, 4)
    }
}
