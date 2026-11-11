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
    @State private var backup = BackupSettings.shared
    @State private var exportDocument: JSONFile?
    @State private var exportName = ""
    @State private var showExporter = false
    @State private var pendingBackup: PendingBackup?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                storageCard
                autoBackupCard
                actionsCard
                safetyCard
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

    /// 这次新加的主角：自动把账本抄到「文件」App 能看见的文件夹。
    private var autoBackupCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("自动备份到文件夹").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    StatPill(text: backup.summaryText,
                             tint: backup.autoMirror ? (backup.lastError == nil ? PeaTheme.success : PeaTheme.warning)
                                                     : PeaTheme.muted)
                }

                Toggle(isOn: autoMirrorBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("每次改动后自动更新备份").font(.system(size: 13))
                        Text("保证文件夹里那份永远是最新的").font(.system(size: 11)).foregroundStyle(PeaTheme.muted)
                    }
                }
                .tint(PeaTheme.primaryDark)

                HStack(spacing: 6) {
                    Image(systemName: "folder")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(PeaTheme.primaryDark)
                    Text("「文件」App › 我的 iPhone › 豌豆 › \(BackupMirror.folderTitle)")
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.muted)
                }

                Text("\(backup.lastMirrorText) · 按天留存最近 \(BackupMirror.keepSnapshots) 天")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)

                if let error = backup.lastError {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.danger)
                        .lineSpacing(2)
                }

                HStack(spacing: 10) {
                    Button {
                        openInFilesApp()
                    } label: {
                        Label("在「文件」中查看", systemImage: "folder")
                    }
                    .buttonStyle(PeaSecondaryButtonStyle(fullWidth: false))

                    Button {
                        backupNow()
                    } label: {
                        Label("立即备份", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(PeaSecondaryButtonStyle(fullWidth: false))

                    Spacer(minLength: 0)
                }

                Divider()

                externalFolderSection
            }
        }
    }

    /// 真正能扛住「卸载重装」的那一份：放在 App 沙盒之外。
    private var externalFolderSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("另外存一份到别处").font(.system(size: 13, weight: .semibold))

            if let name = backup.folderName {
                HStack(spacing: 8) {
                    Image(systemName: "externaldrive.badge.checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PeaTheme.success)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.system(size: 13)).foregroundStyle(PeaTheme.ink).lineLimit(1)
                        Text("在 App 外，卸载豌豆也不会丢").font(.system(size: 11)).foregroundStyle(PeaTheme.success)
                    }
                    Spacer(minLength: 6)
                    Button("更换") { chooseFolder() }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PeaTheme.primaryDark)
                        .buttonStyle(.plain)
                    Button("取消") {
                        backup.clearFolder()
                        store.show("已停止外部备份", kind: .info)
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(PeaTheme.muted)
                    .buttonStyle(.plain)
                }
            } else {
                Text("建议选 iCloud 云盘里新建的「豌豆备份」文件夹：换手机、卸载重装、甚至手机丢了，这份都还在。")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .lineSpacing(3)
                Button {
                    chooseFolder()
                } label: {
                    Label("选择文件夹", systemImage: "folder.badge.plus")
                }
                .buttonStyle(PeaSecondaryButtonStyle())
            }
        }
    }

    private var actionsCard: some View {
        PeaCard {
            VStack(spacing: 10) {
                Button {
                    exportBackup()
                } label: {
                    Label("导出备份到「文件」", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(PeaPrimaryButtonStyle())

                Button {
                    openPicker()
                } label: {
                    Label("从「文件」选择备份", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(PeaSecondaryButtonStyle())

                Text("导出的是完整账本 JSON，可以发微信、存 iCloud、拷到电脑；换手机或重装后选它导入即可恢复。")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .multilineTextAlignment(.center)
            }
        }
    }

    /// 用户最担心的那句「私钥丢了怎么办」，在这里一次说清。
    private var safetyCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("私钥丢了，数据还在吗？").font(.system(size: 13, weight: .semibold))
                Text("在。账本存在这台手机里 App 自己的目录，跟签名用的证书、私钥没有关系。私钥丢了只是没法再签名安装新版本，已经装在手机上的 App 照常打开，数据一点不少。")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .lineSpacing(3)

                Text("会让数据消失的只有这几种情况：")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PeaTheme.ink)
                    .padding(.top, 2)

                bullet("卸载 App。同一个 Apple ID 重签可以直接覆盖安装、数据保留；换一个 Apple ID 重签，通常要先删掉旧 App，这一删数据就没了。")
                bullet("换手机：旧手机上的数据不会自己跟过去，要导入备份。")
                bullet("手机丢失、损坏、被抹掉。")

                Text("所以最稳的做法是两件一起做：在下面选一个 iCloud 云盘文件夹作为外部备份位置（那份在 App 沙盒之外），再把「豌豆账本-最新.json」往电脑或 U 盘留一份。")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .lineSpacing(3)
                    .padding(.top, 2)
            }
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Text("·").font(.system(size: 11, weight: .bold)).foregroundStyle(PeaTheme.muted)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(PeaTheme.muted)
                .lineSpacing(2)
        }
    }

    // MARK: 动作

    private var autoMirrorBinding: Binding<Bool> {
        Binding(
            get: { backup.autoMirror },
            set: { newValue in
                backup.autoMirror = newValue
                // 刚打开开关就先写一份，别让用户等到下一次改动才看到文件
                if newValue { _ = BackupMirror.backupNow(store.ledger) }
            }
        )
    }

    private func openInFilesApp() {
        BackupMirror.openDocumentsInFilesApp { ok in
            if !ok {
                store.show("请手动打开「文件」App，进入「我的 iPhone › 豌豆」", kind: .info)
            }
        }
    }

    private func backupNow() {
        if let error = BackupMirror.backupNow(store.ledger) {
            store.show(error, kind: .failure)
        } else {
            store.show("已更新「文件」里的备份", kind: .success)
        }
    }

    private func chooseFolder() {
        BackupPicker.presentFolder(onPick: { url in
            if let error = backup.setFolder(url) {
                store.show(error, kind: .failure)
                return
            }
            if let error = BackupMirror.backupNow(store.ledger) {
                store.show(error, kind: .failure)
            } else {
                store.show("以后会自动备份到「\(url.lastPathComponent)」", kind: .success)
            }
        }, onCancel: {})
    }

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
