import XCTest
@testable import PeaCore

/// 随机操作序列下的账本不变量。
///
/// 单点用例只能覆盖想得到的路径，这里用固定种子的伪随机把开单、退货、改单、
/// 进货、盘点混在一起跑几百步，每一步都检查几条必须恒成立的等式。
/// 任何一条断了，都说明某个入口把账算歪了。
final class LedgerInvariantTests: XCTestCase {

    fileprivate struct LCG {
        var state: UInt64
        mutating func next(_ upper: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(max(1, upper)))
        }
    }

    func testRandomOperationsKeepLedgerConsistent() throws {
        var ledger = Ledger.empty
        var rng = LCG(state: 20261103)

        var products: [Product] = []
        for i in 0..<3 {
            products.append(
                try ledger.addProduct(
                    code: "P\(i)",
                    name: "商品\(i)",
                    category: "类\(i)",
                    price: Money(100 + i * 50),
                    cost: Money(40 + i * 10),
                    stock: 50
                )
            )
        }
        let baseTime = TestSupport.date(2026, 9, 1, 10)

        for step in 0..<300 {
            let time = baseTime.addingTimeInterval(Double(step) * 3600)
            let product = products[rng.next(products.count)]
            switch rng.next(10) {
            case 0, 1, 2, 3, 4:
                // 开单
                let qty = 1 + rng.next(3)
                let price = Money(80 + rng.next(80))
                _ = try? ledger.recordSale(productID: product.id, quantity: qty, price: price, at: time)
            case 5, 6:
                // 退货页按商品汇总退
                let available = ledger.returnableItems().first { $0.key == .product(product.id) }?.left ?? 0
                guard available > 0 else { break }
                let qty = 1 + rng.next(min(3, available))
                _ = try? ledger.recordReturn(
                    key: .product(product.id),
                    quantity: qty,
                    price: Money(90),
                    at: time
                )
            case 7, 8:
                // 从某条流水上改件数（可能改少、改多、整单退）
                guard !ledger.sales.isEmpty else { break }
                let sale = ledger.sales[rng.next(ledger.sales.count)]
                let target = rng.next(sale.quantity + 4)
                _ = try? ledger.editSale(id: sale.id, quantity: target, price: sale.price)
            default:
                // 进货或盘点
                if rng.next(2) == 0 {
                    _ = try? ledger.recordPurchase(productID: product.id, quantity: 1 + rng.next(5), cost: Money(40 + rng.next(20)), at: time)
                } else {
                    var counts: [UUID: Int] = [:]
                    for p in products {
                        counts[p.id] = max(0, (ledger.product(id: p.id)?.stock ?? 0) + rng.next(5) - 2)
                    }
                    _ = ledger.applyStocktake(counts: counts, at: time)
                }
            }

            assertInvariants(ledger, step: step)
        }

        // 确认这几百步真的覆盖到了退货和改单，而不是一路被 try? 吞掉
        print("随机序列结束：销售 \(ledger.sales.count) 条、退货 \(ledger.returns.count) 条、进货 \(ledger.purchases.count) 条")
        XCTAssertGreaterThan(ledger.returns.count, 5)
        XCTAssertGreaterThan(ledger.sales.count, 20)
    }

    /// 每一步都要成立的等式
    private func assertInvariants(_ ledger: Ledger, step: Int, file: StaticString = #filePath, line: UInt = #line) {
        let all = Reporter.allTimeStats(for: ledger)

        // 1. 每条退货都得挂在一条真实存在的成交上，且不能退超过那一单的件数
        for record in ledger.returns {
            guard let saleID = record.saleID else {
                XCTFail("第 \(step) 步：有退货没绑定成交（\(record.name) ×\(record.quantity)）", file: file, line: line)
                continue
            }
            guard let sale = ledger.sales.first(where: { $0.id == saleID }) else {
                XCTFail("第 \(step) 步：退货指向了不存在的成交", file: file, line: line)
                continue
            }
            let bound = ledger.returnedQuantity(saleID: saleID)
            XCTAssertLessThanOrEqual(
                bound, sale.quantity,
                "第 \(step) 步：单条成交被退了 \(bound) 件，超过成交 \(sale.quantity) 件",
                file: file, line: line
            )
        }

        // 2. 净件数之和 = 总销量 − 总退货量
        let netSum = ledger.sales.reduce(0) { $0 + ledger.netQuantity(of: $1) }
        XCTAssertEqual(
            netSum, all.soldQuantity - all.returnedQuantity,
            "第 \(step) 步：净件数合计与总账对不上",
            file: file, line: line
        )

        // 3. 净销售额 = 销售合计 − 退款合计
        let saleSum = ledger.sales.reduce(Money.zero) { $0 + $1.total }
        let returnSum = ledger.returns.reduce(Money.zero) { $0 + $1.total }
        XCTAssertEqual(all.saleAmount, saleSum, "第 \(step) 步：销售合计对不上", file: file, line: line)
        XCTAssertEqual(all.returnAmount, returnSum, "第 \(step) 步：退款合计对不上", file: file, line: line)
        XCTAssertEqual(all.netSale, saleSum - returnSum, "第 \(step) 步：净销售额对不上", file: file, line: line)

        // 4. 每条流水上的毛利 = 成交额 − 这一单退款 − 成本 × 净件数
        for sale in ledger.sales {
            let refund = ledger.returns.reduce(Money.zero) { $0 + ($1.saleID == sale.id ? $1.total : .zero) }
            let net = ledger.netQuantity(of: sale)
            XCTAssertEqual(
                sale.profit, sale.total - refund - sale.cost * net,
                "第 \(step) 步：流水毛利没跟上退货",
                file: file, line: line
            )
        }

        // 5. 库存不能为负
        for product in ledger.products {
            XCTAssertGreaterThanOrEqual(product.stock, 0, "第 \(step) 步：\(product.name) 库存为负", file: file, line: line)
        }

        // 6. 可退池的剩余量 = 卖出 − 已退
        for item in ledger.returnableItems() {
            XCTAssertGreaterThan(item.left, 0, "第 \(step) 步：可退池里混进了退完的货", file: file, line: line)
        }
    }
}
