import Foundation
import Observation
import PeaCore

/// 本机激活状态。
///
/// 只存「用户输入的那串码」本身，不存解析结果：每次启动重新验一遍，
/// 这样到期后自然失效，也不需要额外防篡改——改不了签名就等于改不了状态。
@Observable
final class LicenseState {

    static let shared = LicenseState()

    private enum Key {
        static let code = "license.code"
        static let fallback = "pea.license.code.fallback"
    }

    private(set) var activated: Bool = false
    private(set) var expiry: Date?
    private(set) var kind: ActivationCode.Kind?

    /// 上一次自动校验失败的原因，用来在激活页说明「为什么又要激活」
    private(set) var lastError: String?

    var deviceCode: String { DeviceIdentity.displayCode }

    init() {
        reload()
    }

    /// 从 Keychain 读回并重新校验。启动、回到前台都可以调。
    func reload() {
        guard let saved = storedCode() else {
            activated = false
            expiry = nil
            kind = nil
            return
        }

        do {
            let ticket = try ActivationCode.verify(saved, device: DeviceIdentity.code)
            activated = true
            expiry = ticket.expiry
            kind = ticket.kind
            lastError = nil
        } catch {
            // 过期或被判定无效就清掉，否则每次启动都白验一遍
            activated = false
            expiry = nil
            kind = nil
            lastError = error.localizedDescription
            clearStoredCode()
        }
    }

    /// 用户点了「激活」。失败时抛出，由界面显示原因。
    func activate(_ raw: String) throws {
        let ticket = try ActivationCode.verify(raw, device: DeviceIdentity.code)
        storeCode(ActivationCode.normalize(raw))
        activated = true
        expiry = ticket.expiry
        kind = ticket.kind
        lastError = nil
    }

    /// 仅供调试或换机前解绑，正式界面不暴露
    func deactivate() {
        clearStoredCode()
        activated = false
        expiry = nil
        kind = nil
        lastError = nil
    }

    // MARK: - 存取

    /// 优先钥匙串；少数侧载环境里钥匙串不可写（-34018），退回 UserDefaults。
    /// 两边都写，读取时以钥匙串为准——这样卸载重装仍能靠钥匙串找回授权。
    private func storedCode() -> String? {
        PeaKeychain.read(Key.code) ?? UserDefaults.standard.string(forKey: Key.fallback)
    }

    private func storeCode(_ code: String) {
        PeaKeychain.write(code, for: Key.code)
        UserDefaults.standard.set(code, forKey: Key.fallback)
    }

    private func clearStoredCode() {
        PeaKeychain.delete(Key.code)
        UserDefaults.standard.removeObject(forKey: Key.fallback)
    }
}
