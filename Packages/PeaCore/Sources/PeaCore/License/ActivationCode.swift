import Foundation

/// 离线激活码。
///
/// 一串码是 18 位：前 6 位是到期日 `YYMMDD`，后 12 位是 HMAC 签名。
/// 显示时按 6-6-6 分组，例如 `270101-A1B2C3-D4E5F6`。
///
/// 签名里掺进设备标识，是为了让「同一个到期日、不同设备」算出不同的码：
/// 别人把安装包转给同事，同事看到的是另一台设备，手里那串码用不了。
///
/// 另有「通用码」，只对到期日签名、不绑设备，用于换机或临时装机。
/// 它一旦泄露等于全线放开，只在确实需要时用。
///
/// 放在 PeaCore 里而不是 App 层，是为了能在 Linux 上跑单测：
/// 这一段算错，所有人都进不去。
public enum ActivationCode {

    public enum Kind: String, Sendable {
        /// 绑定单台设备
        case device
        /// 通用，任何设备都能用
        case owner
    }

    public struct Ticket: Sendable {
        public var kind: Kind
        public var expiry: Date
    }

    public enum Failure: LocalizedError {
        case malformed
        case expired(Date)
        case invalid

        public var errorDescription: String? {
            switch self {
            case .malformed:
                return "激活码应该是 18 位，请再核对一遍。"
            case .expired(let date):
                return "这串激活码已于 \(ActivationCode.dayText(date)) 到期。"
            case .invalid:
                return "这串码对不上这台设备，可能是给别的手机用的。"
            }
        }
    }

    // MARK: - 校验

    public static func verify(_ raw: String, device: String, now: Date = .now) throws -> Ticket {
        let cleaned = normalize(raw)
        guard cleaned.count == 18 else { throw Failure.malformed }

        let expiryPart = String(cleaned.prefix(6))
        let signature = String(cleaned.suffix(12))
        guard let expiry = parse(expiryPart) else { throw Failure.malformed }

        let matched: Kind
        if sign(payload(for: .owner, device: device, expiry: expiryPart)) == signature {
            matched = .owner
        } else if sign(payload(for: .device, device: device, expiry: expiryPart)) == signature {
            matched = .device
        } else {
            throw Failure.invalid
        }

        // 到期日当天仍有效，从次日起失效
        guard Calendar.current.startOfDay(for: now) <= expiry else {
            throw Failure.expired(expiry)
        }
        return Ticket(kind: matched, expiry: expiry)
    }

    // MARK: - 生成（给发码工具用，App 里不调用）

    public static func generate(kind: Kind, device: String, expiry: Date) -> String {
        let expiryPart = stamp(expiry)
        return expiryPart + sign(payload(for: kind, device: device, expiry: expiryPart))
    }

    // MARK: - 文本处理

    /// 去掉分隔符、统一大写，并把容易看错的字符纠正过来
    /// （0/O、1/I/L 在纸上抄写时经常混）。
    public static func normalize(_ raw: String) -> String {
        var out = ""
        for ch in raw.uppercased() {
            switch ch {
            case "O":
                out.append("0")
            case "I", "L":
                out.append("1")
            default:
                if ("0"..."9").contains(ch) || ("A"..."Z").contains(ch) {
                    out.append(ch)
                }
            }
        }
        return out
    }

    /// 18 位分三组显示，方便照着念、照着输
    public static func grouped(_ code: String) -> String {
        let cleaned = normalize(code)
        guard cleaned.count == 18 else { return code }
        var parts: [String] = []
        var index = cleaned.startIndex
        for size in [6, 6, 6] {
            let end = cleaned.index(index, offsetBy: size)
            parts.append(String(cleaned[index..<end]))
            index = end
        }
        return parts.joined(separator: "-")
    }

    public static func dayText(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0) 年 \(c.month ?? 0) 月 \(c.day ?? 0) 日"
    }

    // MARK: - 密钥

    /// 不写成明文字面量：存的是逐字节异或后的结果，运行时还原。
    /// `strings` 扫包只能扫到一堆字节，看不到原文。
    private static let scrambled: [UInt8] = [
        0x0A, 0x3F, 0x3B, 0x14, 0x3B, 0x2E, 0x33, 0x2C, 0x3F, 0x77, 0x16, 0x33,
        0x39, 0x3F, 0x34, 0x29, 0x3F, 0x77, 0x68, 0x6A, 0x68, 0x6C, 0x77, 0x11,
        0x22, 0x63, 0x37, 0x0B, 0x2C, 0x6D, 0x0E, 0x20, 0x69, 0x08, 0x2D
    ]

    private static let key: [UInt8] = scrambled.map { $0 ^ 0x5A }

    private static func payload(for kind: Kind, device: String, expiry: String) -> String {
        switch kind {
        case .owner:
            return "PEA1|O|\(expiry)"
        case .device:
            return "PEA1|D|\(device.uppercased())|\(expiry)"
        }
    }

    private static func sign(_ payload: String) -> String {
        let mac = PeaDigest.hmacSHA256(key: key, message: Array(payload.utf8))
        return base32(Array(mac.prefix(7)), length: 12)
    }

    // MARK: - Crockford Base32（去掉 I L O U，避免和数字混淆）

    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    private static func base32(_ bytes: [UInt8], length: Int) -> String {
        var out = ""
        var buffer: UInt32 = 0
        var bits = 0
        for byte in bytes {
            buffer = (buffer << 8) | UInt32(byte)
            bits += 8
            while bits >= 5 {
                bits -= 5
                let index = Int((buffer >> UInt32(bits)) & 0x1F)
                out.append(alphabet[index])
                if out.count == length { return out }
            }
        }
        if bits > 0, out.count < length {
            let index = Int((buffer << UInt32(5 - bits)) & 0x1F)
            out.append(alphabet[index])
        }
        return String(out.prefix(length))
    }

    // MARK: - 日期

    private static func stamp(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let year = (c.year ?? 2000) % 100
        return String(format: "%02d%02d%02d", year, c.month ?? 1, c.day ?? 1)
    }

    private static func parse(_ value: String) -> Date? {
        guard value.count == 6,
              let year = Int(value.prefix(2)),
              let month = Int(value.dropFirst(2).prefix(2)),
              let day = Int(value.suffix(2)) else { return nil }

        var components = DateComponents()
        components.year = 2000 + year
        components.month = month
        components.day = day
        components.hour = 12

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        guard let date = calendar.date(from: components),
              calendar.component(.day, from: date) == day,
              calendar.component(.month, from: date) == month else { return nil }
        return calendar.startOfDay(for: date)
    }
}
