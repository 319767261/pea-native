import Foundation
import SwiftUI

/// 会话与业务状态。凭据存在 UserDefaults（侧载包没有 Keychain 共享权限时会失败，
/// 这里不做 Keychain 兜底，退出登录即可清干净）。
@MainActor
final class LeapStore: ObservableObject {

    @Published private(set) var phase: LoginPhase = .checking
    @Published private(set) var vehicles: [Vehicle] = []
    @Published private(set) var state: VehicleState?
    @Published private(set) var busy = false
    @Published var toast: String?
    @Published var errorText: String?
    /// 短信登录被判风控时置真，登录页据此把导入入口提到显眼位置。
    @Published var needsImport = false

    @Published private(set) var deviceId: String
    @Published private(set) var selectedVin: String
    @Published private(set) var pin: String

    private var oldAuth: OldAuth?
    private var newAuth: NewAuth?
    private var route: RouteInfo?

    private let defaults = UserDefaults.standard
    private let client = LeapClient.shared

    private enum Key {
        static let deviceId = "leap.deviceId"
        static let oldAuth = "leap.oldAuth"
        static let newAuth = "leap.newAuth"
        static let vin = "leap.vin"
        static let pin = "leap.pin"
    }

    init() {
        if let saved = defaults.string(forKey: Key.deviceId), saved.count >= 8 {
            deviceId = saved
        } else {
            let fresh = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            deviceId = fresh
            defaults.set(fresh, forKey: Key.deviceId)
        }
        selectedVin = defaults.string(forKey: Key.vin) ?? ""
        pin = defaults.string(forKey: Key.pin) ?? ""
        oldAuth = Self.decode(OldAuth.self, from: defaults.data(forKey: Key.oldAuth))
        newAuth = Self.decode(NewAuth.self, from: defaults.data(forKey: Key.newAuth))
    }

    // MARK: - 启动

    func bootstrap() async {
        guard oldAuth != nil, newAuth != nil else {
            phase = .loggedOut
            return
        }
        do {
            try await ensureToken()
            try await loadVehicles()
            phase = .loggedIn
            await refreshState()
        } catch {
            // 凭据失效时保留本地数据但停在登录页，用户可重新登录或重新导入
            errorText = error.localizedDescription
            if oldAuth == nil || newAuth == nil {
                phase = .loggedOut
            } else {
                phase = .loggedIn
            }
        }
    }

    // MARK: - 登录

    func sendSms(phone: String) async {
        busy = true
        errorText = nil
        defer { busy = false }
        do {
            try await client.sendSms(phone: phone, deviceId: deviceId)
            toast = "验证码已发送"
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// - Parameter smDeviceId: 数美指纹。iOS 生成不了，默认拿本机 deviceId 顶一下，
    ///   失败就说明服务端在卡这一项。
    func login(phone: String, code: String, smDeviceId: String?) async {
        busy = true
        errorText = nil
        defer { busy = false }
        do {
            let fallback = (smDeviceId?.trimmingCharacters(in: .whitespaces).isEmpty == false)
                ? smDeviceId!
                : deviceId
            let result = try await client.login(
                phone: phone, code: code, deviceId: deviceId, smDeviceId: fallback
            )
            oldAuth = result.0
            newAuth = result.1
            persistAuth()
            try await loadVehicles()
            phase = .loggedIn
            toast = "登录成功"
            await refreshState()
        } catch {
            let text = error.localizedDescription
            if text.contains("100132") || text.contains("风控") || text.contains("临时管控") {
                errorText = "服务端判定设备指纹不可信（code 100132），已进入临时管控。iOS 上没有数美 SDK，短信登录在 iPhone 上过不了这一关，换参数、重试、等时间都没用。请用下面的「导入登录态」把一次真实登录搬过来。"
                needsImport = true
            } else {
                errorText = text
            }
        }
    }

    /// 粘贴凭据导入：适合登录被风控拦下时手动接管。
    /// 需要和原设备一致的 deviceId，否则 token 里绑定的设备对不上。
    func importCredentials(raw: String, deviceId inputDeviceId: String, phone: String) async {
        busy = true
        errorText = nil
        defer { busy = false }
        do {
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw LeapError.api("导入内容不能为空") }

            let parsed = try parseAuthText(text)
            let typed = inputDeviceId.trimmingCharacters(in: .whitespaces).lowercased()
            let detected = Self.extractDeviceId(from: text) ?? deviceId
            let useDevice = typed.count >= 8 ? typed : detected
            if useDevice.count >= 8 { deviceId = useDevice; defaults.set(useDevice, forKey: Key.deviceId) }

            let old = OldAuth(
                token: parsed.token,
                refreshToken: parsed.refreshToken,
                accountId: parsed.accountId.isEmpty ? phone : parsed.accountId,
                phone: phone
            )
            let fresh = try await client.exchange(old: old, deviceId: deviceId)
            oldAuth = old
            newAuth = fresh
            persistAuth()
            try await loadVehicles()
            phase = .loggedIn
            toast = "凭据已导入"
            await refreshState()
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func parseAuthText(_ text: String) throws -> (accountId: String, token: String, refreshToken: String) {
        if let data = text.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let found = findAuth(in: json) { return found }
        }

        // 抓包原文（请求行 + 请求头 + query + 响应体混在一起）也能认
        let account = Self.firstMatch(#""(?:accountId|identifier)"\s*:\s*"([^"]+)""#, text)
            ?? Self.firstMatch(#"[?&]accountId=([A-Za-z0-9]+)"#, text)
            ?? ""
        let refresh = Self.firstMatch(#""refreshToken"\s*:\s*"([^"]+)""#, text)
            ?? Self.firstMatch(#"[?&]refreshToken=([A-Za-z0-9]+)"#, text)
            ?? ""
        if let token = Self.firstMatch(#""token"\s*:\s*"([^"]+)""#, text)
            ?? Self.firstMatch(#""security"\s*:\s*"([^"]+)""#, text)
            ?? Self.firstMatch(#"[?&]token=([A-Za-z0-9]+)"#, text) {
            return (account, token, refresh)
        }
        if let access = Self.firstMatch(#""accessToken"\s*:\s*"([^"]+)""#, text) {
            throw LeapError.api("这段只有网关 accessToken（JWT），还缺 check_login_with_phone 响应里的旧 token。请把登录的两个请求响应都复制进来。")
        }

        // 纯 token / accountId,token / accountId token 这几种简写
        let parts = text
            .split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == " " || $0 == "\t" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if parts.count == 1, parts[0].count >= 16 {
            return ("", parts[0], "")
        }
        if (2...3).contains(parts.count) {
            return (parts[0], parts[1], parts.count > 2 ? parts[2] : "")
        }
        throw LeapError.api("没法从这段内容里认出 token，请粘贴登录接口的响应（含 token / accountId）")
    }

    /// 从抓包文本里捞设备 ID：query 里的 deviceID，或请求头的 APPImei。
    /// 官方 App 的 deviceID 不一定是 32 位 hex，所以只要求 8 位以上、无分隔符。
    static func extractDeviceId(from text: String) -> String? {
        guard let value = firstMatch(#"(?:[?&]deviceID=|APPImei:\s*|"deviceID"\s*:\s*")([0-9a-zA-Z\-]{8,64})"#, text) else {
            return nil
        }
        return value.lowercased()
    }

    private static func firstMatch(_ pattern: String, _ text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges > 1,
              let captured = Range(match.range(at: 1), in: text) else {
            return nil
        }
        let value = String(text[captured]).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private func findAuth(in json: Any) -> (String, String, String)? {
        if let dict = json as? [String: Any] {
            let token = (dict["token"] as? String) ?? (dict["security"] as? String)
            if let token, !token.isEmpty {
                let account = (dict["accountId"] as? String) ?? (dict["identifier"] as? String) ?? ""
                let refresh = (dict["refreshToken"] as? String) ?? ""
                return (account, token, refresh)
            }
            for value in dict.values {
                if let found = findAuth(in: value) { return found }
            }
        } else if let array = json as? [Any] {
            for value in array {
                if let found = findAuth(in: value) { return found }
            }
        }
        return nil
    }

    func logout() {
        oldAuth = nil
        newAuth = nil
        route = nil
        vehicles = []
        state = nil
        pin = ""
        selectedVin = ""
        defaults.removeObject(forKey: Key.oldAuth)
        defaults.removeObject(forKey: Key.newAuth)
        defaults.removeObject(forKey: Key.vin)
        defaults.removeObject(forKey: Key.pin)
        phase = .loggedOut
    }

    // MARK: - 数据

    func setPin(_ value: String) {
        pin = String(value.filter { $0.isNumber }.prefix(4))
        defaults.set(pin, forKey: Key.pin)
    }

    func select(vehicle: Vehicle) {
        selectedVin = vehicle.vin
        defaults.set(vehicle.vin, forKey: Key.vin)
        state = nil
        route = nil
        Task { await refreshState() }
    }

    var currentVehicle: Vehicle? {
        vehicles.first { $0.vin == selectedVin } ?? vehicles.first
    }

    private func loadVehicles() async throws {
        guard let oldAuth, let newAuth else { throw LeapError.auth("未登录") }
        let list = try await client.vehicles(old: oldAuth, new: newAuth, deviceId: deviceId)
        vehicles = list
        if selectedVin.isEmpty || !list.contains(where: { $0.vin == selectedVin }) {
            selectedVin = list.first?.vin ?? ""
            defaults.set(selectedVin, forKey: Key.vin)
        }
    }

    func refreshState() async {
        guard let oldAuth, let newAuth, let vehicle = currentVehicle else { return }
        busy = true
        defer { busy = false }
        do {
            try await ensureToken()
            guard let oldAuth = self.oldAuth, let newAuth = self.newAuth else { return }
            if route == nil || route?.appRegion.isEmpty == true {
                route = try await client.route(
                    old: oldAuth, new: newAuth, deviceId: deviceId, vin: vehicle.vin
                )
            }
            let region = route?.appRegion ?? "https://app-gw-global-master.leapmotor.com"
            state = try await client.state(
                old: oldAuth, new: newAuth, deviceId: deviceId,
                vin: vehicle.vin, carType: vehicle.carType, region: region
            )
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    // MARK: - 控车

    @discardableResult
    func send(_ command: ControlCommand) async -> Bool {
        guard let oldAuth, let newAuth, let vehicle = currentVehicle else { return false }
        guard pin.count == 4 else {
            errorText = "请先设置 4 位控车密码（与零跑 App 里的操作密码一致）"
            return false
        }
        busy = true
        defer { busy = false }
        do {
            try await ensureToken()
            guard let oldAuth = self.oldAuth, let newAuth = self.newAuth else { return false }
            let region = route?.appRegion ?? "https://app-gw-global-master.leapmotor.com"
            let msgID = try await client.control(
                command: command, pin: pin, old: oldAuth, new: newAuth,
                deviceId: deviceId, vin: vehicle.vin, carType: vehicle.carType, region: region
            )
            toast = command.title
            errorText = nil

            // 等两秒再刷一次车况，让界面反映执行结果
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await refreshState()
            _ = msgID
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    // MARK: - 续期

    private func ensureToken() async throws {
        guard let newAuth, let oldAuth else { throw LeapError.auth("未登录") }
        let soon = Date().addingTimeInterval(300)
        let expiring = newAuth.expiresAt > 0
            ? Date(timeIntervalSince1970: newAuth.expiresAt / 1000) < soon
            : (PeaCrypto.jwtExpiry(newAuth.accessToken).map { $0 < soon } ?? false)
        guard expiring else { return }

        do {
            let fresh = try await client.refresh(new: newAuth, old: oldAuth, deviceId: deviceId)
            self.newAuth = fresh
            persistAuth()
        } catch {
            let refreshedOld = try await client.exchange(old: oldAuth, deviceId: deviceId)
            self.newAuth = refreshedOld
            persistAuth()
        }
    }

    private func persistAuth() {
        if let oldAuth { defaults.set(Self.encode(oldAuth), forKey: Key.oldAuth) }
        if let newAuth { defaults.set(Self.encode(newAuth), forKey: Key.newAuth) }
    }

    private static func encode<T: Encodable>(_ value: T) -> Data? {
        try? JSONEncoder().encode(value)
    }

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data?) -> T? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
