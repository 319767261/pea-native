import SwiftUI
import UniformTypeIdentifiers
import PeaCore

/// 待确认的导入：文件已解析成功，等用户点「导入并覆盖」。
private struct PendingBackup: Identifiable {
    let id = UUID()
    var fileName: String
    var ledger: Ledger
}

struct DataHealthView: View {
    @Environment(AppStore.self) private var store
    @State private var exportDocument: JSONFile?
    @State private var exportName = ""
    @State private var showExporter = false
    @State private var pendingBackup: PendingBackup?
    @State private var pendingRestore: SnapshotMeta?
    @State private var snapshots: [SnapshotMeta] = []
    @State private var inbox: [URL] = []

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                storageCard
                actionsCard
                cloudCard
                inboxCard
                snapshotCard
                tipsCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(PeaTheme.background)
        .navigationTitle("数据健康")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            reload()
            reloadInbox()
        }
        .fileExporter(
            isPresented: $showExporter,
            document: exportDocument,
            contentType: .json,
            defaultFilename: exportName
        ) { _ in }
        .overlay {
            if let pending = pendingBackup {
                PeaConfirmDialog(
                    icon: "square.and.arrow.down.on.square",
                    tint: PeaTheme.warning,
                    title: "导入并覆盖当前数据？",
                    message: importMessage(for: pending),
                    confirmTitle: "导入并覆盖",
                    confirmTint: PeaTheme.danger,
                    onConfirm: { applyPendingImport() },
                    onCancel: { pendingBackup = nil }
                )
            }
        }
        .animation(.easeOut(duration: 0.18), value: pendingBackup?.id)
        .confirmationDialog(
            "恢复到这份快照？",
            isPresented: Binding(
                get: { pendingRestore != nil },
                set: { if !$0 { pendingRestore = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("恢复", role: .destructive) {
                if let meta = pendingRestore { restore(meta) }
            }
            Button("取消", role: .cancel) { pendingRestore = nil }
        } message: {
            Text("当前数据会先被存成一份新快照，恢复后仍可再退回来。")
        }
    }

    // MARK: 卡片

    private var storageCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("存储状态").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    StatPill(text: store.storageFailure == nil ? "正常" : "写入异常",
                             tint: store.storageFailure == nil ? PeaTheme.success : PeaTheme.danger)
                }
                Text(store.storageDescription)
                    .font(.system(size: 12))
                    .foregroundStyle(PeaTheme.muted)
                Text("\(store.ledger.products.count) 个商品 · \(store.ledger.sales.count) 条销售 · \(store.ledger.returns.count) 条退货")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
            }
        }
    }

    private var actionsCard: some View {
        PeaCard {
            VStack(spacing: 10) {
                Button {
                    exportBackup()
                } label: {
                    Label("导出备份", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(PeaPrimaryButtonStyle())

                Button {
                    openPicker()
                } label: {
                    Label("从「文件」选择备份", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(PeaSecondaryButtonStyle())

                Text("导出的是 JSON 文件，存到「文件」或 iCloud 都能用；换手机时导入它即可完整恢复。")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .multilineTextAlignment(.center)
            }
        }
    }

    /// iCloud 云盘中转。不是 CloudKit 实时同步——那个要 iCloud 权限声明，
    /// 免费 Apple ID 重签的包拿不到；这里用用户授权的文件夹书签，纯文件读写。
    private var cloudCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("iCloud 同步", systemImage: "icloud")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    StatPill(
                        text: store.cloud.isLinked ? "已连接" : "未连接",
                        tint: store.cloud.isLinked ? PeaTheme.success : PeaTheme.muted
                    )
                }

                if store.cloud.isLinked {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.cloud.folderName ?? "iCloud 云盘")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(PeaTheme.ink)
                        Text(cloudStatusText)
                            .font(.system(size: 11))
                            .foregroundStyle(PeaTheme.muted)
                    }

                    HStack(spacing: 8) {
                        Button("立即同步") { syncCloudNow() }
                            .buttonStyle(PeaSecondaryButtonStyle())
                        Button("断开") { store.cloud.unlink() }
                            .buttonStyle(PeaSecondaryButtonStyle())
                    }
                } else {
                    Text("在 iCloud 云盘里选一个文件夹，之后每次改动都会自动写进去；换机或重装 App 后用同一个文件夹就能把数据取回来。")
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.muted)
                        .lineSpacing(3)

                    Button {
                        pickCloudFolder()
                    } label: {
                        Label("选择文件夹", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(PeaSecondaryButtonStyle())
                }

                if let failure = store.cloud.failure {
                    Text(failure)
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.danger)
                }
            }
        }
    }

    private var cloudStatusText: String {
        guard let date = store.cloud.lastSyncAt else {
            return "还没有写入过，改一次数据就会自动同步"
        }
        return "上次同步 \(PeaDate.dayTimeLabel(date))"
    }

    /// 文件选择器直接把备份放进「文件 → 我的 iPhone → 豌豆」时的备用入口。
    private var inboxCard: some View {
        PeaCard(padding: 0) {
            VStack(spacing: 0) {
                HStack {
                    Text("App 文件夹里的备份").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Button("刷新") { reloadInbox() }
                        .buttonStyle(PeaCompactGhostStyle())
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 6)

                Text("打开「文件」App → 我的 iPhone → 豌豆，把备份拷进这个文件夹，它就会出现在下面，点「导入」即可。")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)

                if inbox.isEmpty {
                    Text("文件夹里还没有备份文件")
                        .font(.system(size: 12))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 14)
                } else {
                    ForEach(inbox, id: \.self) { url in
                        Divider().padding(.leading, 14)
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(url.lastPathComponent)
                                    .font(.system(size: 13, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text(fileSizeText(url))
                                    .font(.system(size: 11))
                                    .foregroundStyle(PeaTheme.muted)
                            }
                            Spacer()
                            Button("导入") { load(url) }
                                .buttonStyle(PeaCompactGhostStyle())
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    }
                    .padding(.bottom, 6)
                }
            }
        }
    }

    private var snapshotCard: some View {
        PeaCard(padding: 0) {
            VStack(spacing: 0) {
                HStack {
                    Text("本机快照").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text("保留最近 30 份").font(.system(size: 11)).foregroundStyle(PeaTheme.muted)
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 8)

                if snapshots.isEmpty {
                    Text("还没有快照，做一次开单或导出就会生成")
                        .font(.system(size: 12))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 14)
                } else {
                    ForEach(Array(snapshots.prefix(12).enumerated()), id: \.element.id) { index, meta in
                        if index > 0 { Divider().padding(.leading, 14) }
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(PeaDate.dayTimeLabel(meta.createdAt))
                                    .font(.system(size: 13, weight: .medium))
                                Text("\(meta.kind.title) · \(max(1, meta.byteCount / 1024)) KB")
                                    .font(.system(size: 11))
                                    .foregroundStyle(PeaTheme.muted)
                            }
                            Spacer()
                            Button("恢复") { pendingRestore = meta }
                                .buttonStyle(PeaCompactGhostStyle())
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    }
                    .padding(.bottom, 6)
                }
            }
        }
    }

    private var tipsCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 6) {
                Text("什么时候该导出？").font(.system(size: 13, weight: .semibold))
                Text("换手机、重装 App、盘点前各导一次。本机快照和 App 在同一块存储里，卸载 App 会一起消失，只有导出的文件是独立副本。")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .lineSpacing(3)
            }
        }
    }

    // MARK: 动作

    private func reload() {
        snapshots = store.snapshots()
    }

    private func reloadInbox() {
        inbox = store.inboxBackups()
    }

    private func fileSizeText(_ url: URL) -> String {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return "\(max(1, size / 1024)) KB"
    }

    private func openPicker() {
        BackupPicker.present(
            onPick: { url in load(url, temporary: true) },
            onCancel: {}
        )
    }

    /// 选文件夹并立刻写一次，让用户当场看到「已连接」而不是空等。
    private func pickCloudFolder() {
        FolderPicker.present(
            onPick: { url in
                do {
                    try store.cloud.link(url)
                    store.cloud.syncNow(store.ledger)
                    if let failure = store.cloud.failure {
                        store.show(failure, kind: .failure)
                    } else {
                        store.show("已连接，当前数据已写入云盘", kind: .success)
                    }
                } catch {
                    store.show("这个文件夹用不了：\(error.localizedDescription)", kind: .failure)
                }
            },
            onCancel: {}
        )
    }

    private func syncCloudNow() {
        if store.cloud.syncNow(store.ledger) {
            store.show("已同步到云盘", kind: .success)
        } else {
            store.show(store.cloud.failure ?? "同步失败", kind: .failure)
        }
    }

    /// 读文件并解析。解析成功才弹确认框，解析失败直接说明原因，
    /// 不会出现「点了文件却什么都没发生」。
    private func load(_ url: URL, temporary: Bool = false) {
        do {
            let ledger = try store.prepareImport(from: url)
            pendingBackup = PendingBackup(fileName: url.lastPathComponent, ledger: ledger)
            // 选择器复制到临时目录的副本，读完就删，不占空间；
            // App 文件夹里的是你自己的文件，保留不动。
            if temporary { try? FileManager.default.removeItem(at: url) }
        } catch {
            store.show("导入失败：\(importFailureText(error))", kind: .failure)
        }
        reloadInbox()
    }

    private func exportBackup() {
        do {
            let result = try store.exportBackupData()
            exportDocument = JSONFile(data: result.data)
            exportName = result.fileName.replacingOccurrences(of: ".json", with: "")
            showExporter = true
            reload()
        } catch {
            store.show(error.localizedDescription, kind: .failure)
        }
    }
    private func applyPendingImport() {
        guard let pending = pendingBackup else { return }
        store.applyImport(pending.ledger)
        pendingBackup = nil
        reload()
    }

    private func importMessage(for pending: PendingBackup) -> String {
        let incoming = "这份备份：\(pending.ledger.products.count) 个商品、\(pending.ledger.sales.count) 条流水、\(pending.ledger.returns.count) 条退货。"
        let current = "当前本机：\(store.ledger.products.count) 个商品、\(store.ledger.sales.count) 条流水。"
        return "\(pending.fileName)\n\(incoming)\n\n导入会整体替换\(current)导入前的数据会自动存一份快照，随时可以退回来。"
    }

    private func importFailureText(_ error: Error) -> String {
        if let backupError = error as? BackupError {
            return backupError.errorDescription ?? "文件无法识别"
        }
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain {
            switch CocoaError.Code(rawValue: nsError.code) {
            case .fileReadNoPermission:
                return "没有权限读取这个文件，请先把它存到「文件」App 再试"
            case .fileReadNoSuchFile:
                return "文件读不到，可能已被移动或删除"
            case .fileReadCorruptFile, .fileReadInapplicableStringEncoding:
                return "文件内容不是豌豆的备份"
            default:
                return nsError.localizedDescription
            }
        }
        return nsError.localizedDescription
    }

    private func restore(_ meta: SnapshotMeta) {
        do {
            try store.restore(snapshot: meta.id)
            reload()
        } catch {
            store.show(error.localizedDescription, kind: .failure)
        }
        pendingRestore = nil
    }
}

/// 导出用的文件包装
struct JSONFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
