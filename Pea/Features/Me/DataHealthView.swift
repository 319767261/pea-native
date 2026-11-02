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

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                storageCard
                actionsCard
                tipsCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(PeaTheme.background)
        .navigationTitle("数据健康")
        .navigationBarTitleDisplayMode(.inline)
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

    private var tipsCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 6) {
                Text("什么时候该导出？").font(.system(size: 13, weight: .semibold))
                Text("换手机、重装 App、盘点前各导一次。导出的文件是独立副本，删掉 App 也不会跟着消失，把它存进 iCloud 云盘或发给自己一份，换机后导入即可。")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .lineSpacing(3)
            }
        }
    }

    // MARK: 动作

    private func openPicker() {
        BackupPicker.present(
            onPick: { url in load(url, temporary: true) },
            onCancel: {}
        )
    }

    /// 读文件并解析。解析成功才弹确认框，解析失败直接说明原因，
    /// 不会出现「点了文件却什么都没发生」。
    private func load(_ url: URL, temporary: Bool = false) {
        do {
            let ledger = try store.prepareImport(from: url)
            pendingBackup = PendingBackup(fileName: url.lastPathComponent, ledger: ledger)
            // 选择器复制到临时目录的副本，读完就删，不占空间
            if temporary { try? FileManager.default.removeItem(at: url) }
        } catch {
            store.show("导入失败：\(importFailureText(error))", kind: .failure)
        }
    }

    private func exportBackup() {
        do {
            let result = try store.exportBackupData()
            exportDocument = JSONFile(data: result.data)
            exportName = result.fileName.replacingOccurrences(of: ".json", with: "")
            showExporter = true
        } catch {
            store.show(error.localizedDescription, kind: .failure)
        }
    }

    private func applyPendingImport() {
        guard let pending = pendingBackup else { return }
        store.applyImport(pending.ledger)
        pendingBackup = nil
    }

    private func importMessage(for pending: PendingBackup) -> String {
        let incoming = "这份备份：\(pending.ledger.products.count) 个商品、\(pending.ledger.sales.count) 条流水、\(pending.ledger.returns.count) 条退货。"
        let current = "当前本机：\(store.ledger.products.count) 个商品、\(store.ledger.sales.count) 条流水。"
        return "\(pending.fileName)\n\(incoming)\n\n\(current)\n导入会整体替换本机数据，且不能撤销，建议先导出一份当前数据留底。"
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
