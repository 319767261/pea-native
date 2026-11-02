import SwiftUI
import UniformTypeIdentifiers
import PeaCore

struct DataHealthView: View {
    @Environment(AppStore.self) private var store
    @State private var exportDocument: JSONFile?
    @State private var exportName = ""
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingRestore: SnapshotMeta?
    @State private var snapshots: [SnapshotMeta] = []
    @State private var showImportConfirm = false
    @State private var pendingImportURL: URL?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                storageCard
                actionsCard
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
        .onAppear { reload() }
        .fileExporter(
            isPresented: $showExporter,
            document: exportDocument,
            contentType: .json,
            defaultFilename: exportName
        ) { _ in }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json]
        ) { result in
            if case .success(let url) = result {
                pendingImportURL = url
                showImportConfirm = true
            }
        }
        .confirmationDialog(
            "导入会覆盖当前数据吗？",
            isPresented: $showImportConfirm,
            titleVisibility: .visible
        ) {
            Button("导入并覆盖", role: .destructive) {
                if let url = pendingImportURL { performImport(url) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("导入前会自动把当前数据存一份快照，导错了可以在下面列表里退回来。")
        }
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
                    showImporter = true
                } label: {
                    Label("导入备份", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(PeaSecondaryButtonStyle())

                Text("导出的是 JSON 文件，存到「文件」或 iCloud 都能用；换手机时导入它即可完整恢复。")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .multilineTextAlignment(.center)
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
                                Text(meta.createdAt.formatted(.dateTime.month().day().hour().minute()))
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

    private func performImport(_ url: URL) {
        do {
            try store.importBackup(from: url)
            reload()
        } catch {
            store.show(error.localizedDescription, kind: .failure)
        }
        pendingImportURL = nil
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
