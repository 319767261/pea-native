import Foundation
import Observation
import PeaCore
import UIKit

/// 「自动备份到文件夹」的设置与状态。
///
/// 账本本体仍写在 Application Support（系统保护的沙盒位置），
/// 这里只负责在每次落盘后再抄一份到看得见、拿得走的地方：
/// 1. 自己的 Documents/豌豆账本 —— 在「文件」App 里能直接看到、复制；
/// 2. 用户挑的外部文件夹（iCloud 云盘、U 盘、另一台设备的共享目录）——
///    这份在 App 沙盒之外，卸载 App 也不会被清掉，才算真正的独立副本。
@Observable
final class BackupSettings {

    static let shared = BackupSettings()

    private enum Key {
        static let autoMirror = "pea.backup.autoMirror"
        static let bookmark = "pea.backup.bookmark"
        static let folderName = "pea.backup.folderName"
        static let lastAt = "pea.backup.lastAt"
    }

    private let defaults = UserDefaults.standard

    private var storedAutoMirror: Bool
    private var storedFolderName: String?
    private var storedLastAt: Date?

    /// 每次改动后自动更新备份文件夹，默认开。
    ///
    /// 真正的值放 `stored*`，对外用计算属性：改一次就落一次 UserDefaults，
    /// `@Observable` 生成的存取器和 `didSet` 混用容易出岔子。
    var autoMirror: Bool {
        get { storedAutoMirror }
        set { storedAutoMirror = newValue; defaults.set(newValue, forKey: Key.autoMirror) }
    }

    /// 用户额外指定的外部文件夹名（没设就是 nil）
    var folderName: String? { storedFolderName }

    var lastMirrorAt: Date? { storedLastAt }

    /// 最近一次备份失败的原因，成功时清空。只在内存里，不落盘。
    var lastError: String?

    init() {
        storedAutoMirror = defaults.object(forKey: Key.autoMirror) as? Bool ?? true
        storedFolderName = defaults.string(forKey: Key.folderName)
        let stamp = defaults.double(forKey: Key.lastAt)
        storedLastAt = stamp > 0 ? Date(timeIntervalSince1970: stamp) : nil
    }

    var hasExternalFolder: Bool {
        defaults.data(forKey: Key.bookmark) != nil
    }

    /// 「我的 → 数据健康」那一行右侧的小字
    var summaryText: String {
        if !autoMirror { return "已关闭" }
        if lastError != nil { return "上次失败" }
        return lastMirrorAt == nil ? "待备份" : "已开启"
    }

    var lastMirrorText: String {
        guard let lastMirrorAt else { return "还没备份过" }
        let text = BackupSettings.stamp.string(from: lastMirrorAt)
        if Calendar.current.isDateInToday(lastMirrorAt) { return "上次备份 今天 \(text)" }
        return "上次备份 \(text)"
    }

    // MARK: 外部文件夹

    /// 记住用户选的文件夹。返回错误文案，成功为 nil。
    @discardableResult
    func setFolder(_ url: URL) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        do {
            let bookmark = try url.bookmarkData(
                options: [],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            defaults.set(bookmark, forKey: Key.bookmark)
            defaults.set(url.lastPathComponent, forKey: Key.folderName)
            storedFolderName = url.lastPathComponent
            lastError = nil
            return nil
        } catch {
            lastError = "这个文件夹没记住：\(error.localizedDescription)"
            return lastError
        }
    }

    func clearFolder() {
        defaults.removeObject(forKey: Key.bookmark)
        defaults.removeObject(forKey: Key.folderName)
        storedFolderName = nil
        lastError = nil
    }

    /// 解析出文件夹地址。拿到 scoped == true 时，调用方写完要 stop。
    func resolveFolder() -> (url: URL, scoped: Bool)? {
        guard let data = defaults.data(forKey: Key.bookmark) else { return nil }
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else {
            lastError = "外部文件夹找不到了，请重新选一次"
            return nil
        }
        let scoped = url.startAccessingSecurityScopedResource()
        // 文件夹被移动过时书签会过期，趁这次访问权限还在，换一张新的
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(fresh, forKey: Key.bookmark)
        }
        return (url, scoped)
    }

    // MARK: 状态

    func noteSuccess(at date: Date = .now) {
        storedLastAt = date
        defaults.set(date.timeIntervalSince1970, forKey: Key.lastAt)
        lastError = nil
    }

    func noteFailure(_ text: String) {
        lastError = text
    }

    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()
}

/// 把账本抄到「文件」App 可见的文件夹，以及用户指定的外部文件夹。
///
/// 不做防抖、不排队：账本只有几百 KB，一次写两个文件是毫秒级的事，
/// 直接同步写反而能保证「界面上看到的数字，文件夹里一定有」。
enum BackupMirror {

    /// Documents 下的子文件夹名，也是「文件」App 里显示的名字
    static let folderTitle = "豌豆账本"
    static let latestFileName = "豌豆账本-最新.json"
    static let snapshotPrefix = "豌豆账本-"
    static let readmeName = "说明.txt"
    /// 导入覆盖前自动留的那一份，永远不参与按天清理
    static let sideCopyFileName = "豌豆账本-导入前备份.json"
    /// 按天留档，最多这么多份
    static let keepSnapshots = 14

    /// 「文件」App › 我的 iPhone › 豌豆 › 豌豆账本
    static var internalFolder: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return docs.appendingPathComponent(folderTitle, isDirectory: true)
    }

    /// 每次账本落盘后调用
    static func mirror(_ data: Data) {
        guard BackupSettings.shared.autoMirror else { return }
        apply(data)
    }

    /// 用户点「立即备份」：不看自动开关，一定要写
    @discardableResult
    static func backupNow(_ ledger: Ledger) -> String? {
        do {
            let data = try BackupCodec.encode(ledger)
            return apply(data)
        } catch {
            let text = "备份文件生成失败：\(error.localizedDescription)"
            BackupSettings.shared.noteFailure(text)
            return text
        }
    }

    /// 导入覆盖前，把当前账本单独存一份。
    /// 误点了「导入并覆盖」也能从「导入前备份.json」找回上一次的数据。
    static func saveSideCopy(_ data: Data) {
        let folder = internalFolder
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appendingPathComponent(sideCopyFileName), options: .atomic)
        } catch {
            BackupSettings.shared.noteFailure("覆盖前的那份没留成：\(error.localizedDescription)")
        }
    }

    /// 返回错误文案，全部成功为 nil
    @discardableResult
    private static func apply(_ data: Data) -> String? {
        var failures: [String] = []

        do {
            try write(data, into: internalFolder)
        } catch {
            failures.append("「文件」App 里的备份没写成：\(error.localizedDescription)")
        }

        if let folder = BackupSettings.shared.resolveFolder() {
            defer { if folder.scoped { folder.url.stopAccessingSecurityScopedResource() } }
            do {
                try write(data, into: folder.url)
            } catch {
                failures.append("「\(folder.url.lastPathComponent)」里的备份没写成：\(error.localizedDescription)")
            }
        }

        if failures.isEmpty {
            BackupSettings.shared.noteSuccess()
            return nil
        }
        let text = failures.joined(separator: "\n")
        BackupSettings.shared.noteFailure(text)
        return text
    }

    // MARK: 写文件

    private static func write(_ data: Data, into folder: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)

        // 「最新」每次覆盖；当天那份也覆盖，保证它总是当天最后一次的状态
        try data.write(to: folder.appendingPathComponent(latestFileName), options: .atomic)

        let snapshot = folder.appendingPathComponent(snapshotName())
        let isFirstWriteToday = !fm.fileExists(atPath: snapshot.path)
        try data.write(to: snapshot, options: .atomic)

        // 第一笔写入落在新的一天时顺手清理旧档，避免每次保存都去列目录
        if isFirstWriteToday { prune(in: folder) }
        writeReadmeIfNeeded(in: folder)
    }

    private static func snapshotName(for date: Date = .now) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let text = String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        return "\(snapshotPrefix)\(text).json"
    }

    private static func prune(in folder: URL) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: folder.path) else { return }
        let snapshots = names
            .filter {
                $0.hasPrefix(snapshotPrefix) && $0.hasSuffix(".json")
                    && $0 != latestFileName && $0 != sideCopyFileName
            }
            .sorted()
        guard snapshots.count > keepSnapshots else { return }
        for name in snapshots.dropLast(keepSnapshots) {
            try? fm.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    private static func writeReadmeIfNeeded(in folder: URL) {
        let url = folder.appendingPathComponent(readmeName)
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try? readme.write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: 打开「文件」App

    /// 跳到「文件」App 里本 App 的文件夹。失败时回调 false（老系统不认这个 scheme）。
    @MainActor
    static func openDocumentsInFilesApp(completion: @escaping (Bool) -> Void) {
        let documents = internalFolder.deletingLastPathComponent()
        guard let url = URL(string: "shareddocuments://" + documents.path) else {
            completion(false)
            return
        }
        UIApplication.shared.open(url, options: [:]) { ok in completion(ok) }
    }

    private static let readme = """
    豌豆 · 自动备份文件夹
    ======================

    这里存的是豌豆的全部数据：商品、销售、退货、费用、进货。

    每次在 App 里改动数据，下面两个文件会自动更新：

      豌豆账本-最新.json        最新的一份，每次改动后覆盖
      豌豆账本-20260101.json    按天留档，最多保留最近 14 天

    怎么恢复：
      打开豌豆 → 我的 → 数据健康 → 「从『文件』选择备份」
      选中「豌豆账本-最新.json」，确认导入并覆盖。

    重要：
      这个文件夹在 App 自己的沙盒里，卸载 App 会一起被删掉。
      想真正保险，请把 json 复制到 iCloud 云盘、电脑或 U 盘，
      或者在「数据健康」里把「另外存一份」设成 iCloud 云盘里的文件夹。
    """
}
