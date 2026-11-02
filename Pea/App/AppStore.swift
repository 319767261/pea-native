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
/// 所以用「整体 JSON + 原子写入」，逻辑简单、不易出错。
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

    init(directory: URL? = nil) {
        let base = directory ?? AppStore.defaultDirectory()
        rootDirectory = base
        ledgerURL = base.appendingPathComponent("ledger.json")

        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)

        ledger = AppStore.loadLedger(from: base.appendingPathComponent("ledger.json"))

        // 旧版本会在本机留最多 30 份快照，功能已经去掉，顺手清掉这些不再使用的文件。
        // 放在读账本之后，万一主文件读不出来也和这些旧快照无关了。
        try? FileManager.default.removeItem(at: base.appendingPathComponent("Snapshots", isDirectory: true))
    }

    private static func defaultDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Pea", isDirectory: true)
    }

    private static func loadLedger(from url: URL) -> Ledger {
        guard let data = try? Data(contentsOf: url) else { return .empty }
        return (try? BackupCodec.decode(data)) ?? .empty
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

    func persist() {
        do {
            let data = try BackupCodec.encode(ledger)
            try data.write(to: ledgerURL, options: .atomic)
            storageFailure = nil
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
        persist()
    }

    func show(_ text: String, kind: ToastMessage.Kind = .success) {
        toast = ToastMessage(text: text, kind: kind)
    }

    // MARK: - 备份

    func exportBackupData() throws -> (data: Data, fileName: String) {
        // 导出前先落一次盘，保证导出的就是本机最新的那份
        persist()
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

    /// 用解析好的账本整体覆盖当前数据。
    func applyImport(_ incoming: Ledger) {
        ledger = incoming
        persist()
        show("已导入 \(incoming.products.count) 个商品、\(incoming.sales.count) 条流水", kind: .success)
    }

    /// 从云端取回数据，整体覆盖本机。
    func applyCloudRestore(_ incoming: Ledger) {
        ledger = incoming
        persist()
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
