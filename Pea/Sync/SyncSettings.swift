import Foundation
import Observation

/// 服务器备份的配置与最近一次结果。
/// 字段都很小，直接放 UserDefaults：这里没有需要进钥匙串的东西，
/// 令牌只是这台机器上「能不能写我的账本」的口令，丢了在服务器上换一个就行。
///
/// 写法说明：对外暴露的是计算属性，真正的值放在 `stored*` 里。
/// 这样「改一次就落一次 UserDefaults」，又不依赖属性观察器
/// （`@Observable` 自动生成的存取器跟 `didSet` 混在一起容易出岔子）。
@Observable
final class SyncSettings {
    static let shared = SyncSettings()

    private enum Key {
        static let baseURL = "pea.sync.baseURL"
        static let token = "pea.sync.token"
        static let auto = "pea.sync.auto"
        static let version = "pea.sync.version"
        static let time = "pea.sync.time"
    }

    private let defaults = UserDefaults.standard

    private var storedBaseURL: String
    private var storedToken: String
    private var storedAuto: Bool
    private var storedVersion: Int
    private var storedTime: Double

    /// 形如 192.168.1.10:8848，协议和结尾斜杠会自动补齐
    var baseURL: String {
        get { storedBaseURL }
        set { storedBaseURL = newValue; defaults.set(newValue, forKey: Key.baseURL) }
    }

    var token: String {
        get { storedToken }
        set { storedToken = newValue; defaults.set(newValue, forKey: Key.token) }
    }

    /// 默认开：填好地址和令牌之后就自动备份，不用再去开开关
    var autoBackup: Bool {
        get { storedAuto }
        set { storedAuto = newValue; defaults.set(newValue, forKey: Key.auto) }
    }

    /// 服务器上与本机一致的那一版，用作上传时的乐观锁基准
    var syncedVersion: Int { storedVersion }

    var lastBackupAt: Date? {
        storedTime > 0 ? Date(timeIntervalSince1970: storedTime) : nil
    }

    /// 最近一次失败的原因，成功时自动清空。只在内存里，不落盘。
    var lastError: String?

    private init() {
        storedBaseURL = defaults.string(forKey: Key.baseURL) ?? ""
        storedToken = defaults.string(forKey: Key.token) ?? ""
        storedAuto = defaults.object(forKey: Key.auto) as? Bool ?? true
        storedVersion = defaults.integer(forKey: Key.version)
        storedTime = defaults.double(forKey: Key.time)
    }

    var isConfigured: Bool { endpoint != nil && !token.trimmingCharacters(in: .whitespaces).isEmpty }

    /// 补协议、去空白、去结尾斜杠。写成 http://ip:8848 或 ip:8848 都能用。
    var endpoint: URL? {
        var text = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            text = "http://" + text
        }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    func noteSynced(version: Int) {
        storedVersion = version
        defaults.set(version, forKey: Key.version)
        storedTime = Date.now.timeIntervalSince1970
        defaults.set(storedTime, forKey: Key.time)
        lastError = nil
    }

    func noteFailure(_ text: String) {
        lastError = text
    }

    func forgetServer() {
        storedVersion = 0
        storedTime = 0
        defaults.set(0, forKey: Key.version)
        defaults.set(0.0, forKey: Key.time)
        lastError = nil
    }

    /// 「3 分钟前」这种人话，比绝对时间更好扫一眼
    var lastBackupText: String {
        guard let lastBackupAt else { return "还没备份过" }
        let seconds = Int(Date.now.timeIntervalSince(lastBackupAt))
        if seconds < 60 { return "刚刚备份" }
        if seconds < 3600 { return "\(seconds / 60) 分钟前备份" }
        if seconds < 86_400 { return "\(seconds / 3600) 小时前备份" }
        return "\(seconds / 86_400) 天前备份"
    }
}
