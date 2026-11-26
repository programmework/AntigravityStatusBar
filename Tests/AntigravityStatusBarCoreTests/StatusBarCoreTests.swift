import AntigravityStatusBarCore
import Foundation
import Testing

@Suite("AntigravityStatusBarCore 核心逻辑测试")
struct StatusBarCoreTests {
    private func makeTempPaths() throws -> StatePaths {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ag-statusbar-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return StatePaths(
            baseDirectory: dir,
            hooksConfigURL: dir.appendingPathComponent("hooks.json")
        )
    }

    @Test("已完成任务未读持久保留；全部已读后彻底归 0；新事件到来自动重新浮现")
    func completedTaskUnreadAndMarkAllZero() throws {
        let paths = try makeTempPaths()
        defer { try? FileManager.default.removeItem(at: paths.baseDirectory) }
        let store = TaskStateStore(paths: paths)

        let t1 = Date(timeIntervalSince1970: 1_700_000_000.456789)
        let sixHoursLater = t1.addingTimeInterval(6 * 3600)

        let raw = RawTaskStoreFile(
            updatedAt: t1,
            tasks: [
                "conv-done": RawHookTaskRecord(
                    conversationId: "conv-done",
                    title: "修复登录状态失效",
                    status: .completed,
                    terminationReason: "NO_TOOL_CALL",
                    startedAt: t1.addingTimeInterval(-120),
                    updatedAt: t1
                ),
                "conv-run": RawHookTaskRecord(
                    conversationId: "conv-run",
                    title: "执行构建任务",
                    status: .running,
                    startedAt: sixHoursLater.addingTimeInterval(-30),
                    updatedAt: sixHoursLater.addingTimeInterval(-5)
                )
            ]
        )
        try store.saveRawTaskStore(raw)

        // 1. 6小时后（24小时内）未读已完成任务依然可见；超过 24 小时则自动隐藏
        let before = store.loadVisibleTasks(now: sixHoursLater)
        #expect(before.count == 2)
        #expect(before.contains { $0.conversationId == "conv-done" && $0.isUnread })

        let thirtyHoursLater = t1.addingTimeInterval(30 * 3600)
        let afterExpiry = store.loadVisibleTasks(now: thirtyHoursLater)
        #expect(!afterExpiry.contains { $0.conversationId == "conv-done" })

        // 2. 点击「全部已读」后彻底归 0（不受微秒/毫秒截断误差影响）
        try store.markAllAsRead(tasks: before, includeActive: true, now: sixHoursLater)
        let afterAllRead = store.loadVisibleTasks(now: sixHoursLater.addingTimeInterval(1))
        #expect(afterAllRead.isEmpty)

        // 3. 状态栏空闲时隐藏 0，仅大于 0 才显示数字，且交通灯回到 idle
        let presentation = StatusBarFormatter.makePresentation(
            quota: QuotaSnapshot.demo(),
            tasks: afterAllRead,
            style: .dualRingCompact
        )
        #expect(presentation.titleText == "")
        #expect(presentation.trafficLight == .idle)

        // 4. 原会话产生新事件后自动重新浮现
        let t2 = sixHoursLater.addingTimeInterval(10)
        var updatedRaw = raw
        updatedRaw.tasks["conv-done"]?.status = .running
        updatedRaw.tasks["conv-done"]?.updatedAt = t2
        try store.saveRawTaskStore(updatedRaw)

        let afterResume = store.loadVisibleTasks(now: t2.addingTimeInterval(2))
        #expect(afterResume.count == 1)
        #expect(afterResume[0].conversationId == "conv-done")
        #expect(afterResume[0].status == .running)
    }

    @Test("TranscriptInspector 提取 Token、思考摘要、工具链与阻塞状态")
    func transcriptInspectorDeepExtraction() throws {
        let paths = try makeTempPaths()
        defer { try? FileManager.default.removeItem(at: paths.baseDirectory) }

        let now = Date(timeIntervalSince1970: 1_700_000_100)
        let logFile = paths.baseDirectory.appendingPathComponent("transcript.jsonl")
        let lines = [
            """
            {"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"\(JSONCoding.formatISO8601Date(now.addingTimeInterval(-30)))","model":"gemini-4-neon-high","input_tokens":12000,"cache_read_tokens":4000,"output_tokens":500,"thinking":"Inspecting project config","tool_calls":[{"name":"read_file","args":{}}]}
            """,
            """
            {"step_index":2,"source":"MODEL","type":"GENERIC","status":"DONE","created_at":"\(JSONCoding.formatISO8601Date(now.addingTimeInterval(-25)))","content":"ok"}
            """,
            """
            {"step_index":3,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"\(JSONCoding.formatISO8601Date(now.addingTimeInterval(-15)))","model":"gemini-4-neon-high","input_tokens":8000,"cache_read_tokens":2000,"output_tokens":300,"thinking":"Running database migration now","tool_calls":[{"name":"run_command","args":{}}]}
            """
        ].joined(separator: "\n")
        try lines.write(to: logFile, atomically: true, encoding: .utf8)

        // 1. 命令刚启动（距文件写入 6s < WaitMsBeforeAsync 10s + 2.5s）：不抢跑误报
        let normalCmd = TranscriptInspector.inspect(
            transcriptPath: logFile.path,
            approvalWaitThreshold: 0,
            now: now,
            fileModificationDateOverride: now.addingTimeInterval(-6)
        )
        #expect(normalCmd?.inferredBlockReason == nil)
        #expect(normalCmd?.stepCount == 2)
        #expect(normalCmd?.totalInputTokens == 20_000)
        #expect(normalCmd?.totalOutputTokens == 800)
        #expect(normalCmd?.totalCacheReadTokens == 6_000)
        #expect(normalCmd?.recentTools == ["read_file", "run_command"])
        #expect(normalCmd?.latestThinking?.contains("Running database migration") == true)

        // 2. 并行调用 [write_file, run_command(WaitMsBeforeAsync=5000)]：
        //    write_file 已返回 1 条 GENERIC(M=1 < N=2)，超过 5s+2.5s=7.5s 仍未转后台 → 100% 精准识别为卡在等待批准！
        let parallelApprovalLog = paths.baseDirectory.appendingPathComponent("parallel_approval.jsonl")
        let parallelApprovalLines = [
            """
            {"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"\(JSONCoding.formatISO8601Date(now.addingTimeInterval(-30)))","tool_calls":[{"name":"write_file","args":{}},{"name":"run_command","args":{"BypassSandbox":"true","WaitMsBeforeAsync":"5000","toolSummary":"\\"Push v1.0.1 commit\\""}}]}
            """,
            """
            {"step_index":2,"source":"MODEL","type":"GENERIC","status":"DONE","created_at":"\(JSONCoding.formatISO8601Date(now.addingTimeInterval(-10)))","content":"Created file."}
            """
        ].joined(separator: "\n")
        try parallelApprovalLines.write(to: parallelApprovalLog, atomically: true, encoding: .utf8)
        let parallelSignal = TranscriptInspector.inspect(
            transcriptPath: parallelApprovalLog.path,
            approvalWaitThreshold: 0,
            now: now,
            fileModificationDateOverride: now.addingTimeInterval(-9)
        )
        #expect(parallelSignal?.inferredBlockReason == .waitingApproval)
        #expect(parallelSignal?.inferredBlockDetail?.contains("Push v1.0.1 commit") == true)

        // 3. 命令已获批准并转入后台运行（写入了第 2 条 GENERIC RUNNING，M=2 == N=2）：即便跑 60 秒也绝不误报！
        let bgRunningLog = paths.baseDirectory.appendingPathComponent("bg_running.jsonl")
        let bgRunningLines = [
            parallelApprovalLines,
            """
            {"step_index":3,"source":"MODEL","type":"GENERIC","status":"RUNNING","created_at":"\(JSONCoding.formatISO8601Date(now.addingTimeInterval(-4)))","content":"Tool is running as a background task"}
            """
        ].joined(separator: "\n")
        try bgRunningLines.write(to: bgRunningLog, atomically: true, encoding: .utf8)
        let bgSignal = TranscriptInspector.inspect(
            transcriptPath: bgRunningLog.path,
            approvalWaitThreshold: 0,
            now: now.addingTimeInterval(60),
            fileModificationDateOverride: now.addingTimeInterval(-4)
        )
        #expect(bgSignal?.inferredBlockReason == nil)

        // 4. 并行 [update_focus, ask_question]：即使 update_focus 先返回 1 条 GENERIC，依然 0 秒识别等待回复！
        let askLog = paths.baseDirectory.appendingPathComponent("ask.jsonl")
        let askLines = [
            """
            {"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"\(JSONCoding.formatISO8601Date(now.addingTimeInterval(-2)))","tool_calls":[{"name":"update_focus","args":{}},{"name":"ask_question","args":{}}]}
            """,
            """
            {"step_index":2,"source":"MODEL","type":"GENERIC","status":"DONE","created_at":"\(JSONCoding.formatISO8601Date(now.addingTimeInterval(-1)))","content":"OK"}
            """
        ].joined(separator: "\n")
        try askLines.write(to: askLog, atomically: true, encoding: .utf8)
        let askSignal = TranscriptInspector.inspect(
            transcriptPath: askLog.path,
            approvalWaitThreshold: 0,
            now: now,
            fileModificationDateOverride: now.addingTimeInterval(-1)
        )
        #expect(askSignal?.inferredBlockReason == .waitingInput)
    }

    @Test("LocalUsageEstimator 正确聚合 5 小时与 7 天真实 Token 并支持手动校准")
    func localUsageEstimationAndCalibration() throws {
        let paths = try makeTempPaths()
        defer { try? FileManager.default.removeItem(at: paths.baseDirectory) }

        let now = Date(timeIntervalSince1970: 1_700_500_000)
        let convDir = paths.baseDirectory
            .appendingPathComponent("conv-abc", isDirectory: true)
            .appendingPathComponent(".system_generated", isDirectory: true)
            .appendingPathComponent("logs", isDirectory: true)
        try FileManager.default.createDirectory(at: convDir, withIntermediateDirectories: true)

        let logFile = convDir.appendingPathComponent("transcript.jsonl")
        let twoHoursAgo = JSONCoding.formatISO8601Date(now.addingTimeInterval(-2 * 3600))
        let twoDaysAgo = JSONCoding.formatISO8601Date(now.addingTimeInterval(-2 * 86400))
        let content = """
        {"step_index":1,"type":"PLANNER_RESPONSE","created_at":"\(twoDaysAgo)","model":"gemini-4-flash","input_tokens":500000,"cache_read_tokens":0,"output_tokens":50000}
        {"step_index":2,"type":"PLANNER_RESPONSE","created_at":"\(twoHoursAgo)","model":"gemini-4-neon-high","input_tokens":400000,"cache_read_tokens":0,"output_tokens":25000}
        """
        try content.write(to: logFile, atomically: true, encoding: .utf8)

        let snap = LocalUsageEstimator.estimateQuota(
            brainDirectory: paths.baseDirectory,
            calibration: QuotaCalibration(fiveHourBudgetUnits: 1_000_000, weeklyBudgetUnits: 5_000_000),
            now: now
        )
        // 5h weighted = 400_000 + 25_000*6 = 550_000 -> 45% 剩余
        #expect(snap.source == .localTranscript)
        #expect(snap.fiveHour?.roundedPercent == 45)
        #expect(snap.fiveHour?.turnCount == 1)
        #expect(snap.weekly?.turnCount == 2)
        #expect(snap.modelGroups.count == 2)

        // 校准为 87% / 96% 后，自动反推总预算且当下精确保持 87% / 96%
        var learned = QuotaCalibration()
        learned.applySelfLearningCalibration(
            realFiveHourPercent: 87,
            currentFiveHourUsedUnits: snap.fiveHour?.weightedUnits ?? 0,
            realWeeklyPercent: 96,
            currentWeeklyUsedUnits: snap.weekly?.weightedUnits ?? 0,
            now: now
        )
        let calibrated = LocalUsageEstimator.estimateQuota(
            brainDirectory: paths.baseDirectory,
            plan: .pro,
            calibration: learned,
            now: now
        )
        #expect(calibrated.fiveHour?.roundedPercent == 87)
        #expect(calibrated.weekly?.roundedPercent == 96)
        #expect(learned.fiveHourBudgetUnits > 3_500_000)

        // Free / Plus 套餐无 5 小时窗口，仅返回一周窗口，单字母模式仅输出 W%
        let freeSnap = LocalUsageEstimator.estimateQuota(
            brainDirectory: paths.baseDirectory,
            plan: .freePlus,
            calibration: .forPlan(.freePlus),
            now: now
        )
        #expect(freeSnap.fiveHour == nil)
        #expect(freeSnap.weekly != nil)
        let freeBar = StatusBarFormatter.makePresentation(
            quota: freeSnap,
            tasks: [],
            style: .dualRingSingleLetter
        )
        #expect(freeBar.titleText.hasPrefix("W"))
        #expect(!freeBar.titleText.contains("H"))
    }

    @Test("StatusBarFormatter 三种紧凑样式与红绿灯状态正确输出")
    func statusBarStylesAndTrafficLight() {
        let quota = QuotaSnapshot.demo()
        let blockedTask = AgentTaskItem(
            conversationId: "2",
            title: "任务 B",
            workspacePath: nil,
            modelName: nil,
            status: .blocked,
            blockReason: .waitingApproval,
            blockDetail: "等待批准",
            currentToolName: "run_command",
            lastError: nil,
            terminationReason: nil,
            startedAt: Date(),
            updatedAt: Date(),
            isUnread: true
        )

        let compact = StatusBarFormatter.makePresentation(
            quota: quota,
            tasks: [blockedTask],
            style: .dualRingCompact
        )
        #expect(compact.titleText == "1·!1")
        #expect(compact.trafficLight == .red)
        #expect(compact.fiveHourPercent == 82)
        #expect(compact.weeklyPercent == 65)

        let singleLetter = StatusBarFormatter.makePresentation(
            quota: quota,
            tasks: [blockedTask],
            style: .dualRingSingleLetter
        )
        #expect(singleLetter.titleText == "H82 W65 · 1·!1")

        let iconOnly = StatusBarFormatter.makePresentation(
            quota: quota,
            tasks: [blockedTask],
            style: .dualRingIconOnly
        )
        #expect(iconOnly.titleText == "")
    }
}
