import Foundation
import Security
import CommonCrypto

/// 协议里用到的几种加密，全部照搬 Android 版 `Crypto.kt` 的实现，
/// 差一个字节服务端就会判签名错误。
enum PeaCrypto {

    // MARK: - 摘要

    static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", Int($0)) }.joined()
    }

    static func md5Hex(_ input: String) -> String {
        let data = Array(input.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
        CC_MD5(data, CC_LONG(data.count), &digest)
        return hex(digest)
    }

    /// 旧链路签名用：MD5 十六进制里取第 8..24 位
    static func md5Short(_ input: String) -> String {
        let full = md5Hex(input)
        guard full.count >= 24 else { return full }
        let start = full.index(full.startIndex, offsetBy: 8)
        let end = full.index(full.startIndex, offsetBy: 24)
        return String(full[start..<end])
    }

    static func sha256Hex(_ input: String) -> String {
        let data = Array(input.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        CC_SHA256(data, CC_LONG(data.count), &digest)
        return hex(digest)
    }

    static func hmacSHA256Hex(key: Data, message: String) -> String {
        let msg = Array(message.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        key.withUnsafeBytes { keyPtr in
            CCHmac(
                CCHmacAlgorithm(kCCHmacAlgSHA256),
                keyPtr.baseAddress, key.count,
                msg, msg.count,
                &digest
            )
        }
        return hex(digest)
    }

    // MARK: - 手机号 RSA

    /// 零跑 App 的 RSA 公钥（X.509 SubjectPublicKeyInfo，Base64）
    static let rsaPublicKeyBase64 = """
    MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQDHUIQKhkwNqJFTZPe98mC1lmpbY9r/+7PEWZg8ebqYXT3sumKRaQ0zcoTx42x0iybmCRXy4CcZrgGAbwKzwqwNw0rFquJ6c7mgQA6k3lZU3p96qBlzK7DSkoFR6mO9pjcd2hlJ8wH+IwI5b8IWWZhwVN/4cM7npG0S0zeRn3soEwIDAQAB
    """

    /// RSA/ECB/PKCS1 加密手机号，输出 URL-Safe Base64 并去掉 `=`
    static func rsaEncryptPhone(_ phone: String) throws -> String {
        let cleaned = rsaPublicKeyBase64.replacingOccurrences(of: "\n", with: "")
        guard let spki = Data(base64Encoded: cleaned),
              let pkcs1 = pkcs1PublicKey(fromSPKI: spki) else {
            throw LeapError.crypto("公钥解析失败")
        }

        let attrs: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(pkcs1 as CFData, attrs as CFDictionary, &error) else {
            throw LeapError.crypto("公钥不可用：\(error?.takeRetainedValue().localizedDescription ?? "unknown")")
        }

        guard let encryptedRef = SecKeyCreateEncryptedData(
            key,
            .rsaEncryptionPKCS1,
            Data(phone.utf8) as CFData,
            &error
        ) else {
            throw LeapError.crypto("加密失败：\(error?.takeRetainedValue().localizedDescription ?? "unknown")")
        }

        return (encryptedRef as Data).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .trimmingCharacters(in: CharacterSet(charactersIn: "="))
    }

    /// 从 SubjectPublicKeyInfo 里剥出 PKCS#1 RSAPublicKey（iOS 的 SecKey 只认后者）
    static func pkcs1PublicKey(fromSPKI data: Data) -> Data? {
        let bytes = [UInt8](data)
        var index = 0

        func readLength() -> Int? {
            guard index < bytes.count else { return nil }
            var length = Int(bytes[index]); index += 1
            if length & 0x80 != 0 {
                let count = length & 0x7F
                guard count > 0, count <= 4, index + count <= bytes.count else { return nil }
                length = 0
                for _ in 0..<count {
                    length = (length << 8) | Int(bytes[index]); index += 1
                }
            }
            return length
        }

        guard index < bytes.count, bytes[index] == 0x30 else { return nil }
        index += 1
        guard let outerLength = readLength(), index + outerLength <= bytes.count else { return nil }
        let end = index + outerLength

        // 第一个子项是算法标识 SEQUENCE，跳过
        guard index < end, bytes[index] == 0x30 else { return nil }
        index += 1
        guard let algLength = readLength(), index + algLength <= end else { return nil }
        index += algLength

        // 第二个子项是 BIT STRING，内容开头有一个 unused-bits 字节
        guard index < end, bytes[index] == 0x03 else { return nil }
        index += 1
        guard let bitLength = readLength(),
              bitLength > 1,
              index + bitLength <= end,
              bytes[index] == 0x00 else { return nil }
        index += 1
        return Data(bytes[index..<(index + bitLength - 1)])
    }

    // MARK: - 控车密码 AES-128-CBC

    /// 4 位操作密码加密。key/iv 由 token 前两段 md5Short 的 UTF-8 字节充当。
    static func encryptOperationPassword(_ password: String, token rawToken: String) throws -> String {
        let token = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let effective: String
        if token.count >= 32 && token.count < 64 {
            effective = token + token
        } else {
            effective = token
        }
        guard effective.count >= 64 else {
            throw LeapError.crypto("Token 长度不足，无法加密操作密码")
        }

        let start = effective.startIndex
        let t1 = String(effective[start..<effective.index(start, offsetBy: 32)])
        let t2 = String(effective[effective.index(start, offsetBy: 32)..<effective.index(start, offsetBy: 64)])
        let key = Array(md5Short(t1).utf8)
        let iv = Array(md5Short(t2).utf8)

        let plain = Array(password.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        let bufferSize = plain.count + kCCBlockSizeAES128
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        var moved = 0

        let status = key.withUnsafeBytes { keyPtr in
            iv.withUnsafeBytes { ivPtr in
                CCCrypt(
                    CCOperation(kCCEncrypt),
                    CCAlgorithm(kCCAlgorithmAES),
                    CCOptions(kCCOptionPKCS7Padding),
                    keyPtr.baseAddress, key.count,
                    ivPtr.baseAddress,
                    plain, plain.count,
                    &buffer, bufferSize,
                    &moved
                )
            }
        }
        guard status == kCCSuccess else {
            throw LeapError.crypto("密码加密失败（\(status)）")
        }
        return Data(buffer[0..<moved]).base64EncodedString()
    }

    // MARK: - 网关签名

    /// signKey = accessToken 第三段 ⊕ r2 ⊕ r3（取最短长度）
    static func deriveSignKey(accessToken: String, r2: String, r3: String) throws -> Data {
        let parts = accessToken.split(separator: ".").map(String.init)
        guard parts.count == 3 else { throw LeapError.crypto("accessToken 不是三段式 JWT") }
        guard let tail = base64URLDecode(parts[2]),
              let r2Data = Data(base64Encoded: r2),
              let r3Data = Data(base64Encoded: r3) else {
            throw LeapError.crypto("signParam 解码失败")
        }

        let tailBytes = [UInt8](tail)
        let r2Bytes = [UInt8](r2Data)
        let r3Bytes = [UInt8](r3Data)
        let length = min(tailBytes.count, min(r2Bytes.count, r3Bytes.count))
        guard length > 0 else { throw LeapError.crypto("signKey 长度为 0") }

        var out = [UInt8](repeating: 0, count: length)
        for i in 0..<length {
            out[i] = tailBytes[i] ^ r2Bytes[i] ^ r3Bytes[i]
        }
        return Data(out)
    }

    static func base64URLDecode(_ input: String) -> Data? {
        var value = input
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while value.count % 4 != 0 { value += "=" }
        return Data(base64Encoded: value)
    }

    /// 读 JWT 的 exp（秒）
    static func jwtExpiry(_ token: String) -> Date? {
        let parts = token.split(separator: ".").map(String.init)
        guard parts.count == 3,
              let payload = base64URLDecode(parts[1]),
              let json = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let exp = json["exp"] as? Double else { return nil }
        return Date(timeIntervalSince1970: exp)
    }
}

enum LeapError: LocalizedError {
    case crypto(String)
    case network(String)
    case api(String)
    case auth(String)

    var errorDescription: String? {
        switch self {
        case .crypto(let message): return message
        case .network(let message): return message
        case .api(let message): return message
        case .auth(let message): return message
        }
    }
}
