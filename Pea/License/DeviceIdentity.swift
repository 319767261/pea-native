import Foundation

/// 这台设备的授权标识。
///
/// 不用 `identifierForVendor`：重签之后 IDFV 有可能变，一重签就要重新发码，
/// 自己先被折腾。这里改成「首次启动时随机生成一个 12 位串，存进 Keychain」：
///
/// - 重签、覆盖安装 → Keychain 还在 → 标识不变，旧码继续有效；
/// - 删掉 App 再装    → Keychain 还在 → 标识仍不变（iOS 不会随卸载清理）；
/// - 换新手机        → 新机器没有这条记录 → 新标识，需要新码。
///
/// 正好是我们要的三条规则。
enum DeviceIdentity {

    private static let account = "device.uid"
    private static let fallbackKey = "pea.device.uid.fallback"

    /// 12 位大写十六进制，显示时按 4-4-4 分组
    static let code: String = {
        if let saved = PeaKeychain.read(account), saved.count == 12 {
            return saved
        }
        // 少数侧载环境里钥匙串写入会返回 -34018（缺 entitlement）。
        // 退回 UserDefaults，至少同一次安装内标识稳定，不至于每次启动都变。
        if let saved = UserDefaults.standard.string(forKey: fallbackKey), saved.count == 12 {
            return saved
        }

        let raw = UUID().uuidString.replacingOccurrences(of: "-", with: "").uppercased()
        let fresh = String(raw.prefix(12))
        if !PeaKeychain.write(fresh, for: account) {
            UserDefaults.standard.set(fresh, forKey: fallbackKey)
        }
        return fresh
    }()

    /// 给人看的样子：`A1B2-C3D4-E5F6`
    static var displayCode: String {
        stride(from: 0, to: code.count, by: 4).map { start -> String in
            let from = code.index(code.startIndex, offsetBy: start)
            let to = code.index(from, offsetBy: min(4, code.count - start))
            return String(code[from..<to])
        }.joined(separator: "-")
    }
}
