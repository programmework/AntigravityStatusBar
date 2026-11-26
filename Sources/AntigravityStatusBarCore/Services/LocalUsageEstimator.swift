import Foundation

/// 基于 Antigravity 官方本地 transcript 日志，实时统计 5 小时与 7 天 Token 用量并估算剩余百分比
public enum LocalUsageEstimator {
    private static let fiveHourSeconds: TimeInterval = 5 * 3600
    private static let weeklySeconds: TimeInterval = 7 * 86400

    public static func defaultBrainDirectory() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".gemini", isDirectory: true)
            .appendingPathComponent("antigravity", isDirectory: true)
            .appendingPathComponent("brain", isDirectory: true)
    }

    /// 扫描本地最近 7 天修改过的 transcript 日志，结合套餐类型与校准参数生成实时 QuotaSnapshot
    public static func estimateQuota(
        brainDirectory: URL = defaultBrainDirectory(),
        extraTranscriptPaths: [String] = [],
        plan: SubscriptionPlan = .pro,
        calibration: QuotaCalibration = QuotaCalibration(),
        now: Date = Date()
    ) -> QuotaSnapshot {
        let fiveHourCutoff = now.addingTimeInterval(-fiveHourSeconds)
        let weeklyCutoff = now.addingTimeInterval(-weeklySeconds)

        var candidateFiles: [URL] = []
        var seenPaths: Set<String> = []

        // 1. 优先收集 Hook 已知的 transcript 路径
        for rawPath in extraTranscriptPaths {
            if let url = TranscriptInspector.resolveCompactTranscriptURL(from: rawPath),
               seenPaths.insert(url.path).inserted {
                candidateFiles.append(url)
            }
        }

        // 2. 扫描 ~/.gemini/antigravity/brain/<conv>/.system_generated/logs/
        let fm = FileManager.default
        if let convDirs = try? fm.contentsOfDirectory(
            at: brainDirectory,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) {
            for convDir in convDirs {
                let logsDir = convDir
                    .appendingPathComponent(".system_generated", isDirectory: true)
                    .appendingPathComponent("logs", isDirectory: true)
                let compact = logsDir.appendingPathComponent("transcript.jsonl")
                let full = logsDir.appendingPathComponent("transcript_full.jsonl")
                let target = fm.fileExists(atPath: compact.path) ? compact : (fm.fileExists(atPath: full.path) ? full : nil)
                guard let target else { continue }

                // 跳过超过 7 天未修改的旧对话，保持极速扫描
                if let attrs = try? target.resourceValues(forKeys: [.contentModificationDateKey]),
                   let mtime = attrs.contentModificationDate,
                   mtime < weeklyCutoff {
                    continue
                }
                if seenPaths.insert(target.path).inserted {
                    candidateFiles.append(target)
                }
            }
        }

        var fiveHourTokens = 0
        var fiveHourWeighted: Double = 0
        var fiveHourTurns = 0
        var earliestFiveHourEvent: Date?

        var weeklyTokens = 0
        var weeklyWeighted: Double = 0
        var weeklyTurns = 0
        var earliestWeeklyEvent: Date?

        var groupStats: [String: (weighted: Double, turns: Int, earliest: Date?)] = [:]

        for fileURL in candidateFiles {
            scanTranscriptFile(
                url: fileURL,
                fiveHourCutoff: fiveHourCutoff,
                weeklyCutoff: weeklyCutoff
            ) { timestamp, model, inputTok, outputTok, cacheTok in
                let rawTokens = inputTok + outputTok
                // 按 Gemini 实际计费与三点实测回归拟合的加权公式：输出权重高(6x)，缓存命中极低(0.035x)
                let weighted = Double(inputTok) + Double(outputTok) * 6.0 + Double(cacheTok) * 0.035

                weeklyTokens += rawTokens
                weeklyWeighted += weighted
                weeklyTurns += 1
                if earliestWeeklyEvent == nil || timestamp < earliestWeeklyEvent! {
                    earliestWeeklyEvent = timestamp
                }

                if !plan.hasFiveHourWindow || timestamp >= fiveHourCutoff {
                    let groupName = normalizeModelGroup(model)
                    var stat = groupStats[groupName] ?? (0, 0, nil)
                    stat.weighted += weighted
                    stat.turns += 1
                    if stat.earliest == nil || timestamp < stat.earliest! {
                        stat.earliest = timestamp
                    }
                    groupStats[groupName] = stat
                }

                if timestamp >= fiveHourCutoff {
                    fiveHourTokens += rawTokens
                    fiveHourWeighted += weighted
                    fiveHourTurns += 1
                    if earliestFiveHourEvent == nil || timestamp < earliestFiveHourEvent! {
                        earliestFiveHourEvent = timestamp
                    }
                }
            }
        }

        // Free / Plus 无 5 小时滑动限额，仅输出一周窗口；Pro / Ultra 输出双窗口
        let fiveHourWindow: QuotaWindow? = plan.hasFiveHourWindow ? {
            let fiveHourRemaining = computeRemainingPercent(
                currentUsedUnits: fiveHourWeighted,
                budgetUnits: max(500_000, calibration.fiveHourBudgetUnits),
                anchoredPercent: calibration.anchoredFiveHourPercent,
                anchoredUsedUnits: calibration.anchoredFiveHourUsedUnits
            )
            let fiveHourReset = earliestFiveHourEvent?.addingTimeInterval(fiveHourSeconds)
            let fiveHourDetail = fiveHourTurns > 0
                ? "已用 \(TokenFormatter.compact(fiveHourTokens)) · \(fiveHourTurns) 轮"
                : "近 5 小时暂无消耗"
            return QuotaWindow(
                label: "5 小时额度",
                remainingPercent: fiveHourRemaining,
                resetAt: fiveHourReset,
                detailText: fiveHourDetail,
                usedTokens: fiveHourTokens,
                weightedUnits: fiveHourWeighted,
                turnCount: fiveHourTurns
            )
        }() : nil

        let weeklyRemaining = computeRemainingPercent(
            currentUsedUnits: weeklyWeighted,
            budgetUnits: max(1_000_000, calibration.weeklyBudgetUnits),
            anchoredPercent: calibration.anchoredWeeklyPercent,
            anchoredUsedUnits: calibration.anchoredWeeklyUsedUnits
        )
        let weeklyReset = earliestWeeklyEvent?.addingTimeInterval(weeklySeconds)
        let weeklyDetail = weeklyTurns > 0
            ? "已用 \(TokenFormatter.compact(weeklyTokens)) · \(weeklyTurns) 轮"
            : "近 7 天暂无消耗"

        // 按官方两大独立配额池（Gemini Models / Claude & GPT Models）呈现模型组用量
        let orderedPoolNames = ["Gemini Models", "Claude & GPT Models"]
        let poolBaseBudget = plan.hasFiveHourWindow
            ? max(500_000, calibration.fiveHourBudgetUnits)
            : max(1_000_000, calibration.weeklyBudgetUnits)
        let poolWindowLabel = plan.hasFiveHourWindow ? "5h" : "本周"
        let poolResetInterval = plan.hasFiveHourWindow ? fiveHourSeconds : weeklySeconds

        let modelGroups: [ModelGroupQuota] = orderedPoolNames.map { poolName in
            let stat = groupStats[poolName]
            let weighted = stat?.weighted ?? 0
            let turns = stat?.turns ?? 0
            let rem = max(0, min(100, (1.0 - weighted / poolBaseBudget) * 100.0))
            return ModelGroupQuota(
                name: poolName,
                remainingPercent: rem,
                resetAt: stat?.earliest?.addingTimeInterval(poolResetInterval),
                detailText: turns > 0 ? "\(poolWindowLabel) · \(turns) 轮" : "未使用"
            )
        }

        let isCalibrated = calibration.calibratedAt != nil
        let tierLabel = "\(plan.displayName) · \(isCalibrated ? "已校准" : "估算")"

        return QuotaSnapshot(
            fiveHour: fiveHourWindow,
            weekly: QuotaWindow(
                label: "一周额度",
                remainingPercent: weeklyRemaining,
                resetAt: weeklyReset,
                detailText: weeklyDetail,
                usedTokens: weeklyTokens,
                weightedUnits: weeklyWeighted,
                turnCount: weeklyTurns
            ),
            aiCreditsRemaining: nil,
            planTier: tierLabel,
            modelGroups: modelGroups,
            updatedAt: now,
            source: .localTranscript,
            errorMessage: nil
        )
    }

    private static func computeRemainingPercent(
        currentUsedUnits: Double,
        budgetUnits: Double,
        anchoredPercent: Double?,
        anchoredUsedUnits: Double?
    ) -> Double {
        if let anchoredPercent, let anchoredUsedUnits {
            let deltaUnits = currentUsedUnits - anchoredUsedUnits
            let deltaPercent = (deltaUnits / budgetUnits) * 100.0
            return min(max(anchoredPercent - deltaPercent, 0), 100)
        }
        let ratio = currentUsedUnits / budgetUnits
        return min(max((1.0 - ratio) * 100.0, 0), 100)
    }

    private static func normalizeModelGroup(_ rawModel: String) -> String {
        let lower = rawModel.lowercased()
        if lower.contains("claude") || lower.contains("gpt") || lower.contains("openai") || lower.contains("anthropic") {
            return "Claude & GPT Models"
        }
        return "Gemini Models"
    }

    private static func scanTranscriptFile(
        url: URL,
        fiveHourCutoff: Date,
        weeklyCutoff: Date,
        onRecord: (Date, String, Int, Int, Int) -> Void
    ) {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return }
        // 按行快速过滤：只反序列化包含 PLANNER_RESPONSE 的行，极大降低 CPU 开销
        for lineSub in content.split(whereSeparator: \.isNewline) {
            guard lineSub.contains("\"PLANNER_RESPONSE\"") else { continue }
            guard let data = String(lineSub).data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            guard let createdStr = obj["created_at"] as? String,
                  let timestamp = JSONCoding.parseISO8601Date(createdStr),
                  timestamp >= weeklyCutoff else {
                continue
            }
            let model = (obj["model"] as? String) ?? ""
            let inputTok = (obj["input_tokens"] as? NSNumber)?.intValue ?? 0
            let outputTok = (obj["output_tokens"] as? NSNumber)?.intValue ?? 0
            let cacheTok = (obj["cache_read_tokens"] as? NSNumber)?.intValue ?? 0
            if inputTok > 0 || outputTok > 0 || cacheTok > 0 {
                onRecord(timestamp, model, inputTok, outputTok, cacheTok)
            }
        }
        _ = fiveHourCutoff
    }
}
