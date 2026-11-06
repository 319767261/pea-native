import Foundation
import UIKit

/// 服务器上的编辑锁。`held` 为真表示某台设备正在开单/改单。
struct LockState: Codable, Sendable, Equatable {
    var held: Bool = false
    var device: String?
    var since: String?
    var expiresIn: Int?

    var otherDevice: String? { held ? device : nil }
}

/// 长连接推下来的一条状态。版本或锁只变一样也会推。
struct SyncEvent: Decodable, Sendable {
    var version: Int?
    var lock: LockState?
}

/// 服务器返回的元信息。服务器只存一份账本原件加历史快照，
/// 这里拿到的就是「当前是第几版、什么时候传的、多大」。
struct SyncMeta: Decodable, Sendable {
    var version: Int?
    var updatedAt: String?
    var size: Int?
    var device: String?
    var lock: LockState?
}

private struct LockReply: Decodable, Sendable {
    var ok: Bool?
    var lock: LockState?
}

enum SyncFailure: LocalizedError {
    case notConfigured
    case badAddress
    case unauthorized
    case conflict(serverVersion: Int)
    case emptyServer
    case locked(by: String?)
    case http(Int)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "还没填服务器地址或令牌"
        case .badAddress: return "地址不对，应该像 192.168.1.10:8848"
        case .unauthorized: return "令牌不对，去服务器上核对一下"
        case .conflict(let version): return "服务器上已经到第 \(version) 版，本机这份更旧"
        case .emptyServer: return "服务器上还没有备份"
        case .locked(let who): return who.map { "\($0) 正在开单" } ?? "另一台设备正在开单"
        case .http(let code): return "服务器返回 \(code)"
        case .network(let detail): return detail
        }
    }
}

/// 和豌豆同步服务（pea_server.py）说话的唯一出口。
/// 协议：GET 元信息 / GET 账本 / PUT 账本 / GET 长连接 / POST 锁，鉴权走 Bearer 令牌。
enum SyncClient {

    static let timeout: TimeInterval = 12
    /// 长连接的空闲超时。服务器每 20 秒发一次心跳，这里给足余量。
    static let liveTimeout: TimeInterval = 120

    /// 设备名只用于服务器上显示「谁传的」。中文设备名塞进 HTTP 头会出问题，退化成机型。
    static var deviceLabel: String {
        let name = UIDevice.current.name
        return name.allSatisfy(\.isASCII) ? name : UIDevice.current.model
    }

    // MARK: 对外

    /// 一次性确认「连得上 + 令牌对」：meta 接口需要鉴权，问它就够了
    static func probe(base: URL, token: String) async throws -> SyncMeta {
        let request = makeRequest(base.appendingPathComponent("api/ledger/meta"), token: token)
        let (code, data) = try await perform(request)
        try check(code: code, data: data)
        return (try? decodeMeta(data)) ?? SyncMeta()
    }

    static func upload(
        _ body: Data,
        base: URL,
        token: String,
        baseVersion: Int?,
        device: String
    ) async throws -> (version: Int, unchanged: Bool) {
        var request = makeRequest(base.appendingPathComponent("api/ledger"), token: token, method: "PUT")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(device, forHTTPHeaderField: "X-Pea-Device")
        // 带上「我是从第 N 版开始改的」，服务器就能发现别的设备抢先传过
        if let baseVersion { request.setValue(String(baseVersion), forHTTPHeaderField: "X-Pea-Base") }
        request.httpBody = body

        let (code, data) = try await perform(request)
        if code == 409 {
            throw SyncFailure.conflict(serverVersion: (try? decodeMeta(data))?.version ?? 0)
        }
        try check(code: code, data: data)
        let meta = try? decodeMeta(data)
        let unchanged = (try? JSONDecoder().decode([String: Bool].self, from: data))?["unchanged"] ?? false
        return (meta?.version ?? 0, unchanged)
    }

    /// 拉取整份账本。服务器在 X-Pea-Version 里回了版本号，
    /// 一次往返同时拿到内容和「这是第几版」，省掉「先问 meta 再下载」那个窗口。
    static func download(base: URL, token: String) async throws -> (data: Data, version: Int) {
        let request = makeRequest(base.appendingPathComponent("api/ledger"), token: token)
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let http = response as? HTTPURLResponse
            let code = http?.statusCode ?? 0
            if code == 404 { throw SyncFailure.emptyServer }
            try check(code: code, data: data)
            let version = Int(http?.value(forHTTPHeaderField: "X-Pea-Version") ?? "") ?? 0
            return (data, version)
        } catch let error as URLError {
            throw SyncFailure.network(friendly(error))
        } catch let failure as SyncFailure {
            throw failure
        } catch {
            throw SyncFailure.network(error.localizedDescription)
        }
    }

    // MARK: 实时

    /// 挂在服务器的长连接上。服务器状态一变就推一条，没变化时每 20 秒一个心跳注释行。
    /// 返回的流结束（没有 throw）说明连接被服务器正常关掉了，调用方应该重连。
    static func stream(base: URL, token: String) -> AsyncThrowingStream<SyncEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = makeRequest(base.appendingPathComponent("api/events"), token: token)
                    request.timeoutInterval = liveTimeout
                    // 长连接不要走缓存，也不要让系统等整包
                    request.cachePolicy = .reloadIgnoringLocalCacheData
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if code != 200 {
                        throw code == 401 ? SyncFailure.unauthorized : SyncFailure.http(code)
                    }
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let raw = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                        guard !raw.isEmpty, let data = raw.data(using: .utf8) else { continue }
                        if let event = try? JSONDecoder().decode(SyncEvent.self, from: data) {
                            continuation.yield(event)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: 编辑锁

    /// 申请或续租。同一把 clientToken 再来一次就是续租，不会把自己挡在门外。
    static func acquireLock(
        base: URL,
        token: String,
        clientToken: String,
        device: String
    ) async throws -> (granted: Bool, lock: LockState?) {
        var request = makeRequest(base.appendingPathComponent("api/lock"), token: token, method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["token": clientToken, "device": device])
        let (code, data) = try await perform(request)
        let reply = try? JSONDecoder().decode(LockReply.self, from: data)
        if code == 423 { return (false, reply?.lock) }
        try check(code: code, data: data)
        return (reply?.ok ?? false, reply?.lock)
    }

    static func releaseLock(base: URL, token: String, clientToken: String) async {
        var request = makeRequest(base.appendingPathComponent("api/lock"), token: token, method: "DELETE")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(["token": clientToken])
        _ = try? await perform(request)
    }

    // MARK: 内部

    private static func makeRequest(_ url: URL, token: String, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private static func perform(_ request: URLRequest) async throws -> (Int, Data) {
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
        } catch let error as URLError {
            throw SyncFailure.network(friendly(error))
        } catch {
            throw SyncFailure.network(error.localizedDescription)
        }
    }

    private static func check(code: Int, data: Data) throws {
        switch code {
        case 200...299:
            return
        case 401:
            throw SyncFailure.unauthorized
        case 404:
            throw SyncFailure.emptyServer
        case 409:
            throw SyncFailure.conflict(serverVersion: (try? decodeMeta(data))?.version ?? 0)
        case 423:
            throw SyncFailure.locked(by: (try? JSONDecoder().decode(LockReply.self, from: data))?.lock?.device)
        default:
            throw SyncFailure.http(code)
        }
    }

    private static func decodeMeta(_ data: Data) throws -> SyncMeta {
        try JSONDecoder().decode(SyncMeta.self, from: data)
    }

    /// 系统给的错误码翻成人话，用户看到「-1004」只会更懵
    private static func friendly(_ error: URLError) -> String {
        switch error.code {
        case .cannotConnectToHost, .cannotFindHost:
            return "连不上这台机器：确认地址和端口，手机要和它连同一个 WiFi"
        case .timedOut:
            return "等太久没回应：机器是不是关机了，或者不在同一个网络"
        case .notConnectedToInternet:
            return "手机没有联网"
        case .networkConnectionLost:
            return "连接断了，再试一次"
        case .appTransportSecurityRequiresSecureConnection:
            return "系统拦下了 http 连接"
        default:
            return "网络错误：\(error.localizedDescription)"
        }
    }
}
