import Foundation

/// 管理任务状态读取、transcript 深度轨迹融合以及“未读/已读”持久化
public final class TaskStateStore: Sendable {
    public let paths: StatePaths

    /// 已读时间戳容差（50ms），彻底避免 ISO-8601 毫秒序列化精度误差导致已读状态回弹
    private static let readTimestampEpsilon: TimeInterval = 0.05

    /// 超过 15 分钟没有任何 Hook 更新且日志停滞的 running 任务自动归结为已完成，防止僵尸计数
    private static let staleRunningThreshold: TimeInterval = 15 * 60

    /// 未读已完成任务仅统计最近 24 小时内（对齐 Antigravity 未读小蓝点范围）
    private static let unreadCompletedWindowSeconds: TimeInterval = 24 * 3600

    public init(paths: StatePaths = StatePaths()) {
        self.paths = paths
    }

    /// 读取并计算当前应该展示的活跃任务列表：
    /// - 阻塞中（红灯）：未读或实时等待批准/回复时显示
    /// - 执行中（黄灯）：正常执行时显示（若用户手动标已读/归档且无新更新则隐藏）
    /// - 已执行完成（绿灯）：仅当未读时显示，不受时间限制；标为已读后隐藏
    public func loadVisibleTasks(
        approvalWaitThreshold: TimeInterval = 8,
        now: Date = Date()
    ) -> [AgentTaskItem] {
        let rawFile = loadRawTaskStore()
        let readState = loadReadState()

        var items: [AgentTaskItem] = []
        items.reserveCapacity(rawFile.tasks.count)

        for record in rawFile.tasks.values {
            if record.isSimulated == true {
                continue
            }
            let lastReadAt = readState.readTimestamps[record.conversationId]
            let isUnread: Bool = {
                guard let lastReadAt else { return true }
                return record.updatedAt.timeIntervalSince(lastReadAt) > Self.readTimestampEpsilon
            }()

            var resolvedStatus = record.status
            var resolvedBlockReason = record.blockReason
            var resolvedBlockDetail = record.blockDetail
            var resolvedToolName = record.currentToolName

            // 读取 transcript 深度轨迹与实时阻塞信号
            let signal = TranscriptInspector.inspect(
                transcriptPath: record.transcriptPath,
                approvalWaitThreshold: approvalWaitThreshold,
                now: now
            )

            if resolvedStatus == .running {
                if let signal {
                    if let firstTool = signal.pendingToolNames.first {
                        resolvedToolName = firstTool
                    }
                    if let inferredReason = signal.inferredBlockReason {
                        resolvedStatus = .blocked
                        resolvedBlockReason = inferredReason
                        resolvedBlockDetail = signal.inferredBlockDetail
                    } else if signal.appearsFinished {
                        resolvedStatus = .completed
                    }
                }
                // 若长时间未收到任何更新且无活跃 pending tool，自动纠正为已完成
                if resolvedStatus == .running,
                   now.timeIntervalSince(record.updatedAt) >= Self.staleRunningThreshold,
                   (signal?.pendingToolNames.isEmpty ?? true) {
                    resolvedStatus = .completed
                }
            }

            // 已读归档规则：切回 Antigravity 自动消掉未读；已完成任务仅保留最近 24 小时内未读项
            if !isUnread {
                continue
            }
            if resolvedStatus == .completed,
               now.timeIntervalSince(record.updatedAt) > Self.unreadCompletedWindowSeconds {
                continue
            }

            items.append(
                AgentTaskItem(
                    conversationId: record.conversationId,
                    title: record.title,
                    workspacePath: record.workspacePath,
                    modelName: record.modelName,
                    status: resolvedStatus,
                    blockReason: resolvedBlockReason,
                    blockDetail: resolvedBlockDetail,
                    currentToolName: resolvedToolName,
                    lastError: record.lastError,
                    terminationReason: record.terminationReason,
                    startedAt: record.startedAt,
                    updatedAt: record.updatedAt,
                    isUnread: isUnread,
                    isSimulated: record.isSimulated ?? false,
                    stepCount: signal?.stepCount ?? 0,
                    totalInputTokens: signal?.totalInputTokens ?? 0,
                    totalOutputTokens: signal?.totalOutputTokens ?? 0,
                    totalCacheReadTokens: signal?.totalCacheReadTokens ?? 0,
                    recentTools: signal?.recentTools ?? [],
                    latestThinking: signal?.latestThinking
                )
            )
        }

        // 排序：红灯阻塞 > 黄灯执行中 > 绿灯未读已完成；同类按最新更新时间倒序
        items.sort { lhs, rhs in
            if lhs.status.sortRank != rhs.status.sortRank {
                return lhs.status.sortRank < rhs.status.sortRank
            }
            return lhs.updatedAt > rhs.updatedAt
        }

        return items
    }

    /// 将单个任务标记为已读（写入带安全余量的时间戳，防止毫秒截断误差；若该对话后续有新事件会自动重新浮现）
    public func markAsRead(conversationId: String, versionTimestamp: Date, now: Date = Date()) throws {
        try paths.ensureBaseDirectory()
        var readState = loadReadState()
        let stamp = max(now, versionTimestamp).addingTimeInterval(0.02)
        let existing = readState.readTimestamps[conversationId]
        if existing == nil || stamp >= existing! {
            readState.readTimestamps[conversationId] = stamp
        }
        try saveReadState(readState)
    }

    /// 一键将当前列表中的全部未读任务标为已读（默认覆盖已完成与全部可归档任务，让计数彻底归 0）
    public func markAllAsRead(tasks: [AgentTaskItem], includeActive: Bool = true, now: Date = Date()) throws {
        let targets = includeActive ? tasks : tasks.filter { $0.status == .completed }
        guard !targets.isEmpty else { return }
        try paths.ensureBaseDirectory()
        var readState = loadReadState()
        for task in targets {
            let stamp = max(now, task.updatedAt).addingTimeInterval(0.02)
            let existing = readState.readTimestamps[task.conversationId]
            if existing == nil || stamp >= existing! {
                readState.readTimestamps[task.conversationId] = stamp
            }
        }
        try saveReadState(readState)
    }

    /// 兼容旧调用名称
    public func markAllCompletedAsRead(tasks: [AgentTaskItem], now: Date = Date()) throws {
        try markAllAsRead(tasks: tasks, includeActive: false, now: now)
    }

    public func loadSettings() -> AppSettings {
        guard let data = try? Data(contentsOf: paths.settingsFileURL),
              let settings = try? JSONCoding.makeDecoder().decode(AppSettings.self, from: data) else {
            return .default
        }
        return settings
    }

    public func saveSettings(_ settings: AppSettings) throws {
        try paths.ensureBaseDirectory()
        let data = try JSONCoding.makeEncoder().encode(settings)
        try data.write(to: paths.settingsFileURL, options: .atomic)
    }

    // MARK: - Persistence

    public func loadRawTaskStore() -> RawTaskStoreFile {
        guard let data = try? Data(contentsOf: paths.tasksFileURL),
              let file = try? JSONCoding.makeDecoder().decode(RawTaskStoreFile.self, from: data) else {
            return RawTaskStoreFile()
        }
        return file
    }

    public func saveRawTaskStore(_ store: RawTaskStoreFile) throws {
        try paths.ensureBaseDirectory()
        let data = try JSONCoding.makeEncoder().encode(store)
        try data.write(to: paths.tasksFileURL, options: .atomic)
    }

    public func loadReadState() -> ReadStateFile {
        guard let data = try? Data(contentsOf: paths.readStateFileURL),
              let state = try? JSONCoding.makeDecoder().decode(ReadStateFile.self, from: data) else {
            return ReadStateFile()
        }
        return state
    }

    private func saveReadState(_ state: ReadStateFile) throws {
        try paths.ensureBaseDirectory()
        let data = try JSONCoding.makeEncoder().encode(state)
        try data.write(to: paths.readStateFileURL, options: .atomic)
    }
}
