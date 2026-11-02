import Foundation

/// 导出/导入的备份文件结构。文件名与 App 内「数据健康」页一致，
/// 导出的是完整账本，导入前会先给当前数据留一份快照。
public struct BackupDocument: Codable, Sendable {
    public static let formatIdentifier = "pea-ledger-backup"

    public var format: String
    public var version: Int
    public var exportedAt: Date
    public var ledger: Ledger

    public init(ledger: Ledger, exportedAt: Date = .now, version: Int = 1) {
        self.format = BackupDocument.formatIdentifier
        self.version = version
        self.exportedAt = exportedAt
        self.ledger = ledger
    }
}

public enum BackupError: Error, LocalizedError, Equatable, Sendable {
    case notPeaBackup
    case unsupportedVersion(Int)
    case corrupted(String)

    public var errorDescription: String? {
        switch self {
        case .notPeaBackup:
            return "这不是豌豆的备份文件"
        case .unsupportedVersion(let version):
            return "备份版本 \(version) 过新，请先升级 App"
        case .corrupted(let detail):
            return "备份文件已损坏：\(detail)"
        }
    }
}

public enum BackupCodec {

    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public static func encode(_ ledger: Ledger, exportedAt: Date = .now) throws -> Data {
        let document = BackupDocument(ledger: ledger, exportedAt: exportedAt)
        return try makeEncoder().encode(document)
    }

    public static func decode(_ data: Data) throws -> Ledger {
        if let document = try? makeDecoder().decode(BackupDocument.self, from: data) {
            guard document.format == BackupDocument.formatIdentifier else {
                throw BackupError.notPeaBackup
            }
            guard document.version <= 1 else {
                throw BackupError.unsupportedVersion(document.version)
            }
            return document.ledger
        }
        // 兼容只有账本对象的裸 JSON
        if let ledger = try? makeDecoder().decode(Ledger.self, from: data) {
            return ledger
        }
        // 网页版（v1.x）导出的备份，字段与金额格式都不同，交给专门的转换器
        if WebBackupImporter.looksLikeWebBackup(data) {
            return try WebBackupImporter.importLedger(from: data)
        }
        throw BackupError.corrupted("无法识别的备份格式")
    }

    /// 导出文件名：豌豆备份-20261102-2310.json
    public static func suggestedFileName(for date: Date = .now, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let text = String(
            format: "%04d%02d%02d-%02d%02d",
            parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0
        )
        return "豌豆备份-\(text).json"
    }
}

/// 轻量校验值：用于发现被截断或被其他程序改写的快照。
/// 不追求密码学强度，只求跨平台结果一致。
public enum Checksum {
    public static func fnv1a(_ data: Data) -> String {
        var hash: UInt32 = 2_166_136_261
        for byte in data {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return String(format: "%08x", hash)
    }
}
