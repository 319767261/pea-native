import Foundation
import Observation
import PeaCore

/// 一条轻提示，替代网页版的 toast
struct ToastMessage: Identifiable, Equatable {
    enum Kind { case success, failure, info }
    let id = UUID()
    var text: String
    var kind: Kind
}

enum SnapshotKind: String, Codable, Sendable {
    case automatic = "auto"
    case daily
    case manual
    case migration

    var title: String {
        switch self {
        case .automatic: return "自动"
        case .daily: return "每日备份"
        case .manual: return "手动"
        case .migration: return "迁移"
        }
    }
}

struct SnapshotMeta: Identifiable, Hashable, Sendable {
    var id: String
    var kind: SnapshotKind
    var createdAt: Date
    var byteCount: Int
}

/// 「我的」页统计格点击后要跳去哪。
///
/// 底部 Tab 由 RootView 持有，页面自己切不过去，所以用这个请求对象
/// 把「目标页 + 目标状态」交给 RootView 与目标页各自消费。
struct TabJump: Equatable {
    enum Target: Equatable {
        case productsAll        // 商品页，默认排序
        case productsLowStock   // 商品页，库存少的排前面
        case reportSales        // 报表 → 流水 → 销售，全部区间
        case reportExpenses     // 报表 → 流水 → 费用，全部区间
    }

    var target: Target
    /// 每次点击都是新请求，避免连续点同一格时被去重
    var token = UUID()

    var tab: AppTab {
        switch target {
        case .productsAll, .productsLowStock: return .products
        case .reportSales, .reportExpenses: return .reports
        }
    }
}

/// 账本的内存态 + 落盘。数据量很小（几万条销售也只有几 MB），
/// 所以用「整体 JSON + 原子写入 + 定期快照」，逻辑简单、可恢复。
@Observable
final class AppStore {

    private(set) var ledger: Ledger
    var toast: ToastMessage?
    /// 落盘失败时常驻的红色提示，明确告诉用户数据没存进去
    private(set) var storageFailure: String?

    /// 当前选中的底部 Tab。放在这里是为了让「我的」页的统计格能切页。
    var selectedTab: AppTab = .home
    /// 跨页跳转请求，目标页消费后置空
    var jump: TabJump?

    /// iCloud 云盘中转（文件夹书签，不是 CloudKit）
    let cloud = CloudBridge()

    private let fileManager = FileManager.default
    private let rootDirectory: URL
    private let ledgerURL: URL
    private let snapshotDirectory: URL

    private static let maxSnapshots = 30

    init(directory: URL? = nil) {
        let base = directory ?? AppStore.defaultDirectory()
        rootDirectory = base
        ledgerURL = base.appendingPathComponent("ledger.json")
        snapshotDirectory = base.appendingPathComponent("Snapshots", isDirectory: true)

        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: snapshotDirectory, withIntermediateDirectories: true)

        ledger = AppStore.loadLedger(from: base.appendingPathComponent("ledger.json"))
    }

    private static func defaultDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Pea", isDirectory: true)
    }

    private static func loadLedger(from url: URL) -> Ledger {
        guard let data = try? Data(contentsOf: url) else { return .empty }
        if let ledger = try? BackupCodec.decode(data) { return ledger }
        // 主文件损坏时尝试最近一份快照
        let directory = url.deletingLastPathComponent().appendingPathComponent("Snapshots", isDirectory: true)
        if let restored = SnapshotStore.latestValid(in: directory) { return restored }
        return .empty
    }

    // MARK: - 写操作

    /// 所有业务操作统一走这里：先改内存，成功才落盘，落盘失败保留红条。
    @discardableResult
    func mutate<T>(_ action: (inout Ledger) throws -> T) -> T? {
        do {
            let result = try action(&ledger)
            persist()
            return result
        } catch {
            show(error.localizedDescription, kind: .failure)
            return nil
        }
    }

    func persist(kind: SnapshotKind = .automatic) {
        do {
            let data = try BackupCodec.encode(ledger)
            try data.write(to: ledgerURL, options: .atomic)
            storageFailure = nil
            SnapshotStore.writeIfNeeded(
                data: data,
                kind: kind,
                directory: snapshotDirectory,
                limit: Self.maxSnapshots
            )
            // 本机落盘成功后才写云端：本机都写不进去时，云端更不该覆盖旧数据
            cloud.scheduleSync(ledger)
        } catch {
            // 写入失败时不能假装成功：红条常驻，同时清掉刚才的成功提示
            storageFailure = "数据没能写入本机：\(error.localizedDescription)"
            toast = ToastMessage(text: storageFailure ?? "写入失败", kind: .failure)
        }
    }

    /// 整体替换账本（仅用于 Debug 样例数据与恢复流程）
    func replaceAll(_ ledger: Ledger) {
        self.ledger = ledger
        persist(kind: .migration)
    }

    func show(_ text: String, kind: ToastMessage.Kind = .success) {
        toast = ToastMessage(text: text, kind: kind)
    }

    // MARK: - 备份

    func exportBackupData() throws -> (data: Data, fileName: String) {
        // 导出前先留一份手动快照，导入错了还能退回来
        persist(kind: .manual)
        let data = try BackupCodec.encode(ledger)
        return (data, BackupCodec.suggestedFileName())
    }

    /// 只解析不落盘：先把文件内容读出来给界面看（有几件商品、几条流水），
    /// 用户确认后再调用 `applyImport` 覆盖，避免误点就把数据换掉。
    func prepareImport(from url: URL) throws -> Ledger {
        let needsAccess = url.startAccessingSecurityScopedResource()
        defer { if needsAccess { url.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: url)
        return try BackupCodec.decode(data)
    }

    /// 用解析好的账本整体覆盖当前数据。覆盖前先留一份手动快照，
    /// 导错了可以在「本机快照」里一键退回来。
    func applyImport(_ incoming: Ledger) {
        persist(kind: .manual)
        ledger = incoming
        persist(kind: .migration)
        show("已导入 \(incoming.products.count) 个商品、\(incoming.sales.count) 条流水", kind: .success)
    }

    func snapshots() -> [SnapshotMeta] {
        SnapshotStore.list(in: snapshotDirectory)
    }

    /// 从云端取回数据。和导入备份走同一条路：先给本机留一份快照再覆盖，
    /// 取错了能在「本机快照」里退回来。
    func applyCloudRestore(_ incoming: Ledger) {
        persist(kind: .manual)
        ledger = incoming
        persist(kind: .migration)
        show("已从 iCloud 取回 \(incoming.products.count) 个商品、\(incoming.sales.count) 条流水", kind: .success)
    }

    /// 「文件」App 里 App 自己的文件夹（Documents）。
    /// 开启文件共享后，用户可以在「文件 → 我的 iPhone → 豌豆」里直接看到它，
    /// 把备份拷进来就能在 App 内一键导入——完全不依赖系统文件选择器。
    func inboxBackups() -> [URL] {
        guard let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return []
        }
        let files = (try? fileManager.contentsOfDirectory(
            at: documents,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return files
            .filter { ["json", "txt"].contains($0.pathExtension.lowercased()) }
            .sorted { left, right in
                let a = (try? left.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let b = (try? right.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return a > b
            }
    }

    func restore(snapshot id: String) throws {
        guard let ledger = SnapshotStore.load(id: id, in: snapshotDirectory) else {
            throw BackupError.corrupted("快照不存在或已损坏")
        }
        // 回滚前把当前状态存一份，误操作可再退回来
        persist(kind: .manual)
        self.ledger = ledger
        persist(kind: .migration)
        show("已恢复到该版本", kind: .success)
    }

    var storageDescription: String {
        let size = (try? fileManager.attributesOfItem(atPath: ledgerURL.path)[.size] as? Int) ?? 0
        return "本机 JSON 文件 · 约 \(max(1, (size ?? 0) / 1024)) KB"
    }

    // MARK: - 派生数据

    var todayStats: RangeStats {
        Reporter.stats(for: ledger, in: DayMath.interval(for: .today))
    }

    var monthStats: RangeStats {
        Reporter.stats(for: ledger, in: DayMath.interval(for: .thisMonth))
    }

    var allStats: RangeStats {
        Reporter.allTimeStats(for: ledger)
    }

    func recentSales(limit: Int = 8) -> [Sale] {
        ledger.sales.sorted { $0.time > $1.time }.prefix(limit).map { $0 }
    }
}

// MARK: - 快照文件

enum SnapshotStore {

    struct Envelope: Codable {
        var id: String
        var kind: SnapshotKind
        var createdAt: Date
        var checksum: String
        var payload: Ledger
    }

    static func list(in directory: URL) -> [SnapshotMeta] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else {
            return []
        }
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { url -> SnapshotMeta? in
                guard let data = try? Data(contentsOf: url),
                      let envelope = try? BackupCodec.makeDecoder().decode(Envelope.self, from: data)
                else { return nil }
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? data.count
                return SnapshotMeta(id: envelope.id, kind: envelope.kind, createdAt: envelope.createdAt, byteCount: size)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    static func load(id: String, in directory: URL) -> Ledger? {
        let url = directory.appendingPathComponent("\(id).json")
        guard let data = try? Data(contentsOf: url),
              let envelope = try? BackupCodec.makeDecoder().decode(Envelope.self, from: data)
        else { return nil }
        return envelope.payload
    }

    static func latestValid(in directory: URL) -> Ledger? {
        for meta in list(in: directory) {
            if let ledger = load(id: meta.id, in: directory) { return ledger }
        }
        return nil
    }

    /// 同一天只留一份每日快照；自动快照每 10 分钟最多一份，避免频繁占空间。
    static func writeIfNeeded(data: Data, kind: SnapshotKind, directory: URL, limit: Int) {
        let existing = list(in: directory)

        if kind == .daily {
            let hasToday = existing.contains { meta in
                meta.kind == .daily && Calendar.current.isDateInToday(meta.createdAt)
            }
            if hasToday { return }
        }
        if kind == .automatic, let newest = existing.first,
           newest.kind == .automatic,
           Date().timeIntervalSince(newest.createdAt) < 600 {
            return
        }

        let id = UUID().uuidString
        let envelope = Envelope(
            id: id,
            kind: kind,
            createdAt: .now,
            checksum: Checksum.fnv1a(data),
            payload: (try? BackupCodec.decode(data)) ?? .empty
        )
        guard let encoded = try? BackupCodec.makeEncoder().encode(envelope) else { return }
        try? encoded.write(to: directory.appendingPathComponent("\(id).json"), options: .atomic)

        // 超出上限时删最旧的
        let after = list(in: directory)
        if after.count > limit {
            for meta in after.dropFirst(limit) {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent("\(meta.id).json"))
            }
        }
    }
}
