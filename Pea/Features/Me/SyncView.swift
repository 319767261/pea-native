import SwiftUI
import PeaCore

/// 服务器备份：填地址和令牌，之后每次改完自动传一份到店里那台小主机。
/// 手机上永远是当前账本，服务器只是留底和换机恢复用。
struct SyncView: View {
    @Environment(AppStore.self) private var store
    @State private var settings = SyncSettings.shared

    @State private var busy: Busy?
    @State private var pendingRestore: RestorePlan?

    private enum Busy { case probe, backup, restore }

    private struct RestorePlan: Identifiable {
        let id = UUID()
        var ledger: Ledger
        var meta: SyncMeta
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                statusCard
                addressCard
                actionCard
                tipsCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(PeaTheme.background)
        .navigationTitle("服务器备份")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if let plan = pendingRestore {
                PeaConfirmDialog(
                    icon: "arrow.down.circle",
                    tint: PeaTheme.warning,
                    title: "用服务器上的备份覆盖本机？",
                    message: restoreMessage(plan),
                    confirmTitle: "恢复并覆盖",
                    confirmTint: PeaTheme.danger,
                    onConfirm: { apply(plan) },
                    onCancel: { pendingRestore = nil }
                )
            }
        }
        .animation(.easeOut(duration: 0.18), value: pendingRestore?.id)
    }

    // MARK: 状态

    private var statusCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("备份状态").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    StatPill(text: statusText, tint: statusTint)
                }

                Text(settings.lastBackupText)
                    .font(.system(size: 12))
                    .foregroundStyle(PeaTheme.muted)

                if let error = settings.lastError {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.danger)
                        .lineSpacing(2)
                } else if settings.syncedVersion > 0 {
                    Text("服务器上是第 \(settings.syncedVersion) 版")
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.muted)
                }
            }
        }
    }

    private var statusText: String {
        if busy != nil { return "进行中" }
        if !settings.isConfigured { return "未配置" }
        if settings.lastError != nil { return "上次失败" }
        return settings.autoBackup ? "自动备份" : "仅手动"
    }

    private var statusTint: Color {
        if busy != nil { return PeaTheme.warning }
        if !settings.isConfigured { return PeaTheme.muted }
        if settings.lastError != nil { return PeaTheme.danger }
        return settings.autoBackup ? PeaTheme.success : PeaTheme.warning
    }

    // MARK: 地址

    private var addressCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 14) {
                Text("服务器").font(.system(size: 14, weight: .semibold))

                field("地址") {
                    TextField("192.168.1.10:8848", text: $settings.baseURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                field("令牌") {
                    SecureField("服务器第一次启动时会打印", text: $settings.token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Toggle(isOn: $settings.autoBackup) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("改完自动备份").font(.system(size: 13, weight: .medium))
                        Text("停手 4 秒后上传一次，连着改只传最后那次")
                            .font(.system(size: 11))
                            .foregroundStyle(PeaTheme.muted)
                    }
                }
                .tint(PeaTheme.primaryDark)
            }
        }
    }

    @ViewBuilder
    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(PeaTheme.muted)
            content()
                .font(.system(size: 14))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(PeaTheme.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(PeaTheme.line, lineWidth: 0.8)
                }
        }
    }

    // MARK: 动作

    private var actionCard: some View {
        PeaCard {
            VStack(spacing: 10) {
                Button {
                    Task { await testConnection() }
                } label: {
                    actionLabel(busy == .probe ? "正在连接…" : "测试连接",
                                icon: "antenna.radiowaves.left.and.right")
                }
                .buttonStyle(PeaSecondaryButtonStyle())
                .disabled(busy != nil)

                Button {
                    Task { await backupNow(force: false) }
                } label: {
                    actionLabel(busy == .backup ? "正在备份…" : "立即备份",
                                icon: "arrow.up.to.line")
                }
                .buttonStyle(PeaPrimaryButtonStyle())
                .disabled(busy != nil || !settings.isConfigured)

                Button {
                    Task { await loadForRestore() }
                } label: {
                    actionLabel(busy == .restore ? "正在读取…" : "从服务器恢复",
                                icon: "arrow.down.to.line")
                }
                .buttonStyle(PeaSecondaryButtonStyle())
                .disabled(busy != nil || !settings.isConfigured)

                if settings.lastError != nil, settings.isConfigured {
                    Button("以本机覆盖服务器") {
                        Task { await backupNow(force: true) }
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(PeaTheme.danger)
                    .disabled(busy != nil)
                    .padding(.top, 2)
                }
            }
        }
    }

    private func actionLabel(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
    }

    private var tipsCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 6) {
                Text("它是怎么工作的").font(.system(size: 13, weight: .semibold))
                Text("账本还是存在手机里，服务器只是多留一份。店里断网、主机没开机，照样能开单；等网络回来再补传。服务器每收到一版留一份快照，最多留 50 份。")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .lineSpacing(3)
            }
        }
    }

    // MARK: 具体动作

    @MainActor
    private func testConnection() async {
        guard let base = settings.endpoint, !settings.token.isEmpty else {
            store.show("先把地址和令牌填上", kind: .info)
            return
        }
        busy = .probe
        defer { busy = nil }
        do {
            let meta = try await SyncClient.probe(base: base, token: settings.token)
            let version = meta.version ?? 0
            settings.lastError = nil
            store.show(version > 0 ? "连上了，服务器上是第 \(version) 版" : "连上了，服务器上还没有备份", kind: .success)
        } catch {
            settings.noteFailure(error.localizedDescription)
            store.show(error.localizedDescription, kind: .failure)
        }
    }

    @MainActor
    private func backupNow(force: Bool) async {
        guard settings.isConfigured else {
            store.show("先把地址和令牌填上", kind: .info)
            return
        }
        busy = .backup
        defer { busy = nil }
        do {
            let data = try store.exportBackupData().data
            let outcome = await SyncEngine.shared.upload(data, force: force)
            switch outcome {
            case .ok(let version, let unchanged):
                store.show(unchanged ? "服务器上已经是最新的（第 \(version) 版）" : "已备份到服务器（第 \(version) 版）", kind: .success)
            case .failed(let text):
                store.show(text, kind: .failure)
            }
        } catch {
            store.show("打包账本失败：\(error.localizedDescription)", kind: .failure)
        }
    }

    @MainActor
    private func loadForRestore() async {
        guard settings.isConfigured else {
            store.show("先把地址和令牌填上", kind: .info)
            return
        }
        busy = .restore
        defer { busy = nil }
        do {
            let (data, meta) = try await SyncEngine.shared.fetchLedger()
            pendingRestore = RestorePlan(ledger: try BackupCodec.decode(data), meta: meta)
        } catch {
            store.show(error.localizedDescription, kind: .failure)
        }
    }

    @MainActor
    private func apply(_ plan: RestorePlan) {
        pendingRestore = nil
        // 先认下版本号，紧接着 applyImport 会触发一次自动上传，
        // 此时带着正确的基准，服务器发现内容一样就直接回 unchanged，不制造多余快照。
        settings.noteSynced(version: plan.meta.version ?? 0)
        store.applyImport(plan.ledger)
    }

    private func restoreMessage(_ plan: RestorePlan) -> String {
        let ledger = plan.ledger
        return "服务器上是第 \(plan.meta.version ?? 0) 版，\(stampText(plan.meta.updatedAt))，"
            + "共 \(ledger.products.count) 个商品、\(ledger.sales.count) 条销售、\(ledger.returns.count) 条退货。\n本机现有数据会被替换。"
    }

    private func stampText(_ iso: String?) -> String {
        guard let iso, !iso.isEmpty else { return "时间未知" }
        let parser = ISO8601DateFormatter()
        guard let date = parser.date(from: iso) else { return iso }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M 月 d 日 HH:mm"
        return formatter.string(from: date)
    }
}
