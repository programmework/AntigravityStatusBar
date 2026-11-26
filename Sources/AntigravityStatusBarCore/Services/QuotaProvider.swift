import Foundation

/// 额度数据加载与解析服务（支持智能本地追踪 / 外部共享文件 / 自定义命令 / 演示数据）
public final class QuotaService: Sendable {
    public let paths: StatePaths
    public let brainDirectory: URL

    public init(
        paths: StatePaths = StatePaths(),
        brainDirectory: URL = LocalUsageEstimator.defaultBrainDirectory()
    ) {
        self.paths = paths
        self.brainDirectory = brainDirectory
    }

    public func fetchQuota(
        settings: AppSettings,
        extraTranscriptPaths: [String] = [],
        now: Date = Date()
    ) async -> QuotaSnapshot {
        switch settings.quotaMode {
        case .autoLocal:
            // 若用户已配置外部 quota.json（例如 CLI statusLine 桥接）且有效，优先使用
            if FileManager.default.fileExists(atPath: paths.quotaFileURL.path) {
                let external = loadFromSharedFile(now: now)
                if external.hasQuotaData {
                    return external
                }
            }
            // 否则基于官方本地 transcript 日志实时计算 5h / 一周用量与剩余百分比
            let brainDir = self.brainDirectory
            let plan = settings.subscriptionPlan
            let cal = settings.calibration
            return await Task.detached(priority: .utility) {
                LocalUsageEstimator.estimateQuota(
                    brainDirectory: brainDir,
                    extraTranscriptPaths: extraTranscriptPaths,
                    plan: plan,
                    calibration: cal,
                    now: now
                )
            }.value
        case .sharedFile:
            return loadFromSharedFile(now: now)
        case .customCommand:
            return await loadFromCustomCommand(command: settings.customQuotaCommand, now: now)
        }
    }

    public func loadFromSharedFile(now: Date = Date()) -> QuotaSnapshot {
        let url = paths.quotaFileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            return QuotaSnapshot.unavailable(
                reason: "未检测到 quota.json（可切回“智能追踪”自动统计本地用量，或配置 CLI statusLine 桥接）",
                now: now
            )
        }
        do {
            let data = try Data(contentsOf: url)
            if let snapshot = Self.parseQuotaJSON(data: data, source: .sharedFile, now: now) {
                return snapshot
            }
            return QuotaSnapshot.unavailable(reason: "quota.json 格式无法识别", now: now)
        } catch {
            return QuotaSnapshot.unavailable(reason: "读取 quota.json 失败：\(error.localizedDescription)", now: now)
        }
    }

    public func writeSampleQuotaFile(now: Date = Date()) throws {
        try paths.ensureBaseDirectory()
        let sample = ExternalQuotaPayload(
            fiveHourRemaining: 84,
            fiveHourResetAt: now.addingTimeInterval(3 * 3600 + 40 * 60),
            fiveHourDetail: "5 小时滑动窗口",
            weeklyRemaining: 68,
            weeklyResetAt: now.addingTimeInterval(4 * 86400 + 6 * 3600),
            weeklyDetail: "7 天滚动窗口",
            aiCreditsRemaining: 50,
            planTier: "Google AI Pro",
            modelGroups: [
                ModelGroupQuota(name: "Gemini Pro", remainingPercent: 80, resetAt: now.addingTimeInterval(3 * 3600 + 40 * 60)),
                ModelGroupQuota(name: "Gemini Flash", remainingPercent: 95, resetAt: now.addingTimeInterval(3 * 3600 + 40 * 60)),
                ModelGroupQuota(name: "Claude / Partner", remainingPercent: 64, resetAt: now.addingTimeInterval(4 * 86400 + 6 * 3600))
            ],
            updatedAt: now
        )
        let data = try JSONCoding.makeEncoder().encode(sample)
        try data.write(to: paths.quotaFileURL, options: .atomic)
    }

    public func loadFromCustomCommand(command: String, now: Date = Date()) async -> QuotaSnapshot {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return QuotaSnapshot.unavailable(reason: "请在设置中填写自定义额度查询命令", now: now)
        }

        return await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", trimmed]

            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr

            do {
                try process.run()
            } catch {
                return QuotaSnapshot.unavailable(
                    reason: "无法启动命令：\(error.localizedDescription)",
                    now: now
                )
            }

            let deadline = Date().addingTimeInterval(8)
            while process.isRunning && Date() < deadline {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            if process.isRunning {
                process.terminate()
                return QuotaSnapshot.unavailable(reason: "自定义额度命令执行超时（>8s）", now: now)
            }

            let outData = stdout.fileHandleForReading.readDataToEndOfFile()
            let errData = stderr.fileHandleForReading.readDataToEndOfFile()

            guard process.terminationStatus == 0 else {
                let errMsg = String(data: errData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "exit \(process.terminationStatus)"
                return QuotaSnapshot.unavailable(reason: "命令执行失败：\(errMsg)", now: now)
            }

            if let snapshot = Self.parseQuotaJSON(data: outData, source: .customCommand, now: now) {
                return snapshot
            }
            return QuotaSnapshot.unavailable(reason: "命令输出不是有效的额度 JSON", now: now)
        }.value
    }

    /// 兼容解析标准 ExternalQuotaPayload 与 Antigravity CLI statusLine 风格的灵活 JSON
    public static func parseQuotaJSON(
        data: Data,
        source: QuotaSourceKind,
        now: Date = Date()
    ) -> QuotaSnapshot? {
        if let standard = try? JSONCoding.makeDecoder().decode(ExternalQuotaPayload.self, from: data),
           (standard.fiveHourRemaining != nil || standard.weeklyRemaining != nil || !(standard.modelGroups ?? []).isEmpty) {
            return standard.toSnapshot(source: source, now: now)
        }

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let quotaObj = (root["quota"] as? [String: Any])
            ?? (root["rate_limits"] as? [String: Any])
            ?? root

        let fiveHour = parseWindowObject(
            quotaObj["five_hour"] as? [String: Any]
                ?? quotaObj["fiveHour"] as? [String: Any]
                ?? quotaObj["5h"] as? [String: Any],
            defaultLabel: "5 小时额度"
        )
        let weekly = parseWindowObject(
            quotaObj["weekly"] as? [String: Any]
                ?? quotaObj["seven_day"] as? [String: Any]
                ?? quotaObj["7d"] as? [String: Any],
            defaultLabel: "一周额度"
        )

        var groups: [ModelGroupQuota] = []
        if let rawGroups = quotaObj["groups"] as? [[String: Any]] ?? quotaObj["models"] as? [[String: Any]] {
            for item in rawGroups {
                guard let name = (item["displayName"] as? String)
                    ?? (item["name"] as? String)
                    ?? (item["label"] as? String) else { continue }
                if let pct = extractRemainingPercent(from: item) {
                    let reset = extractResetDate(from: item)
                    groups.append(ModelGroupQuota(name: name, remainingPercent: pct, resetAt: reset))
                }
            }
        }

        guard fiveHour != nil || weekly != nil || !groups.isEmpty else {
            return nil
        }

        let credits = (root["ai_credits"] as? Double)
            ?? (root["aiCreditsRemaining"] as? Double)
            ?? (quotaObj["ai_credits"] as? Double)
        let tier = (root["plan_tier"] as? String) ?? (root["planTier"] as? String)
        let updatedAt = (root["updatedAt"] as? String).flatMap(JSONCoding.parseISO8601Date)
            ?? (root["updated_at"] as? String).flatMap(JSONCoding.parseISO8601Date)
            ?? now

        return QuotaSnapshot(
            fiveHour: fiveHour,
            weekly: weekly,
            aiCreditsRemaining: credits,
            planTier: tier,
            modelGroups: groups,
            updatedAt: updatedAt,
            source: source,
            errorMessage: nil
        )
    }

    private static func parseWindowObject(_ dict: [String: Any]?, defaultLabel: String) -> QuotaWindow? {
        guard let dict, let percent = extractRemainingPercent(from: dict) else {
            return nil
        }
        return QuotaWindow(
            label: defaultLabel,
            remainingPercent: percent,
            resetAt: extractResetDate(from: dict),
            detailText: dict["detail"] as? String
        )
    }

    private static func extractRemainingPercent(from dict: [String: Any]) -> Double? {
        if let pct = numericValue(dict["remainingPercent"] ?? dict["remaining_percent"]) {
            return pct
        }
        if let fraction = numericValue(dict["remainingFraction"] ?? dict["remaining_fraction"]) {
            return fraction <= 1.0 ? fraction * 100.0 : fraction
        }
        if let usedPct = numericValue(dict["usedPercent"] ?? dict["used_percentage"] ?? dict["used_percent"]) {
            return max(0, 100.0 - usedPct)
        }
        if let usedFraction = numericValue(dict["usedFraction"] ?? dict["used_fraction"]) {
            let pct = usedFraction <= 1.0 ? usedFraction * 100.0 : usedFraction
            return max(0, 100.0 - pct)
        }
        return nil
    }

    private static func extractResetDate(from dict: [String: Any]) -> Date? {
        for key in ["resetAt", "reset_at", "resets_at", "resetTime", "reset_time"] {
            if let str = dict[key] as? String, let date = JSONCoding.parseISO8601Date(str) {
                return date
            }
            if let ts = numericValue(dict[key]) {
                return Date(timeIntervalSince1970: ts)
            }
        }
        return nil
    }

    private static func numericValue(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let i = raw as? Int { return Double(i) }
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String, let d = Double(s) { return d }
        return nil
    }
}
