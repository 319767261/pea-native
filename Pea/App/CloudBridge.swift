import Foundation
import Observation
import PeaCore

/// iCloud 云盘中转：把账本写进用户授权的文件夹（通常在 iCloud 云盘里），
/// 换机或重装后从同一个文件夹读回来。
///
/// 为什么不是 CloudKit：那需要在签名里带 iCloud 权限声明，只有付费开发者
/// 账号能签发；用免费 Apple ID 重签的包请求 iCloud 容器会被系统直接拒绝，
/// 同步会静默失效——既不报错也不写数据。这里改走「用户主动授权的文件夹
/// 书签」，纯文件读写，不需要任何账号与权限声明。
///
/// 代价只有一条：卸载 App 会连同书签一起清掉，重装后要重新选一次文件夹。
/// 选完之后日常改动自动写云端，不需要再操作。
@Observable
final class CloudBridge {

    /// 云端文件名固定，换机时才能找到同一个
    static let fileName = "豌豆数据.json"

    private static let bookmarkKey = "pea.cloud.folderBookmark"
    private static let lastWriteKey = "pea.cloud.lastWriteAt"

    /// 云端文件夹的显示名，未连接时为 nil
    private(set) var folderName: String?
    /// 最近一次成功写入云端的时间
    private(set) var lastSyncAt: Date?
    /// 最近一次失败原因，成功一次即清空
    private(set) var failure: String?

    private let defaults: UserDefaults
    private var pendingTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.bookmarkKey),
           let url = Self.resolve(data) {
            folderName = Self.displayName(of: url)
        }
        lastSyncAt = defaults.object(forKey: Self.lastWriteKey) as? Date
    }

    var isLinked: Bool { folderName != nil }

    // MARK: - 连接与断开

    /// 记住用户选的文件夹。调用方传入文件选择器返回的 URL。
    func link(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        // iOS 没有 App Sandbox 的 security-scope 书签选项（那是 macOS 的），
        // 从文件选择器拿到的 URL 本身就是安全作用域，存普通书签即可，
        // 解析出来后照样要 startAccessingSecurityScopedResource。
        let bookmark = try url.bookmarkData(
            options: [],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        defaults.set(bookmark, forKey: Self.bookmarkKey)
        folderName = Self.displayName(of: url)
        failure = nil
    }

    func unlink() {
        pendingTask?.cancel()
        pendingTask = nil
        defaults.removeObject(forKey: Self.bookmarkKey)
        defaults.removeObject(forKey: Self.lastWriteKey)
        folderName = nil
        lastSyncAt = nil
        failure = nil
    }

    // MARK: - 写云端

    /// 立刻写一次。成功返回 true，供界面决定提示文案。
    @discardableResult
    func syncNow(_ ledger: Ledger) -> Bool {
        guard let folder = folderURL else {
            failure = "云端文件夹已失效，请重新选择"
            return false
        }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }

        do {
            let data = try BackupCodec.encode(ledger)
            // 原子写：iCloud 不会读到写了一半的文件
            try data.write(to: folder.appendingPathComponent(Self.fileName), options: .atomic)
            let now = Date.now
            defaults.set(now, forKey: Self.lastWriteKey)
            lastSyncAt = now
            failure = nil
            return true
        } catch {
            failure = "写入云盘失败：\(error.localizedDescription)"
            return false
        }
    }

    /// 每次落盘后调用。3 秒内的多次改动合并成一次写入，
    /// 避免连续开单时反复触发 iCloud 上传。
    func scheduleSync(_ ledger: Ledger) {
        guard isLinked else { return }
        pendingTask?.cancel()
        pendingTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.syncNow(ledger)
        }
    }

    // MARK: - 读云端

    /// 云端文件比本机新时返回它，供启动时提示恢复。
    /// 本机从没写过云端（换机、重装）时，任何云端文件都算更新。
    func newerRemote() -> (ledger: Ledger, exportedAt: Date)? {
        guard let folder = folderURL else { return nil }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }

        let target = folder.appendingPathComponent(Self.fileName)
        guard let data = try? Data(contentsOf: target),
              let document = try? BackupCodec.makeDecoder().decode(BackupDocument.self, from: data),
              document.format == BackupDocument.formatIdentifier
        else { return nil }

        let local = lastSyncAt ?? .distantPast
        guard document.exportedAt > local.addingTimeInterval(1) else { return nil }
        return (document.ledger, document.exportedAt)
    }

    // MARK: - 内部

    private var folderURL: URL? {
        guard let data = defaults.data(forKey: Self.bookmarkKey) else { return nil }
        return Self.resolve(data)
    }

    private static func resolve(_ bookmark: Data) -> URL? {
        var stale = false
        return try? URL(
            resolvingBookmarkData: bookmark,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        )
    }

    private static func displayName(of url: URL) -> String {
        let name = url.lastPathComponent
        // iCloud 云盘根目录的末段是容器目录名，对用户没有意义
        if name.isEmpty || name.contains("~") {
            return "iCloud 云盘"
        }
        return name
    }
}
