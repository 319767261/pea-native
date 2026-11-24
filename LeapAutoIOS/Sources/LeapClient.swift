import Foundation

/// 零跑云端接口客户端。签名规则逐条照搬 `LeapmotorApi.kt`：
/// 旧链路 MD5 截断 + 新网关 HMAC，任何一处顺序或大小写不对都会被判 401。
final class LeapClient {

    static let shared = LeapClient()

    private let appHost = "https://appuser.leapmotor.cn"
    private let globalHost = "https://app-gw-global-master.leapmotor.com"
    private let gatewayHost = "https://appgateway.leapmotor.com"

    private let appVersion = "1.23.00"
    private let subVersion = "3.24.5-1"

    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        config.httpAdditionalHeaders = ["Accept": "application/json"]
        session = URLSession(configuration: config)
    }

    // MARK: - 登录

    func sendSms(phone: String, deviceId: String) async throws {
        let cipher = try PeaCrypto.rsaEncryptPhone(phone)
        let headers = oldHeaders(deviceId: deviceId, token: nil)
        let json = try await request(
            "\(appHost)/app-user/applogin/compliance/sendmessagecode",
            method: "GET",
            headers: headers,
            query: ["phoneNo": cipher]
        )
        try check(json, fallback: "验证码发送失败")
    }

    /// 短信登录。`smDeviceId` 是数美指纹——iOS 没有对应 SDK，
    /// 这里按调用方给的字符串尝试，服务端不认会直接报风控失败。
    func login(phone: String, code: String, deviceId: String, smDeviceId: String) async throws -> (OldAuth, NewAuth) {
        let cipher = try PeaCrypto.rsaEncryptPhone(phone)
        let query = [
            "phoneNoCiphertext": cipher,
            "smsCode": code.trimmingCharacters(in: .whitespaces),
            "deviceID": deviceId,
            "smDeviceId": smDeviceId,
            "os": "android",
            "pageUrl": ""
        ]
        let json = try await request(
            "\(appHost)/app-user/applogin/check_login_with_phone",
            method: "POST",
            headers: oldHeaders(deviceId: deviceId, token: nil),
            query: query,
            emptyBody: true
        )
        try check(json, fallback: "登录失败")

        let vo = findObject(in: json) { $0["token"] != nil && $0["accountId"] != nil }
            ?? findObject(in: json) { $0["token"] != nil && $0["security"] != nil }
        guard let vo else { throw LeapError.api("登录响应里没有 token：\(preview(json))") }

        let accountId = (vo["accountId"] as? String) ?? (vo["identifier"] as? String) ?? phone
        let token = (vo["token"] as? String) ?? (vo["security"] as? String) ?? ""
        guard !token.isEmpty else { throw LeapError.auth("登录响应缺少 token") }
        let refresh = (vo["refreshToken"] as? String) ?? ""

        let old = OldAuth(token: token, refreshToken: refresh, accountId: accountId, phone: phone)
        let new = try await exchange(old: old, deviceId: deviceId)
        return (old, new)
    }

    /// 用已有的旧 token 换网关凭证（凭据导入也走这里）
    func exchange(old: OldAuth, deviceId: String) async throws -> NewAuth {
        let body: [String: Any] = [
            "identifier": old.accountId,
            "identifierType": "1",
            "security": old.token
        ]
        let signParams = [
            "identifier": old.accountId,
            "identifierType": "1",
            "security": old.token
        ]
        let headers = gatewayHeaders(
            deviceId: deviceId,
            new: nil,
            old: old,
            vin: "",
            carType: "",
            params: signParams,
            needLogin: false,
            signingKey: nil
        )
        let json = try await request(
            "\(globalHost)/base/base-user/account/v1/login",
            method: "POST",
            headers: headers,
            json: body
        )
        try check(json, fallback: "网关登录失败")
        return try parseNewAuth(json, fallbackAccount: old.accountId)
    }

    func refresh(new: NewAuth, old: OldAuth, deviceId: String) async throws -> NewAuth {
        guard !new.refreshToken.isEmpty else { throw LeapError.auth("缺少 refreshToken") }
        let params = ["refreshToken": new.refreshToken]
        let headers = gatewayHeaders(
            deviceId: deviceId,
            new: new,
            old: old,
            vin: "",
            carType: "",
            params: params,
            needLogin: true,
            signingKey: nil
        )
        let json = try await request(
            "\(globalHost)/base/base-user/token/v1/refresh",
            method: "POST",
            headers: headers,
            json: params
        )
        try check(json, fallback: "续期失败")
        return try parseNewAuth(json, fallbackAccount: new.accountId)
    }

    // MARK: - 车辆

    func vehicles(old: OldAuth, new: NewAuth, deviceId: String) async throws -> [Vehicle] {
        let json = try await request(
            "\(globalHost)/app/app-global-service/v1/vehicle/list",
            method: "GET",
            headers: gatewayHeaders(
                deviceId: deviceId, new: new, old: old,
                vin: "", carType: "", params: [:], needLogin: true, signingKey: nil
            )
        )
        try check(json, fallback: "车辆列表拉取失败")

        let objects = collectObjects(in: json) { ($0["vin"] as? String)?.count ?? 0 >= 8 }
        return objects.map { object in
            let vin = (object["vin"] as? String) ?? ""
            let carType = (object["carType"] as? String) ?? (object["cartype"] as? String) ?? ""
            let name = (object["vehicleName"] as? String)
                ?? (object["carName"] as? String)
                ?? (object["licensePlate"] as? String)
                ?? (object["nickName"] as? String)
                ?? ""
            let plate = (object["licensePlate"] as? String) ?? ""
            let isOwner = (object["isOwner"] as? Bool) ?? true
            let rightList = (object["rightList"] as? String) ?? ""
            let isReev = carType.localizedCaseInsensitiveContains("reev")
                || carType.contains("增程")
                || rightList.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.contains("380")
            return Vehicle(vin: vin, carType: carType, name: name, plate: plate, isOwner: isOwner, isRangeExtender: isReev)
        }
        .filter { !$0.vin.isEmpty }
    }

    func route(old: OldAuth, new: NewAuth, deviceId: String, vin: String) async throws -> RouteInfo {
        let params = ["vin": vin]
        let json = try await request(
            "\(globalHost)/app/app-global-service/v1/vehicle/getCarRoute",
            method: "GET",
            headers: gatewayHeaders(
                deviceId: deviceId, new: new, old: old,
                vin: vin, carType: "", params: params, needLogin: true, signingKey: nil
            ),
            query: params
        )
        guard let object = findObject(in: json, where: { $0["appRegion"] != nil }) else {
            throw LeapError.api("路由响应缺少 appRegion：\(preview(json))")
        }
        return RouteInfo(
            appRegion: (object["appRegion"] as? String) ?? globalHost,
            appCenter: (object["appCenter"] as? String) ?? globalHost
        )
    }

    func state(old: OldAuth, new: NewAuth, deviceId: String, vin: String, carType: String, region: String) async throws -> VehicleState {
        let params = ["vin": vin]
        let json = try await request(
            "\(region)/app/app-signal-service/signal/info/query",
            method: "POST",
            headers: gatewayHeaders(
                deviceId: deviceId, new: new, old: old,
                vin: vin, carType: carType, params: params, needLogin: true, signingKey: nil
            ),
            json: params
        )
        try check(json, fallback: "车况查询失败")
        guard let map = findSignalMap(in: json) else {
            throw LeapError.api("响应里没有 signalMap：\(preview(json))")
        }
        return SignalDecoder.decode(map)
    }

    // MARK: - 控车

    /// 返回 msgID，用它轮询执行结果
    @discardableResult
    func control(
        command: ControlCommand,
        pin: String,
        old: OldAuth,
        new: NewAuth,
        deviceId: String,
        vin: String,
        carType: String,
        region: String
    ) async throws -> String {
        let encryptedPin = try PeaCrypto.encryptOperationPassword(pin, token: new.accessToken)
        var params: [String: String] = [
            "cmdid": command.cmdid,
            "state": command.stateJSON,
            "carvin": vin,
            "oppwd": encryptedPin
        ]
        params = oldSignedParams(params, old: old, deviceId: deviceId)

        var headers = oldHeaders(deviceId: deviceId, token: old.token)
        headers.merge(
            gatewayHeaders(
                deviceId: deviceId, new: new, old: old,
                vin: vin, carType: carType, params: params, needLogin: true, signingKey: nil
            )
        ) { _, new in new }

        let json = try await request(
            "\(gatewayHost)/app/app-control-service/v3/api/appremotectl",
            method: "POST",
            headers: headers,
            form: params
        )
        try check(json, fallback: "控车指令发送失败")
        return extractMsgID(json)
    }

    func controlResult(
        msgID: String,
        old: OldAuth,
        new: NewAuth,
        deviceId: String,
        vin: String,
        carType: String
    ) async throws -> [String: Any] {
        let params = oldSignedParams(["msgID": msgID], old: old, deviceId: deviceId)
        var headers = oldHeaders(deviceId: deviceId, token: old.token)
        headers.merge(
            gatewayHeaders(
                deviceId: deviceId, new: new, old: old,
                vin: vin, carType: carType, params: params, needLogin: true, signingKey: nil
            )
        ) { _, new in new }

        return try await request(
            "\(gatewayHost)/app/app-control-service/v3/api/appremotectl/query",
            method: "GET",
            headers: headers,
            query: params
        )
    }

    // MARK: - 请求头

    private func oldHeaders(deviceId: String, token: String?) -> [String: String] {
        var headers: [String: String] = [
            "User-Agent": "okhttp/4.9.3",
            "APPPlatform": "Android",
            "APPVersion": appVersion,
            "APPImei": deviceId,
            "C-VERSIONS": "APP",
            "XFX-CDN-VRS": "v4"
        ]
        if let token, !token.isEmpty {
            headers["XFX-CDN-CROSS-NODE"] = token
        }
        return headers
    }

    /// 旧链路：参数按 key 排序拼值 → MD5 取 8..24 → 放进 signStr，并把 token 从参数里摘掉
    private func oldSignedParams(_ params: [String: String], old: OldAuth, deviceId: String) -> [String: String] {
        var map: [String: String] = [:]
        map["timespan"] = String(Int(Date().timeIntervalSince1970 * 1000))
        map["nonce"] = String(Int.random(in: 10_000...10_000_000))
        map["deviceID"] = deviceId
        map["token"] = old.token
        for (key, value) in params { map[key] = value }

        let base = map.keys.sorted().map { map[$0] ?? "" }.joined()
        let sign = PeaCrypto.md5Short(base)
        map.removeValue(forKey: "token")
        map["signStr"] = sign
        return map
    }

    /// 新网关：固定 8 个头 + 业务参数一起参与签名
    private func gatewayHeaders(
        deviceId: String,
        new: NewAuth?,
        old: OldAuth?,
        vin: String,
        carType: String,
        params: [String: String],
        needLogin: Bool,
        signingKey: Data?
    ) -> [String: String] {
        let nonce = String(Int.random(in: 10_000...10_000_000))
        let timestamp = String(Int(Date().timeIntervalSince1970 * 1000))

        var headers: [String: String] = [
            "source": "leapmotor",
            "channel": "1",
            "acceptLanguage": "zh-CN",
            "x-region": "CN",
            "x-api-signature-version": "2.0",
            "digest": "",
            "version": appVersion,
            "deviceType": "android",
            "nonce": nonce,
            "timestamp": timestamp,
            "deviceId": deviceId,
            "userId": new?.accountId ?? old?.accountId ?? "",
            "carvin": vin,
            "cartype": carType,
            "x-subversion": subVersion
        ]

        let signHeaders: [String: String] = [
            "acceptLanguage": "zh-CN",
            "channel": "1",
            "deviceId": deviceId,
            "deviceType": "android",
            "nonce": nonce,
            "source": "leapmotor",
            "timestamp": timestamp,
            "version": appVersion
        ]
        var merged = signHeaders
        for (key, value) in params { merged[key] = value }
        let signBase = merged.keys.sorted().map { merged[$0] ?? "" }.joined()

        if needLogin, let new {
            headers["token"] = new.accessToken
            headers["userId"] = new.accountId
            let key = signingKey ?? ((try? PeaCrypto.deriveSignKey(
                accessToken: new.accessToken, r2: new.r2, r3: new.r3
            )) ?? Data())
            headers["sign"] = PeaCrypto.hmacSHA256Hex(key: key, message: signBase)
        } else {
            headers["sign"] = PeaCrypto.sha256Hex(signBase)
        }
        return headers
    }

    // MARK: - HTTP

    private func request(
        _ urlString: String,
        method: String,
        headers: [String: String],
        query: [String: String]? = nil,
        form: [String: String]? = nil,
        json: [String: Any]? = nil,
        emptyBody: Bool = false
    ) async throws -> [String: Any] {
        guard var components = URLComponents(string: urlString) else {
            throw LeapError.network("地址不合法：\(urlString)")
        }
        if let query, !query.isEmpty {
            components.queryItems = query
                .sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else { throw LeapError.network("地址拼接失败") }

        var request = URLRequest(url: url)
        request.httpMethod = method
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }

        if let form {
            request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
            var body = URLComponents()
            body.queryItems = form
                .sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value) }
            request.httpBody = body.percentEncodedQuery?.data(using: .utf8)
        } else if let json {
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
        } else if emptyBody {
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data()
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw LeapError.network("没有收到 HTTP 响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw LeapError.api("HTTP \(http.statusCode)：\(text.prefix(200))")
        }

        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw LeapError.api("返回不是 JSON：\(text.prefix(200))")
        }
        return object
    }

    // MARK: - 解析

    private func check(_ json: [String: Any], fallback: String) throws {
        if let code = json["code"] {
            let value = String(describing: code)
            if value != "0" && value != "200" {
                let message = (json["message"] as? String) ?? (json["msg"] as? String) ?? fallback
                throw LeapError.api("\(message)（code \(value)）")
            }
        } else if let result = json["result"] {
            let value = String(describing: result)
            if value != "0" && value != "200" {
                let message = (json["message"] as? String) ?? (json["msg"] as? String) ?? fallback
                throw LeapError.api("\(message)（result \(value)）")
            }
        }
    }

    private func parseNewAuth(_ json: [String: Any], fallbackAccount: String) throws -> NewAuth {
        guard let data = findObject(in: json, where: { $0["accessToken"] != nil }) else {
            throw LeapError.api("网关响应缺少 accessToken：\(preview(json))")
        }
        let access = (data["accessToken"] as? String) ?? ""
        guard !access.isEmpty else { throw LeapError.auth("accessToken 为空") }
        let signParam = (data["signParam"] as? [String: Any]) ?? [:]
        return NewAuth(
            accessToken: access,
            refreshToken: (data["refreshToken"] as? String) ?? "",
            accountId: (data["accountId"] as? String) ?? fallbackAccount,
            r2: (signParam["r2"] as? String) ?? "",
            r3: (signParam["r3"] as? String) ?? "",
            expiresAt: (data["tokenExpireTime"] as? Double) ?? 0
        )
    }

    private func extractMsgID(_ json: [String: Any]) -> String {
        let object = findObject(in: json, where: { $0["msgID"] != nil || $0["msgId"] != nil })
        return (object?["msgID"] as? String) ?? (object?["msgId"] as? String) ?? ""
    }

    private func findSignalMap(in json: [String: Any]) -> [String: String]? {
        guard let object = findObject(in: json, where: { $0["signalMap"] != nil }),
              let map = object["signalMap"] as? [String: Any] else { return nil }
        var result: [String: String] = [:]
        for (key, value) in map {
            if let text = value as? String {
                result[key] = text
            } else if let number = value as? NSNumber {
                result[key] = number.stringValue
            }
        }
        return result
    }

    /// 递归找第一个满足条件的对象：接口返回经常多包一层 data
    private func findObject(in json: Any, where predicate: ([String: Any]) -> Bool) -> [String: Any]? {
        if let dict = json as? [String: Any] {
            if predicate(dict) { return dict }
            for value in dict.values {
                if let found = findObject(in: value, where: predicate) { return found }
            }
        } else if let array = json as? [Any] {
            for value in array {
                if let found = findObject(in: value, where: predicate) { return found }
            }
        }
        return nil
    }

    private func collectObjects(in json: Any, where predicate: ([String: Any]) -> Bool) -> [[String: Any]] {
        var result: [[String: Any]] = []
        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                if predicate(dict) { result.append(dict) }
                for value in dict.values { walk(value) }
            } else if let array = node as? [Any] {
                for value in array { walk(value) }
            }
        }
        walk(json)
        return result
    }

    private func preview(_ json: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: json),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return String(text.prefix(300))
    }
}
