import Foundation
import PeaCore

/// 备份上传的执行者。
///
/// 策略只有一条：**手机本地永远是权威**，服务器只负责留底和换机恢复。
/// 断网、主机没开机、地址填错，都只是「这次没备份上」，绝不影响开单和库存。
final class SyncEngine {

    static let shared = SyncEngine()

    enum Outcome {
        case ok(version: Int, unchanged: Bool)
        case failed(String)
    }

    private let settings = SyncSettings.shared
    private var pending: Task<Void, Never>?

    /// 数据变了。4 秒内的连续改动只发一次：改件数、改价格往往连着点好几下，
    /// 每下都传一遍既费电也没意义。
    func scheduleUpload(_ data: Data) {
        guard settings.autoBackup, settings.isConfigured else { return }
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
        let data = try await SyncClient.download(base: base, token: settings.token)
        return (data, meta)
    }

    private func record(_ text: String) async {
        await MainActor.run { settings.noteFailure(text) }
    }
}
