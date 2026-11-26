import Foundation

/// 单个额度窗口（例如 5 小时滑动窗口或一周额度窗口）
public struct QuotaWindow: Codable, Sendable, Equatable, Identifiable {
    public var id: String { label }
    public let label: String
    /// 剩余百分比，范围 0...100
    public let remainingPercent: Double
    /// 下次重置时间（可选）
    public let resetAt: Date?
    /// 补充文案（例如 "已用 142K · 12 轮"）
    public let detailText: String?
    /// 窗口内实际消耗的原始 Token 总数（本地日志统计时提供）
    public let usedTokens: Int?
    /// 窗口内已加权用量单位（用于用户校准）
    public let weightedUnits: Double?
    /// 窗口内模型调用次数
    public let turnCount: Int?

    public init(
        label: String,
        remainingPercent: Double,
        resetAt: Date? = nil,
        detailText: String? = nil,
        usedTokens: Int? = nil,
        weightedUnits: Double? = nil,
        turnCount: Int? = nil
    ) {
        self.label = label
        self.remainingPercent = min(max(remainingPercent, 0), 100)
        self.resetAt = resetAt
        self.detailText = detailText
        self.usedTokens = usedTokens
        self.weightedUnits = weightedUnits
        self.turnCount = turnCount
    }

    public var roundedPercent: Int {
        Int(remainingPercent.rounded())
    }

    public var severity: QuotaSeverity {
        if remainingPercent <= 15 {
            return .critical
        } else if remainingPercent <= 35 {
            return .warning
        } else {
            return .healthy
        }
    }

    public func formattedResetCountdown(now: Date = Date()) -> String? {
        guard let resetAt else { return nil }
        let seconds = Int(resetAt.timeIntervalSince(now))
        if seconds <= 0 {
            return "即将重置"
        }
        let days = seconds / 86400
        let hours = (seconds % 86400) / 3600
        let minutes = (seconds % 3600) / 60
        if days > 0 {
            return "\(days)天\(hours)小时后重置"
        } else if hours > 0 {
            return "\(hours)小时\(minutes)分后重置"
        } else {
            return "\(max(minutes, 1))分钟后重置"
        }
    }
}

public enum QuotaSeverity: String, Sendable, Equatable {
    case healthy
    case warning
    case critical
}

/// 单个模型组的配额明细
public struct ModelGroupQuota: Codable, Sendable, Equatable, Identifiable {
    public var id: String { name }
    public let name: String
    public let remainingPercent: Double
    public let resetAt: Date?
    public let detailText: String?

    public init(
        name: String,
        remainingPercent: Double,
        resetAt: Date? = nil,
        detailText: String? = nil
    ) {
        self.name = name
        self.remainingPercent = min(max(remainingPercent, 0), 100)
        self.resetAt = resetAt
        self.detailText = detailText
    }

    public var roundedPercent: Int {
        Int(remainingPercent.rounded())
    }
}

/// 额度数据来源类型
public enum QuotaSourceKind: String, Codable, Sendable, Equatable {
    case sharedFile = "shared_file"
    case customCommand = "custom_command"
    case localTranscript = "local_transcript"
    case demo = "demo"
    case unavailable = "unavailable"

    public var displayName: String {
        switch self {
        case .sharedFile:
            return "实时同步 (quota.json)"
        case .customCommand:
            return "自定义脚本"
        case .localTranscript:
            return "本地用量追踪"
        case .demo:
            return "演示数据"
        case .unavailable:
            return "未接入"
        }
    }
}

/// Antigravity 实时额度快照
public struct QuotaSnapshot: Codable, Sendable, Equatable {
    public let fiveHour: QuotaWindow?
    public let weekly: QuotaWindow?
    public let aiCreditsRemaining: Double?
    public let planTier: String?
    public let modelGroups: [ModelGroupQuota]
    public let updatedAt: Date
    public let source: QuotaSourceKind
    public let errorMessage: String?

    public init(
        fiveHour: QuotaWindow? = nil,
        weekly: QuotaWindow? = nil,
        aiCreditsRemaining: Double? = nil,
        planTier: String? = nil,
        modelGroups: [ModelGroupQuota] = [],
        updatedAt: Date = Date(),
        source: QuotaSourceKind = .unavailable,
        errorMessage: String? = nil
    ) {
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.aiCreditsRemaining = aiCreditsRemaining
        self.planTier = planTier
        self.modelGroups = modelGroups
        self.updatedAt = updatedAt
        self.source = source
        self.errorMessage = errorMessage
    }

    public var hasQuotaData: Bool {
        fiveHour != nil || weekly != nil || !modelGroups.isEmpty
    }

    public static func demo(now: Date = Date()) -> QuotaSnapshot {
        QuotaSnapshot(
            fiveHour: QuotaWindow(
                label: "5 小时额度",
                remainingPercent: 82,
                resetAt: now.addingTimeInterval(3 * 3600 + 24 * 60),
                detailText: "已用 420K · 18 轮",
                usedTokens: 420_000,
                weightedUnits: 450_000,
                turnCount: 18
            ),
            weekly: QuotaWindow(
                label: "一周额度",
                remainingPercent: 65,
                resetAt: now.addingTimeInterval(4 * 86400 + 7 * 3600),
                detailText: "已用 6.3M · 142 轮",
                usedTokens: 6_300_000,
                weightedUnits: 6_300_000,
                turnCount: 142
            ),
            aiCreditsRemaining: 42,
            planTier: "Google AI Pro（演示）",
            modelGroups: [
                ModelGroupQuota(
                    name: "Gemini 4 Neon / Pro",
                    remainingPercent: 78,
                    resetAt: now.addingTimeInterval(3 * 3600 + 24 * 60),
                    detailText: "14 轮"
                ),
                ModelGroupQuota(
                    name: "Gemini Flash",
                    remainingPercent: 94,
                    resetAt: now.addingTimeInterval(3 * 3600 + 24 * 60),
                    detailText: "4 轮"
                ),
                ModelGroupQuota(
                    name: "Claude / Partner",
                    remainingPercent: 62,
                    resetAt: now.addingTimeInterval(4 * 86400 + 7 * 3600),
                    detailText: "9 轮"
                )
            ],
            updatedAt: now,
            source: .demo,
            errorMessage: nil
        )
    }

    public static func unavailable(reason: String? = nil, now: Date = Date()) -> QuotaSnapshot {
        QuotaSnapshot(
            fiveHour: nil,
            weekly: nil,
            aiCreditsRemaining: nil,
            planTier: nil,
            modelGroups: [],
            updatedAt: now,
            source: .unavailable,
            errorMessage: reason
        )
    }
}

/// 外部 JSON 输入格式（支持扁平字段与 CLI statusLine 风格字段）
public struct ExternalQuotaPayload: Codable, Sendable {
    public var fiveHourRemaining: Double?
    public var fiveHourResetAt: Date?
    public var fiveHourDetail: String?

    public var weeklyRemaining: Double?
    public var weeklyResetAt: Date?
    public var weeklyDetail: String?

    public var aiCreditsRemaining: Double?
    public var planTier: String?
    public var modelGroups: [ModelGroupQuota]?
    public var updatedAt: Date?

    public init(
        fiveHourRemaining: Double? = nil,
        fiveHourResetAt: Date? = nil,
        fiveHourDetail: String? = nil,
        weeklyRemaining: Double? = nil,
        weeklyResetAt: Date? = nil,
        weeklyDetail: String? = nil,
        aiCreditsRemaining: Double? = nil,
        planTier: String? = nil,
        modelGroups: [ModelGroupQuota]? = nil,
        updatedAt: Date? = nil
    ) {
        self.fiveHourRemaining = fiveHourRemaining
        self.fiveHourResetAt = fiveHourResetAt
        self.fiveHourDetail = fiveHourDetail
        self.weeklyRemaining = weeklyRemaining
        self.weeklyResetAt = weeklyResetAt
        self.weeklyDetail = weeklyDetail
        self.aiCreditsRemaining = aiCreditsRemaining
        self.planTier = planTier
        self.modelGroups = modelGroups
        self.updatedAt = updatedAt
    }

    public func toSnapshot(source: QuotaSourceKind, now: Date = Date()) -> QuotaSnapshot {
        let fiveHourWindow: QuotaWindow? = fiveHourRemaining.map {
            QuotaWindow(
                label: "5 小时额度",
                remainingPercent: $0,
                resetAt: fiveHourResetAt,
                detailText: fiveHourDetail
            )
        }
        let weeklyWindow: QuotaWindow? = weeklyRemaining.map {
            QuotaWindow(
                label: "一周额度",
                remainingPercent: $0,
                resetAt: weeklyResetAt,
                detailText: weeklyDetail
            )
        }
        return QuotaSnapshot(
            fiveHour: fiveHourWindow,
            weekly: weeklyWindow,
            aiCreditsRemaining: aiCreditsRemaining,
            planTier: planTier,
            modelGroups: modelGroups ?? [],
            updatedAt: updatedAt ?? now,
            source: source,
            errorMessage: nil
        )
    }
}

/// Token 数量紧凑格式化工具（例如 142K / 1.8M）
public enum TokenFormatter {
    public static func compact(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.1fM", Double(count) / 1_000_000.0)
        } else if count >= 1_000 {
            return String(format: "%.0fK", Double(count) / 1_000.0)
        } else {
            return "\(count)"
        }
    }
}
