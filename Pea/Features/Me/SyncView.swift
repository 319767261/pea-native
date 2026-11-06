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
                conflictCard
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

                HStack(spacing: 6) {
                    Circle()
                        .fill(settings.live ? PeaTheme.success : PeaTheme.muted.opacity(0.35))
                        .frame(width: 6, height: 6)
                    Text(liveText)
                        .font(.system(size: 11))
                        .foregroundStyle(settings.live ? PeaTheme.success : PeaTheme.muted)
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
                    Text(versionLine)
                        .font(.system(size: 11))
                        .foregroundStyle(settings.remoteAhead ? PeaTheme.warning : PeaTheme.muted)
                }
            }
        }
    }

    private var liveText: String {
        guard settings.isConfigured else { return "还没连服务器" }
        if settings.live { return "实时连接中" }
        return "连接断了，正在重试"
    }

    private var versionLine: String {
        let server = settings.serverVersion
        let mine = settings.syncedVersion
        if server > mine { return "服务器到第 \(server) 版了，本机还停在 \(mine)" }
        if mine > server { return "本机第 \(mine) 版，服务器第 \(max(server, 0)) 版" }
        return "本机与服务器同为第 \(mine) 版"
    }

    /// 两边都改了才出现。不给自动合并——同一笔单该以哪边为准，只有店里的人知道。
    @ViewBuilder
    private var conflictCard: some View {
        if let version = settings.conflictVersion {
            PeaCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.branch")
                            .font(.system(size: 14, weight: .semibold))
                        Text("两边都改了")
                            .font(.system(size: 14, weight: .semibold))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(PeaTheme.warning)

                    Text("服务器上已经是第 \(version) 版，本机这份没能传上去。挑一边留下，另一边的改动会丢。")
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.muted)
                        .lineSpacing(3)

                    HStack(spacing: 14) {
                        Button("以服务器为准") { Task { await loadForRestore() } }
                        Button("以本机为准") { Task { await backupNow(force: true) } }
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .disabled(busy != nil)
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

                Toggle(isOn: $settings.autoPull) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("另一台改了就自动同步过来").font(.system(size: 13, weight: .medium))
                        Text("只在本机没有待上传改动时才拉，不会冲掉你刚记的账")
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
                Text("账本还是存在手机里，服务器只是多留一份。店里断网、主机没开机，照样能开单；等网络回来再补传。\n\n开着 App 时和服务器保持一条长连接，另一台设备一改，这边一秒内就知道。但 iOS 不允许后台保持连接，所以切到后台会断开，回到 App 时会自动补上。")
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
            settings.serverVersion = version
            SyncEngine.shared.resume()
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
