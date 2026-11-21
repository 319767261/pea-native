import XCTest
@testable import PeaCore

/// 激活码的三个前置条件，任何一条错了都会把人挡在门外：
/// 1. SHA256 / HMAC 与标准一致；
/// 2. 签名与发码工具（Python）算出来的完全一样；
/// 3. 验码的边界（过期、换设备、抄错字符）行为正确。
final class LicenseTests: XCTestCase {

    // MARK: 标准向量

    func testSHA256MatchesKnownVector() {
        let digest = PeaDigest.sha256(Array("abc".utf8))
        XCTAssertEqual(hex(digest), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testSHA256HandlesBlockBoundaries() {
        // 55 / 56 / 64 字节正好卡在补位规则的分界上，是最容易写错的地方
        for length in [55, 56, 63, 64, 65] {
            let message = Array("a".utf8) + [UInt8](repeating: 0x62, count: length - 1)
            XCTAssertEqual(PeaDigest.sha256(message).count, 32, "长度 \(length) 时摘要长度不对")
        }
        XCTAssertEqual(
            hex(PeaDigest.sha256(Array(String(repeating: "a", count: 64).utf8))),
            "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb"
        )
    }

    func testHMACMatchesRFC4231() {
        // RFC 4231 Test Case 2
        let mac = PeaDigest.hmacSHA256(
            key: Array("Jefe".utf8),
            message: Array("what do ya want for nothing?".utf8)
        )
        XCTAssertEqual(hex(mac), "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843")
    }

    func testHMACHandlesLongKey() {
        // 密钥超过 64 字节时要先哈希，这条路径不能漏
        let longKey = [UInt8](repeating: 0xAA, count: 131)
        let mac = PeaDigest.hmacSHA256(key: longKey, message: Array("Test Using Larger Than Block-Size Key - Hash Key First".utf8))
        XCTAssertEqual(mac.count, 32)
        XCTAssertEqual(hex(mac), "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54")
    }

    // MARK: 与发码工具对齐

    /// 这两个期望值由 Python 参考实现算出。两边必须一致，
    /// 否则我发出去的码在手机上一定验不过。
    func testDeviceCodeMatchesReferenceTool() {
        let expiry = date(2027, 1, 1)
        let code = ActivationCode.generate(kind: .device, device: "A1B2C3D4E5F6", expiry: expiry)
        XCTAssertEqual(code, "270101FQQ0HN6F7S00")
        XCTAssertEqual(ActivationCode.grouped(code), "270101-FQQ0HN-6F7S00")
    }

    func testOwnerCodeMatchesReferenceTool() {
        let expiry = date(2027, 1, 1)
        let code = ActivationCode.generate(kind: .owner, device: "A1B2C3D4E5F6", expiry: expiry)
        XCTAssertEqual(code, "2701015WZ81W29CM70")
    }

    func testFarFutureCodeMatchesReferenceTool() {
        let expiry = date(2099, 12, 31)
        let code = ActivationCode.generate(kind: .device, device: "A1B2C3D4E5F6", expiry: expiry)
        XCTAssertEqual(code, "9912311ZKH1G86YS6G")
    }

    // MARK: 验码

    func testRoundTripAccepts() throws {
        let expiry = date(2028, 6, 30)
        let code = ActivationCode.generate(kind: .device, device: "A1B2C3D4E5F6", expiry: expiry)
        let ticket = try ActivationCode.verify(code, device: "A1B2C3D4E5F6", now: date(2026, 11, 22))
        XCTAssertEqual(ticket.kind, .device)
        XCTAssertEqual(Calendar.current.startOfDay(for: ticket.expiry), Calendar.current.startOfDay(for: expiry))
    }

    func testAcceptsLowercaseAndDashes() throws {
        let expiry = date(2028, 6, 30)
        let code = ActivationCode.generate(kind: .device, device: "A1B2C3D4E5F6", expiry: expiry)
        let sloppy = ActivationCode.grouped(code).lowercased()
        XCTAssertNoThrow(try ActivationCode.verify(sloppy, device: "a1b2c3d4e5f6", now: date(2026, 11, 22)))
    }

    func testRejectsAnotherDevice() {
        let code = ActivationCode.generate(kind: .device, device: "A1B2C3D4E5F6", expiry: date(2028, 6, 30))
        XCTAssertThrowsError(try ActivationCode.verify(code, device: "FFFFFFFFFFFF", now: date(2026, 11, 22))) { error in
            guard case ActivationCode.Failure.invalid = error else {
                return XCTFail("应该判定为无效，实际是 \(error)")
            }
        }
    }

    func testOwnerCodeWorksOnAnyDevice() throws {
        let code = ActivationCode.generate(kind: .owner, device: "AAAAAAAAAAAA", expiry: date(2028, 6, 30))
        let ticket = try ActivationCode.verify(code, device: "999999999999", now: date(2026, 11, 22))
        XCTAssertEqual(ticket.kind, .owner)
    }

    func testExpiredCodeIsRejected() {
        let code = ActivationCode.generate(kind: .device, device: "A1B2C3D4E5F6", expiry: date(2026, 1, 1))
        XCTAssertThrowsError(try ActivationCode.verify(code, device: "A1B2C3D4E5F6", now: date(2026, 11, 22))) { error in
            guard case ActivationCode.Failure.expired = error else {
                return XCTFail("应该判定为过期，实际是 \(error)")
            }
        }
    }

    /// 到期当天还能用，第二天才失效 —— 否则用户看到「今天到期」却被拒，会以为码发错了
    func testValidThroughTheExpiryDay() throws {
        let expiry = date(2026, 11, 22)
        let code = ActivationCode.generate(kind: .device, device: "A1B2C3D4E5F6", expiry: expiry)
        XCTAssertNoThrow(try ActivationCode.verify(code, device: "A1B2C3D4E5F6", now: date(2026, 11, 22)))
        XCTAssertThrowsError(try ActivationCode.verify(code, device: "A1B2C3D4E5F6", now: date(2026, 11, 23)))
    }

    /// 这条是发给机主的通用码本身。留在测试里，任何一次改动只要让它失效，
    /// 构建就会红——比装到手机上才发现要快得多。
    func testIssuedOwnerCodeIsAccepted() throws {
        let ticket = try ActivationCode.verify("991231-7REPD5-M62SVG", device: "000000000000")
        XCTAssertEqual(ticket.kind, .owner)
        XCTAssertEqual(Calendar.current.component(.year, from: ticket.expiry), 2099)
    }

    func testWrongLengthIsMalformed() {        XCTAssertThrowsError(try ActivationCode.verify("12345", device: "A1B2C3D4E5F6")) { error in
            guard case ActivationCode.Failure.malformed = error else {
                return XCTFail("应该判定为长度不对，实际是 \(error)")
            }
        }
    }

    func testTamperedCodeIsInvalid() {
        let code = ActivationCode.generate(kind: .device, device: "A1B2C3D4E5F6", expiry: date(2028, 6, 30))
        // 改动签名最后一位
        var chars = Array(code)
        chars[17] = chars[17] == "0" ? "1" : "0"
        XCTAssertThrowsError(try ActivationCode.verify(String(chars), device: "A1B2C3D4E5F6", now: date(2026, 11, 22)))
    }

    // MARK: 工具

    private func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = 12
        return Calendar.current.date(from: components)!
    }
}
