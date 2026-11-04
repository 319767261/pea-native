import Foundation
import UIKit

/// 服务器返回的元信息。服务器只存一份账本原件加历史快照，
/// 这里拿到的就是「当前是第几版、什么时候传的、多大」。
struct SyncMeta: Decodable, Sendable {
    var version: Int?
    var updatedAt: String?
    var size: Int?
    var device: String?
}

enum SyncFailure: LocalizedError {
    case notConfigured
    case badAddress
    case unauthorized
    case conflict(serverVersion: Int)
    case emptyServer
    case http(Int)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "还没填服务器地址或令牌"
        case .badAddress: return "地址不对，应该像 192.168.1.10:8848"
        case .unauthorized: return "令牌不对，去服务器上核对一下"
        case .conflict(let version): return "服务器上已经到第 \(version) 版，本机这份更旧"
        case .emptyServer: return "服务器上还没有备份"
        case .http(let code): return "服务器返回 \(code)"
        case .network(let detail): return detail
        }
    }
}

/// 和豌豆同步服务（pea_server.py）说话的唯一出口。
/// 协议很简单：GET 元信息 / GET 账本 / PUT 账本，鉴权走 Bearer 令牌。
enum SyncClient {

    static let timeout: TimeInterval = 12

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

    static func download(base: URL, token: String) async throws -> Data {
        let request = makeRequest(base.appendingPathComponent("api/ledger"), token: token)
        let (code, data) = try await perform(request)
        if code == 404 { throw SyncFailure.emptyServer }
        try check(code: code, data: data)
        return data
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
