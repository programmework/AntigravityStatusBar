import Foundation

/// 通过轻量读取 transcript.jsonl，零副作用获取阻塞状态、工具轨迹、思考摘要与 Token 消耗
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
        // Hook 可能传入体积较大的 transcript_full.jsonl，若同目录存在紧凑版 transcript.jsonl 则优先读取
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
        now: Date = Date()
    ) -> TranscriptSignal? {
        guard let url = resolveCompactTranscriptURL(from: transcriptPath),
              let tailText = readTailUTF8(from: url, maxBytes: maxTailBytes) else {
            return nil
        }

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
        let latestType = (latest["type"] as? String) ?? ""
        let latestCreatedAt = (latest["created_at"] as? String).flatMap(JSONCoding.parseISO8601Date)

        // 检查最新一步是否为未返回结果的 tool_calls
        if latestType == "PLANNER_RESPONSE",
           let toolCalls = latest["tool_calls"] as? [[String: Any]],
           !toolCalls.isEmpty {
            let names = toolCalls.compactMap { $0["name"] as? String }

            // 1. 交互式提问工具：100% 确定正在等待用户回复
            if let askTool = names.first(where: { interactiveTools.contains($0) }) {
                return TranscriptSignal(
                    pendingToolNames: names,
                    pendingSince: latestCreatedAt,
                    inferredBlockReason: .waitingInput,
                    inferredBlockDetail: "等待你的回复或选择（\(askTool)）",
                    appearsFinished: false,
                    stepCount: stepCount,
                    totalInputTokens: totalInput,
                    totalOutputTokens: totalOutput,
                    totalCacheReadTokens: totalCache,
                    recentTools: recentTools,
                    latestThinking: latestThinking
                )
            }

            // 2. 明确请求沙箱外权限的 run_command（BypassSandbox == true），超过 3 秒未自动放行即确定在等待用户批准
            if let bypassCall = toolCalls.first(where: Self.isBypassSandboxCommand),
               let since = latestCreatedAt,
               now.timeIntervalSince(since) >= 3 {
                let waited = Int(now.timeIntervalSince(since))
                let summary = Self.extractCommandLabel(from: bypassCall)
                return TranscriptSignal(
                    pendingToolNames: names,
                    pendingSince: since,
                    inferredBlockReason: .waitingApproval,
                    inferredBlockDetail: "等待批准沙箱外命令：\(summary)（\(waited)s）",
                    appearsFinished: false,
                    stepCount: stepCount,
                    totalInputTokens: totalInput,
                    totalOutputTokens: totalOutput,
                    totalCacheReadTokens: totalCache,
                    recentTools: recentTools,
                    latestThinking: latestThinking
                )
            }

            // 3. 可选 Strict 模式启发式检测（默认关闭 approvalWaitThreshold == 0，不对常规写文件/编译误报）
            if approvalWaitThreshold > 0,
               let targetTool = names.first(where: { approvalCandidateTools.contains($0) }),
               let since = latestCreatedAt,
               now.timeIntervalSince(since) >= approvalWaitThreshold {
                let waited = Int(now.timeIntervalSince(since))
                return TranscriptSignal(
                    pendingToolNames: names,
                    pendingSince: since,
                    inferredBlockReason: .waitingApproval,
                    inferredBlockDetail: "可能正在等待批准 \(targetTool)（已等待 \(waited)s）",
                    appearsFinished: false,
                    stepCount: stepCount,
                    totalInputTokens: totalInput,
                    totalOutputTokens: totalOutput,
                    totalCacheReadTokens: totalCache,
                    recentTools: recentTools,
                    latestThinking: latestThinking
                )
            }

            return TranscriptSignal(
                pendingToolNames: names,
                pendingSince: latestCreatedAt,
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

        // 若最新一步是无 tool_calls 的 PLANNER_RESPONSE 且超过 90 秒无后续动作，认为该轮已实际结束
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
