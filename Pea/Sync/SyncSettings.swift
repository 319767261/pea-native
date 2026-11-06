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
        static let client = "pea.sync.clientID"
        static let autoPull = "pea.sync.autoPull"
    }

    private let defaults = UserDefaults.standard

    private var storedBaseURL: String
    private var storedToken: String
    private var storedAuto: Bool
    private var storedVersion: Int
    private var storedTime: Double
    private var storedClient: String
    private var storedAutoPull: Bool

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

    // MARK: 实时状态（只在内存里）

    /// 服务器当前是第几版，由长连接推过来。和 syncedVersion 不同：
    /// 它代表「服务器上是什么」，syncedVersion 代表「本机对齐到哪一版」。
    var serverVersion: Int = 0
    /// 服务器上当前谁在开单
    var remoteLock: LockState?
    /// 长连接是否在线。断线只会退回轮询，不影响本机开单。
    var live: Bool = false
    /// 本机有改动还没传上去。为真时绝不自动拉取，否则会把刚记的账冲掉。
    var hasLocalChanges: Bool = false
    /// 上传被服务器以 409 拒绝时，记下服务器的版本，界面据此提示手动处理
    var conflictVersion: Int?

    /// 本机身份。锁靠它认人——两台都叫「iPhone」的设备，按名字分会互相顶掉。
    var clientToken: String { storedClient }

    /// 服务器有新版本时自动拉到本机（本机没有未上传改动的前提下）
    var autoPull: Bool {
        get { storedAutoPull }
        set { storedAutoPull = newValue; defaults.set(newValue, forKey: Key.autoPull) }
    }

    /// 服务器上有没有本机还不知道的新版本
    var remoteAhead: Bool { serverVersion > syncedVersion }

    private init() {
        storedBaseURL = defaults.string(forKey: Key.baseURL) ?? ""
        storedToken = defaults.string(forKey: Key.token) ?? ""
        storedAuto = defaults.object(forKey: Key.auto) as? Bool ?? true
        storedVersion = defaults.integer(forKey: Key.version)
        storedTime = defaults.double(forKey: Key.time)
        storedAutoPull = defaults.object(forKey: Key.autoPull) as? Bool ?? true

        if let existing = defaults.string(forKey: Key.client), !existing.isEmpty {
            storedClient = existing
        } else {
            let fresh = UUID().uuidString
            storedClient = fresh
            defaults.set(fresh, forKey: Key.client)
        }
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
        conflictVersion = nil
        hasLocalChanges = false
        if version > serverVersion { serverVersion = version }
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
        serverVersion = 0
        remoteLock = nil
        conflictVersion = nil
        hasLocalChanges = false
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
