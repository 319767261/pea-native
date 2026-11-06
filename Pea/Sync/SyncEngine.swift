import Foundation
import PeaCore

/// 同步执行者。
///
/// 三条原则，按重要性排：
///
///  1. **手机是主力。** 断网、主机没开机、地址填错，都只是「这次没同步上」，
///     绝不影响开单和库存。
///  2. **本机有没传上去的改动时，绝不自动拉取。** 否则另一台设备一动，
///     这边刚记的账就被冲掉了。宁可先让上传去撞 409，也不能悄悄覆盖。
///  3. **拉取只在「本机干净」时发生**，也就是所有改动都已经在服务器上了。
final class SyncEngine {

    static let shared = SyncEngine()

    enum Outcome {
        case ok(version: Int, unchanged: Bool)
        case failed(String)
    }

    private let settings = SyncSettings.shared
    private var pending: Task<Void, Never>?
    private var watcher: Task<Void, Never>?
    private var lockBeat: Task<Void, Never>?
    private var pulling = false

    /// App 启动时注入：拿到远端账本后怎么落到 AppStore。
    /// 用闭包而不是直接引用 AppStore，是为了让这个文件不依赖界面层。
    var onRemoteLedger: (@MainActor (Ledger, Int) -> Void)?

    // MARK: - 上传

    /// 数据变了。4 秒内的连续改动只发一次：改件数、改价格往往连着点好几下，
    /// 每下都传一遍既费电也没意义。
    func scheduleUpload(_ data: Data) {
        guard settings.autoBackup, settings.isConfigured else { return }
        markLocalChanges(true)
        pending?.cancel()
        pending = Task { [data] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            _ = await self.upload(data, force: false)
        }
    }

    /// - Parameter force: 无视版本冲突，直接用本机覆盖服务器
    @discardableResult
    func upload(_ data: Data, force: Bool) async -> Outcome {
        guard let base = settings.endpoint, !settings.token.isEmpty else {
            await record("还没填服务器地址或令牌")
            return .failed("还没填服务器地址或令牌")
        }

        // 第一次传（或刚恢复过）不带基准，服务器当作首次写入
        let baseVersion = force ? nil : (settings.syncedVersion > 0 ? settings.syncedVersion : nil)
        do {
            let result = try await SyncClient.upload(
                data,
                base: base,
                token: settings.token,
                baseVersion: baseVersion,
                device: SyncClient.deviceLabel
            )
            await MainActor.run { settings.noteSynced(version: result.version) }
            return .ok(version: result.version, unchanged: result.unchanged)
        } catch SyncFailure.conflict(let serverVersion) {
            // 另一台设备在中间传过。这里不自动合并，把版本号摆到界面上让人自己选，
            // 因为「哪边是对的」只有店里的人知道。
            let text = "另一台设备刚改过（第 \(serverVersion) 版），本机这份没传上去"
            await MainActor.run {
                settings.conflictVersion = serverVersion
                settings.serverVersion = serverVersion
                settings.noteFailure(text)
                settings.hasLocalChanges = true
            }
            return .failed(text)
        } catch {
            let text = error.localizedDescription
            await record(text)
            return .failed(text)
        }
    }

    /// 取服务器上的账本：先读元信息（顺便验证令牌），再下载正文
    func fetchLedger() async throws -> (data: Data, meta: SyncMeta) {
        guard let base = settings.endpoint, !settings.token.isEmpty else {
            throw SyncFailure.notConfigured
        }
        let meta = try await SyncClient.probe(base: base, token: settings.token)
        let (data, _) = try await SyncClient.download(base: base, token: settings.token)
        return (data, meta)
    }

    // MARK: - 实时

    /// 挂上长连接。断线自动重连，退避从 1 秒涨到 10 秒封顶。
    func startWatching() {
        guard settings.isConfigured else { return }
        stopWatching()
        watcher = Task {
            var backoff: UInt64 = 1
            while !Task.isCancelled {
                guard let base = settings.endpoint, !settings.token.isEmpty else { break }
                do {
                    for try await event in SyncClient.stream(base: base, token: settings.token) {
                        backoff = 1
                        await self.handle(event)
                    }
                } catch {
                    // 连接被拒、超时、网络断了，都落到这里。静默重试，
                    // 界面上只体现为「实时」那个小点变灰，不打扰人。
                    await MainActor.run { SyncSettings.shared.live = false }
                }
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: backoff * 1_000_000_000)
                backoff = min(backoff * 2, 10)
            }
            await MainActor.run { SyncSettings.shared.live = false }
        }
    }

    func stopWatching() {
        watcher?.cancel()
        watcher = nil
        Task { @MainActor in SyncSettings.shared.live = false }
    }

    /// 前台恢复：重连，并立刻补一次状态，免得错过在后台期间的变化
    func resume() {
        guard settings.isConfigured else { return }
        startWatching()
        Task { await self.refreshState() }
    }

    func pause() {
        stopWatching()
    }

    /// 主动问一次服务器的最新状态。后台切回来、刚配好地址时用。
    func refreshState() async {
        guard let base = settings.endpoint, !settings.token.isEmpty else { return }
        do {
            let meta = try await SyncClient.probe(base: base, token: settings.token)
            let version = meta.version ?? 0
            await MainActor.run {
                settings.serverVersion = version
                settings.remoteLock = meta.lock
                settings.lastError = nil
            }
            if await shouldPull(remote: version) {
                await pull()
            }
        } catch {
            // 探测失败不改 lastError：这只是后台心跳，不该把界面标红
        }
    }

    // MARK: - 拉取

    /// 把服务器上的账本拉到本机。调用前必须确认本机没有未上传的改动。
    func pull() async {
        guard !pulling else { return }
        pulling = true
        defer { pulling = false }

        guard let base = settings.endpoint, !settings.token.isEmpty else { return }
        do {
            let (data, version) = try await SyncClient.download(base: base, token: settings.token)
            let ledger = try BackupCodec.decode(data)
            await MainActor.run {
                self.onRemoteLedger?(ledger, version)
            }
        } catch {
            await record("拉取失败：\(error.localizedDescription)")
        }
    }

    // MARK: - 编辑锁

    /// 开单页进来时占锁。占不到不算失败——网络不通也该能开单，
    /// 真撞上了还有 409 兜底。
    @discardableResult
    func claimLock() async -> Bool {
        guard settings.isConfigured, let base = settings.endpoint else { return true }
        do {
            let result = try await SyncClient.acquireLock(
                base: base,
                token: settings.token,
                clientToken: settings.clientToken,
                device: SyncClient.deviceLabel
            )
            await MainActor.run {
                settings.remoteLock = result.lock
            }
            if result.granted { startLockBeat() }
            return result.granted
        } catch {
            return true     // 连不上就别拦人，本机照样能开单
        }
    }

    func releaseLock() {
        lockBeat?.cancel()
        lockBeat = nil
        guard settings.isConfigured, let base = settings.endpoint else { return }
        let token = settings.token
        let client = settings.clientToken
        Task {
            await SyncClient.releaseLock(base: base, token: token, clientToken: client)
            // 释放后顺手把状态同步一下，别的设备能立刻看到「没人占了」
            await self.refreshState()
        }
    }

    /// 锁 90 秒不用就作废，所以开着单页要定期续租，否则记到一半锁就飘走了
    private func startLockBeat() {
        lockBeat?.cancel()
        lockBeat = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 40_000_000_000)
                if Task.isCancelled { return }
                let current = SyncSettings.shared
                guard current.isConfigured, let base = current.endpoint else { return }
                _ = try? await SyncClient.acquireLock(
                    base: base,
                    token: current.token,
                    clientToken: current.clientToken,
                    device: SyncClient.deviceLabel
                )
            }
        }
    }

    // MARK: - 内部

    private func handle(_ event: SyncEvent) async {
        await MainActor.run {
            let s = SyncSettings.shared
            s.live = true
            if let version = event.version { s.serverVersion = version }
            if let lock = event.lock { s.remoteLock = lock }
        }
        guard let version = event.version else { return }
        if await shouldPull(remote: version) {
            await pull()
        }
    }

    /// 该不该拉：本机干净、允许自动拉、服务器确实更新了
    private func shouldPull(remote: Int) async -> Bool {
        await MainActor.run {
            let s = SyncSettings.shared
            return s.autoPull && !s.hasLocalChanges && remote > s.syncedVersion
        }
    }

    private func markLocalChanges(_ flag: Bool) {
        Task { @MainActor in SyncSettings.shared.hasLocalChanges = flag }
    }

    private func record(_ text: String) async {
        await MainActor.run { settings.noteFailure(text) }
    }
}
