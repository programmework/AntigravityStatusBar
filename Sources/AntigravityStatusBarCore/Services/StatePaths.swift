import Foundation

/// 管理本地共享状态文件与 Antigravity 全局配置路径
public struct StatePaths: Sendable, Equatable {
    public let baseDirectory: URL
    public let hooksConfigURL: URL

    public init(
        baseDirectory: URL? = nil,
        hooksConfigURL: URL? = nil
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.baseDirectory = baseDirectory ?? home.appendingPathComponent(".antigravity-menubar", isDirectory: true)
        self.hooksConfigURL = hooksConfigURL ?? home
            .appendingPathComponent(".gemini", isDirectory: true)
            .appendingPathComponent("config", isDirectory: true)
            .appendingPathComponent("hooks.json", isDirectory: false)
    }

    public var tasksFileURL: URL {
        baseDirectory.appendingPathComponent("tasks.json", isDirectory: false)
    }

    public var readStateFileURL: URL {
        baseDirectory.appendingPathComponent("read_state.json", isDirectory: false)
    }

    public var quotaFileURL: URL {
        baseDirectory.appendingPathComponent("quota.json", isDirectory: false)
    }

    public var settingsFileURL: URL {
        baseDirectory.appendingPathComponent("settings.json", isDirectory: false)
    }

    public func ensureBaseDirectory() throws {
        try FileManager.default.createDirectory(
            at: baseDirectory,
            withIntermediateDirectories: true
        )
    }

    /// 检查 ~/.gemini/config/hooks.json 是否已配置状态栏采集 Hook
    public func isHookConfigured() -> Bool {
        guard let data = try? Data(contentsOf: hooksConfigURL),
              let text = String(data: data, encoding: .utf8) else {
            return false
        }
        return text.contains("antigravity-statusbar")
    }
}

/// 统一的 ISO-8601 JSON 编解码工具（兼容带/不带小数秒的时间戳）
public enum JSONCoding {
    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let numeric = try? container.decode(Double.self) {
                return Date(timeIntervalSince1970: numeric)
            }
            let raw = try container.decode(String.self)
            if let parsed = parseISO8601Date(raw) {
                return parsed
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "无法解析时间字符串: \(raw)"
            )
        }
        return decoder
    }

    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(formatISO8601Date(date))
        }
        return encoder
    }

    public static func parseISO8601Date(_ string: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: string) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: string)
    }

    public static func formatISO8601Date(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
