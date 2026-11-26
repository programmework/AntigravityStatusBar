import Foundation

/// 任务生命周期状态（对应红绿灯语义：红=阻塞、黄=执行中、绿=已完成）
public enum AgentTaskStatus: String, Codable, Sendable, Equatable {
    /// 黄灯：正常执行中
    case running
    /// 红灯：执行遇到阻塞（等待批准、等待回复、工具报错或执行异常）
    case blocked
    /// 绿灯：已执行完成（未读状态保留，标为已读后从活跃面板隐藏）
    case completed

    public var displayName: String {
        switch self {
        case .running:
            return "执行中"
        case .blocked:
            return "遇到阻塞"
        case .completed:
            return "已完成"
        }
    }

    /// 展示优先级：红灯阻塞 > 黄灯执行中 > 绿灯已完成
    public var sortRank: Int {
        switch self {
        case .blocked: return 0
        case .running: return 1
        case .completed: return 2
        }
    }
}

/// 阻塞细分原因
public enum BlockReasonKind: String, Codable, Sendable, Equatable {
    /// 等待用户批准命令或文件修改
    case waitingApproval = "waiting_approval"
    /// 等待用户回答问题（如 ask_question）
    case waitingInput = "waiting_input"
    /// 工具调用返回错误
    case toolError = "tool_error"
    /// 执行异常终止（ERROR / 超过上限等）
    case executionError = "execution_error"

    public var displayLabel: String {
        switch self {
        case .waitingApproval:
            return "等待批准"
        case .waitingInput:
            return "等待回复"
        case .toolError:
            return "工具出错"
        case .executionError:
            return "执行异常"
        }
    }
}

/// Hook 脚本上报的原始任务记录（写入 ~/.antigravity-menubar/tasks.json）
public struct RawHookTaskRecord: Codable, Sendable, Equatable {
    public let conversationId: String
    public var title: String
    public var workspacePath: String?
    public var modelName: String?
    public var transcriptPath: String?
    public var lastEvent: String
    public var status: AgentTaskStatus
    public var blockReason: BlockReasonKind?
    public var blockDetail: String?
    public var currentToolName: String?
    public var lastError: String?
    public var terminationReason: String?
    public var startedAt: Date
    public var updatedAt: Date
    public var isSimulated: Bool?

    public init(
        conversationId: String,
        title: String,
        workspacePath: String? = nil,
        modelName: String? = nil,
        transcriptPath: String? = nil,
        lastEvent: String = "PreInvocation",
        status: AgentTaskStatus = .running,
        blockReason: BlockReasonKind? = nil,
        blockDetail: String? = nil,
        currentToolName: String? = nil,
        lastError: String? = nil,
        terminationReason: String? = nil,
        startedAt: Date = Date(),
        updatedAt: Date = Date(),
        isSimulated: Bool? = nil
    ) {
        self.conversationId = conversationId
        self.title = title
        self.workspacePath = workspacePath
        self.modelName = modelName
        self.transcriptPath = transcriptPath
        self.lastEvent = lastEvent
        self.status = status
        self.blockReason = blockReason
        self.blockDetail = blockDetail
        self.currentToolName = currentToolName
        self.lastError = lastError
        self.terminationReason = terminationReason
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.isSimulated = isSimulated
    }
}

/// tasks.json 的根结构
public struct RawTaskStoreFile: Codable, Sendable, Equatable {
    public var version: Int
    public var updatedAt: Date
    public var tasks: [String: RawHookTaskRecord]

    public init(
        version: Int = 1,
        updatedAt: Date = Date(),
        tasks: [String: RawHookTaskRecord] = [:]
    ) {
        self.version = version
        self.updatedAt = updatedAt
        self.tasks = tasks
    }
}

/// 经过 transcript 深度解析与未读状态融合后的展示任务项
public struct AgentTaskItem: Identifiable, Sendable, Equatable {
    public var id: String { conversationId }
    public let conversationId: String
    public let title: String
    public let workspacePath: String?
    public let modelName: String?
    public let status: AgentTaskStatus
    public let blockReason: BlockReasonKind?
    public let blockDetail: String?
    public let currentToolName: String?
    public let lastError: String?
    public let terminationReason: String?
    public let startedAt: Date
    public let updatedAt: Date
    public let isUnread: Bool
    public let isSimulated: Bool

    // 深度执行轨迹信息（来自 transcript 日志）
    public let stepCount: Int
    public let totalInputTokens: Int
    public let totalOutputTokens: Int
    public let totalCacheReadTokens: Int
    public let recentTools: [String]
    public let latestThinking: String?

    public init(
        conversationId: String,
        title: String,
        workspacePath: String?,
        modelName: String?,
        status: AgentTaskStatus,
        blockReason: BlockReasonKind?,
        blockDetail: String?,
        currentToolName: String?,
        lastError: String?,
        terminationReason: String?,
        startedAt: Date,
        updatedAt: Date,
        isUnread: Bool,
        isSimulated: Bool = false,
        stepCount: Int = 0,
        totalInputTokens: Int = 0,
        totalOutputTokens: Int = 0,
        totalCacheReadTokens: Int = 0,
        recentTools: [String] = [],
        latestThinking: String? = nil
    ) {
        self.conversationId = conversationId
        self.title = title
        self.workspacePath = workspacePath
        self.modelName = modelName
        self.status = status
        self.blockReason = blockReason
        self.blockDetail = blockDetail
        self.currentToolName = currentToolName
        self.lastError = lastError
        self.terminationReason = terminationReason
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.isUnread = isUnread
        self.isSimulated = isSimulated
        self.stepCount = stepCount
        self.totalInputTokens = totalInputTokens
        self.totalOutputTokens = totalOutputTokens
        self.totalCacheReadTokens = totalCacheReadTokens
        self.recentTools = recentTools
        self.latestThinking = latestThinking
    }

    public var workspaceDisplayName: String {
        guard let workspacePath, !workspacePath.isEmpty else {
            return "全局会话"
        }
        return URL(fileURLWithPath: workspacePath).lastPathComponent
    }

    public var friendlyModelName: String {
        guard let modelName, !modelName.isEmpty else { return "Auto" }
        let cleaned = modelName
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
        let parts = cleaned.split(separator: " ").map { word -> String in
            let lower = word.lowercased()
            if lower == "high" || lower == "medium" || lower == "low" {
                return "(\(lower.capitalized))"
            }
            return word.prefix(1).uppercased() + word.dropFirst()
        }
        return parts.joined(separator: " ")
    }

    public var totalTokens: Int {
        totalInputTokens + totalOutputTokens
    }

    public var statusSummaryText: String {
        switch status {
        case .running:
            if let tool = currentToolName, !tool.isEmpty {
                return "正在执行 \(tool)"
            }
            return "模型推理执行中"
        case .blocked:
            let label = blockReason?.displayLabel ?? "执行阻塞"
            if let detail = blockDetail, !detail.isEmpty {
                return "\(label) · \(detail)"
            }
            return label
        case .completed:
            if terminationReason == "USER_CANCELED" {
                return "会话已取消"
            }
            return "后台已执行完成（未查看）"
        }
    }

    public func formattedElapsed(now: Date = Date()) -> String {
        let elapsed = max(0, Int(now.timeIntervalSince(updatedAt)))
        if elapsed < 10 {
            return "刚刚"
        } else if elapsed < 60 {
            return "\(elapsed)秒前"
        } else if elapsed < 3600 {
            return "\(elapsed / 60)分钟前"
        } else if elapsed < 86400 {
            return "\(elapsed / 3600)小时前"
        } else {
            return "\(elapsed / 86400)天前"
        }
    }

    public func formattedDuration(now: Date = Date()) -> String {
        let end = status == .completed ? updatedAt : now
        let duration = max(1, Int(end.timeIntervalSince(startedAt)))
        if duration < 60 {
            return "\(duration)s"
        } else if duration < 3600 {
            return "\(duration / 60)m\(duration % 60)s"
        } else {
            return "\(duration / 3600)h\((duration % 3600) / 60)m"
        }
    }
}

/// 已读版本记录（按 conversationId 记录用户已确认的最大事件时间戳）
public struct ReadStateFile: Codable, Sendable, Equatable {
    public var readTimestamps: [String: Date]

    public init(readTimestamps: [String: Date] = [:]) {
        self.readTimestamps = readTimestamps
    }
}
