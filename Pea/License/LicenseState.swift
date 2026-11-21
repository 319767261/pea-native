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
        guard let saved = PeaKeychain.read(Key.code) else {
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
            PeaKeychain.delete(Key.code)
        }
    }

    /// 用户点了「激活」。失败时抛出，由界面显示原因。
    func activate(_ raw: String) throws {
        let ticket = try ActivationCode.verify(raw, device: DeviceIdentity.code)
        let stored = ActivationCode.normalize(raw)
        PeaKeychain.write(stored, for: Key.code)
        activated = true
        expiry = ticket.expiry
        kind = ticket.kind
        lastError = nil
    }

    /// 仅供调试或换机前解绑，正式界面不暴露
    func deactivate() {
        PeaKeychain.delete(Key.code)
        activated = false
        expiry = nil
        kind = nil
        lastError = nil
    }
}
