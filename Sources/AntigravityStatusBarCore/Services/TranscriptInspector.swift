import Foundation

/// 通过轻量读取 transcript.jsonl，零副作用精准识别阻塞状态、工具轨迹、思考摘要与 Token 消耗
public struct TranscriptSignal: Sendable, Equatable {
    public let pendingToolNames: [String]
    public let pendingSince: Date?
    public let inferredBlockReason: BlockReasonKind?
    public let inferredBlockDetail: String?
    public let appearsFinished: Bool
    public let stepCount: Int
    public let totalInputTokens: Int
    public let totalOutputTokens: Int
    public let totalCacheReadTokens: Int
    public let recentTools: [String]
    public let latestThinking: String?

    public init(
        pendingToolNames: [String] = [],
        pendingSince: Date? = nil,
        inferredBlockReason: BlockReasonKind? = nil,
        inferredBlockDetail: String? = nil,
        appearsFinished: Bool = false,
        stepCount: Int = 0,
        totalInputTokens: Int = 0,
        totalOutputTokens: Int = 0,
        totalCacheReadTokens: Int = 0,
        recentTools: [String] = [],
        latestThinking: String? = nil
    ) {
        self.pendingToolNames = pendingToolNames
        self.pendingSince = pendingSince
        self.inferredBlockReason = inferredBlockReason
        self.inferredBlockDetail = inferredBlockDetail
        self.appearsFinished = appearsFinished
        self.stepCount = stepCount
        self.totalInputTokens = totalInputTokens
        self.totalOutputTokens = totalOutputTokens
        self.totalCacheReadTokens = totalCacheReadTokens
        self.recentTools = recentTools
        self.latestThinking = latestThinking
    }
}

public enum TranscriptInspector {
    private static let interactiveTools: Set<String> = [
        "ask_question",
        "ask_user",
        "request_user_input"
    ]

    private static let approvalCandidateTools: Set<String> = [
        "run_command",
        "write_file",
        "edit_file",
        "delete_file",
        "call_mcp_tool"
    ]

    /// 最多读取文件尾部 128KB，兼顾多步轨迹提取与极速性能
    private static let maxTailBytes: UInt64 = 131_072

    public static func resolveCompactTranscriptURL(from transcriptPath: String?) -> URL? {
        guard let transcriptPath, !transcriptPath.isEmpty else { return nil }
        let original = URL(fileURLWithPath: transcriptPath)
        if original.lastPathComponent == "transcript_full.jsonl" {
            let compact = original.deletingLastPathComponent().appendingPathComponent("transcript.jsonl")
            if FileManager.default.fileExists(atPath: compact.path) {
                return compact
            }
        }
        return FileManager.default.fileExists(atPath: original.path) ? original : nil
    }

    public static func inspect(
        transcriptPath: String?,
        approvalWaitThreshold: TimeInterval,
        now: Date = Date(),
        fileModificationDateOverride: Date? = nil
    ) -> TranscriptSignal? {
        guard let url = resolveCompactTranscriptURL(from: transcriptPath),
              let tailText = readTailUTF8(from: url, maxBytes: maxTailBytes) else {
            return nil
        }

        let fileMtime: Date? = fileModificationDateOverride ?? (
            try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        )

        let lines = tailText
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        guard !lines.isEmpty else { return nil }

        var parsedEntries: [[String: Any]] = []
        parsedEntries.reserveCapacity(min(lines.count, 80))

        for line in lines {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            parsedEntries.append(obj)
        }

        guard let latest = parsedEntries.last else { return nil }

        // 统计本任务累计步数、Token 消耗、最近工具链和最新思考摘要
        var stepCount = 0
        var totalInput = 0
        var totalOutput = 0
        var totalCache = 0
        var toolsHistory: [String] = []
        var latestThinking: String?

        for entry in parsedEntries {
            let type = (entry["type"] as? String) ?? ""
            if type == "PLANNER_RESPONSE" {
                stepCount += 1
                totalInput += intValue(entry["input_tokens"])
                totalOutput += intValue(entry["output_tokens"])
                totalCache += intValue(entry["cache_read_tokens"])

                if let thinking = entry["thinking"] as? String {
                    let trimmed = thinking
                        .replacingOccurrences(of: "\n", with: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        latestThinking = String(trimmed.prefix(110)) + (trimmed.count > 110 ? "…" : "")
                    }
                }
                if let calls = entry["tool_calls"] as? [[String: Any]] {
                    for call in calls {
                        if let name = call["name"] as? String, !name.isEmpty {
                            toolsHistory.append(name)
                        }
                    }
                }
            }
        }

        let recentTools = Array(toolsHistory.suffix(5))

        // MARK: - 精确 M < N 未完成工具追踪（支持并行工具调用，如 [write_file, run_command]）
        if let lastPlannerIdx = parsedEntries.lastIndex(where: { ($0["type"] as? String) == "PLANNER_RESPONSE" }) {
            let planner = parsedEntries[lastPlannerIdx]
            let tailAfterPlanner = Array(parsedEntries[(lastPlannerIdx + 1)...])
            let hasNewUserInput = tailAfterPlanner.contains { ($0["type"] as? String) == "USER_INPUT" }

            if !hasNewUserInput,
               let toolCalls = planner["tool_calls"] as? [[String: Any]],
               !toolCalls.isEmpty {
                let completedGenerics = tailAfterPlanner.filter { ($0["type"] as? String) == "GENERIC" }
                let completedCount = completedGenerics.count

                // 仍有未返回结果（既未 DONE 也未转入后台 RUNNING）的工具
                if completedCount < toolCalls.count {
                    // 注意：如果已有部分并行工具返回，剩余工具可能是后面的工具（或所有非瞬时工具）
                    let remainingCalls: [[String: Any]] = Array(toolCalls[completedCount...])
                    let allPendingNames = remainingCalls.compactMap { $0["name"] as? String }
                    let allPlannerNames = toolCalls.compactMap { $0["name"] as? String }

                    // 工具真正开始执行/等待的时间锚点：优先使用 transcript 文件最后写入时间，绝不用 PLANNER_RESPONSE 的思考开始时间
                    let plannerCreatedAt = (planner["created_at"] as? String).flatMap(JSONCoding.parseISO8601Date)
                    let waitAnchor = fileMtime ?? plannerCreatedAt ?? now
                    let waitedSeconds = max(0, now.timeIntervalSince(waitAnchor))

                    // 1. 交互式提问（ask_question 等）：只要未返回结果，0 秒立刻精准识别等待回复
                    if let askTool = allPendingNames.first(where: { interactiveTools.contains($0) })
                        ?? (completedCount == 0 ? allPlannerNames.first(where: { interactiveTools.contains($0) }) : nil)
                    {
                        return TranscriptSignal(
                            pendingToolNames: allPendingNames,
                            pendingSince: waitAnchor,
                            inferredBlockReason: .waitingInput,
                            inferredBlockDetail: "等待你的选择或回复（\(askTool)）",
                            appearsFinished: false,
                            stepCount: stepCount,
                            totalInputTokens: totalInput,
                            totalOutputTokens: totalOutput,
                            totalCacheReadTokens: totalCache,
                            recentTools: recentTools,
                            latestThinking: latestThinking
                        )
                    }

                    // 2. 精确检测被权限弹窗卡住的 run_command：
                    //    若命令已开始执行，最迟在 WaitMsBeforeAsync 内必定写入 GENERIC(DONE 或 RUNNING)；
                    //    超过 WaitMsBeforeAsync + 2.5s 仍无 GENERIC，说明命令根本没启动，100% 正在弹窗等待用户批准！
                    if let stalledCmd = remainingCalls.first(where: { ($0["name"] as? String) == "run_command" })
                        ?? toolCalls.first(where: { Self.isBypassSandboxCommand($0) })
                    {
                        let waitLimitSeconds = Self.extractWaitLimitSeconds(from: stalledCmd)
                        let triggerDelay = waitLimitSeconds + 2.5
                        if waitedSeconds >= triggerDelay {
                            let label = Self.extractCommandLabel(from: stalledCmd)
                            return TranscriptSignal(
                                pendingToolNames: allPendingNames,
                                pendingSince: waitAnchor,
                                inferredBlockReason: .waitingApproval,
                                inferredBlockDetail: "等待批准命令：\(label)",
                                appearsFinished: false,
                                stepCount: stepCount,
                                totalInputTokens: totalInput,
                                totalOutputTokens: totalOutput,
                                totalCacheReadTokens: totalCache,
                                recentTools: recentTools,
                                latestThinking: latestThinking
                            )
                        }
                    }

                    // 3. 可选 Strict 审批超时提醒（默认关闭 approvalWaitThreshold == 0）
                    if approvalWaitThreshold > 0,
                       let targetTool = allPendingNames.first(where: { approvalCandidateTools.contains($0) }),
                       waitedSeconds >= approvalWaitThreshold {
                        return TranscriptSignal(
                            pendingToolNames: allPendingNames,
                            pendingSince: waitAnchor,
                            inferredBlockReason: .waitingApproval,
                            inferredBlockDetail: "等待批准 \(targetTool)（已等待 \(Int(waitedSeconds))s）",
                            appearsFinished: false,
                            stepCount: stepCount,
                            totalInputTokens: totalInput,
                            totalOutputTokens: totalOutput,
                            totalCacheReadTokens: totalCache,
                            recentTools: recentTools,
                            latestThinking: latestThinking
                        )
                    }

                    // 仍在正常执行窗口内
                    return TranscriptSignal(
                        pendingToolNames: allPendingNames,
                        pendingSince: waitAnchor,
                        inferredBlockReason: nil,
                        inferredBlockDetail: nil,
                        appearsFinished: false,
                        stepCount: stepCount,
                        totalInputTokens: totalInput,
                        totalOutputTokens: totalOutput,
                        totalCacheReadTokens: totalCache,
                        recentTools: recentTools,
                        latestThinking: latestThinking
                    )
                }
            }
        }

        // 若最新一步是无 tool_calls 的 PLANNER_RESPONSE 且超过 90 秒无后续动作，认为该轮已实际结束
        let latestType = (latest["type"] as? String) ?? ""
        let latestCreatedAt = (latest["created_at"] as? String).flatMap(JSONCoding.parseISO8601Date)
        let hasNoPendingToolCalls = (latestType == "PLANNER_RESPONSE") && ((latest["tool_calls"] as? [[String: Any]])?.isEmpty ?? true)
        let appearsFinished: Bool
        if hasNoPendingToolCalls, let since = latestCreatedAt, now.timeIntervalSince(since) >= 90 {
            appearsFinished = true
        } else {
            appearsFinished = false
        }

        return TranscriptSignal(
            pendingToolNames: [],
            pendingSince: nil,
            inferredBlockReason: nil,
            inferredBlockDetail: nil,
            appearsFinished: appearsFinished,
            stepCount: stepCount,
            totalInputTokens: totalInput,
            totalOutputTokens: totalOutput,
            totalCacheReadTokens: totalCache,
            recentTools: recentTools,
            latestThinking: latestThinking
        )
    }

    private static func isBypassSandboxCommand(_ toolCall: [String: Any]) -> Bool {
        guard (toolCall["name"] as? String) == "run_command",
              let args = toolCall["args"] as? [String: Any] else {
            return false
        }
        if let boolVal = args["BypassSandbox"] as? Bool {
            return boolVal
        }
        if let strVal = args["BypassSandbox"] as? String {
            return strVal.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")).lowercased() == "true"
        }
        return false
    }

    /// 提取 run_command 的 WaitMsBeforeAsync（秒），默认上限 10s
    private static func extractWaitLimitSeconds(from toolCall: [String: Any]) -> TimeInterval {
        guard let args = toolCall["args"] as? [String: Any] else { return 10.0 }
        let rawMs: Double?
        if let n = args["WaitMsBeforeAsync"] as? NSNumber {
            rawMs = n.doubleValue
        } else if let s = args["WaitMsBeforeAsync"] as? String {
            rawMs = Double(s.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")))
        } else {
            rawMs = nil
        }
        guard let ms = rawMs, ms > 0 else { return 10.0 }
        return min(max(ms / 1000.0, 1.0), 15.0)
    }

    private static func extractCommandLabel(from toolCall: [String: Any]) -> String {
        guard let args = toolCall["args"] as? [String: Any] else { return "run_command" }
        let raw = (args["toolSummary"] as? String) ?? (args["CommandLine"] as? String) ?? "run_command"
        let cleaned = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\" \n"))
        return cleaned.count > 36 ? String(cleaned.prefix(36)) + "…" : cleaned
    }

    private static func intValue(_ raw: Any?) -> Int {
        if let i = raw as? Int { return i }
        if let n = raw as? NSNumber { return n.intValue }
        return 0
    }

    private static func readTailUTF8(from url: URL, maxBytes: UInt64) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return nil
        }
        defer { try? handle.close() }

        guard let fileSize = try? handle.seekToEnd() else {
            return nil
        }
        let startOffset: UInt64 = fileSize > maxBytes ? (fileSize - maxBytes) : 0
        do {
            try handle.seek(toOffset: startOffset)
            guard let data = try handle.readToEnd() else { return nil }
            var text = String(decoding: data, as: UTF8.self)
            if startOffset > 0, let firstNewline = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: firstNewline)...])
            }
            return text
        } catch {
            return nil
        }
    }
}
