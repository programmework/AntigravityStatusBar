import AntigravityStatusBarCore
import AppKit
import Foundation
import Observation
import UserNotifications

@MainActor
@Observable
final class MonitorViewModel {
    private(set) var quota: QuotaSnapshot
    private(set) var tasks: [AgentTaskItem] = []
    private(set) var isRefreshingQuota = false
    private(set) var isHookConfigured = false
    private(set) var lastTaskSyncAt: Date?
    private(set) var toastMessage: String?

    var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            if settings.subscriptionPlan != oldValue.subscriptionPlan {
                // 切换套餐时自动切换至新套餐的默认容量基准，并清除旧套餐校准锚点
                settings.calibration = QuotaCalibration.forPlan(settings.subscriptionPlan)
            }
            persistSettings()
            if settings.quotaMode != oldValue.quotaMode
                || settings.subscriptionPlan != oldValue.subscriptionPlan
                || settings.customQuotaCommand != oldValue.customQuotaCommand
                || settings.calibration != oldValue.calibration
            {
                Task { await refreshQuota() }
            }
            refreshTasks()
        }
    }

    var activeTab: PopoverTab = .overview

    enum PopoverTab: Equatable {
        case overview
        case settings
    }

    private let taskStore: TaskStateStore
    private let quotaService: QuotaService
    private let paths: StatePaths

    private var taskLoopTask: Task<Void, Never>?
    private var quotaLoopTask: Task<Void, Never>?
    private var autoReadTask: Task<Void, Never>?
    private var directoryWatcher: DirectoryWatcher?
    private var workspaceObserver: NSObjectProtocol?
    private var previousStatusById: [String: AgentTaskStatus] = [:]
    private var previousBlockKeyById: [String: String] = [:]
    private var hasCompletedInitialTaskLoad = false
    private var toastClearTask: Task<Void, Never>?

    private static let antigravityBundleID = "com.google.antigravity"

    var statusBarPresentation: StatusBarPresentation {
        StatusBarFormatter.makePresentation(
            quota: quota,
            tasks: tasks,
            style: settings.menuBarStyle,
            showUnreadCompletedBadge: settings.showUnreadCompletedBadgeInBar
        )
    }

    init(paths: StatePaths = StatePaths()) {
        self.paths = paths
        self.taskStore = TaskStateStore(paths: paths)
        self.quotaService = QuotaService(paths: paths)
        let loadedSettings = taskStore.loadSettings()
        self.settings = loadedSettings
        self.quota = QuotaSnapshot.unavailable()
        self.isHookConfigured = paths.isHookConfigured()

        startMonitoring()
    }

    // MARK: - 监控生命周期

    func startMonitoring() {
        try? paths.ensureBaseDirectory()
        requestNotificationAuthorizationIfBundled()
        refreshTasks()

        directoryWatcher = DirectoryWatcher(url: paths.baseDirectory) { [weak self] in
            Task { @MainActor [weak self] in
                self?.refreshTasks()
                if self?.settings.quotaMode == .sharedFile || self?.settings.quotaMode == .autoLocal {
                    await self?.refreshQuota()
                }
            }
        }
        directoryWatcher?.start()
        observeAntigravityActivation()

        taskLoopTask?.cancel()
        taskLoopTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                let interval = max(1.0, self.settings.taskRefreshIntervalSeconds)
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                if Task.isCancelled { break }
                self.refreshTasks()
            }
        }

        quotaLoopTask?.cancel()
        quotaLoopTask = Task { [weak self] in
            guard let self else { return }
            await self.refreshQuota()
            while !Task.isCancelled {
                let interval = max(5.0, self.settings.quotaRefreshIntervalSeconds)
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                if Task.isCancelled { break }
                await self.refreshQuota()
            }
        }
    }

    func refreshAllNow() {
        refreshTasks()
        Task { await refreshQuota() }
    }

    func refreshTasks() {
        let now = Date()
        var loaded = taskStore.loadVisibleTasks(
            approvalWaitThreshold: settings.approvalWaitThresholdSeconds,
            now: now
        )
        let hookStatus = paths.isHookConfigured()
        let antigravityIsFrontmost = isAntigravityFrontmost()

        // 当用户正处于 Antigravity 前台时，刚完成的真实任务直接视为已读（不残留 ✓N 也不打扰发完成通知）
        if settings.autoMarkReadOnAntigravityFocus && antigravityIsFrontmost {
            let newlyOrAlreadyCompleted = loaded.filter { $0.status == .completed && !$0.isSimulated }
            if !newlyOrAlreadyCompleted.isEmpty {
                let shouldAutoClearNow = !hasCompletedInitialTaskLoad
                    || newlyOrAlreadyCompleted.contains { previousStatusById[$0.conversationId] == .running }
                if shouldAutoClearNow {
                    try? taskStore.markAllCompletedAsRead(tasks: newlyOrAlreadyCompleted, now: now)
                    loaded = taskStore.loadVisibleTasks(
                        approvalWaitThreshold: settings.approvalWaitThresholdSeconds,
                        now: now
                    )
                }
            }
        }

        if hasCompletedInitialTaskLoad && settings.notificationsEnabled {
            dispatchNotificationsForTransitions(
                newTasks: loaded,
                suppressCompletedWhenFrontmost: antigravityIsFrontmost
            )
        }
        hasCompletedInitialTaskLoad = true

        var nextMap: [String: AgentTaskStatus] = [:]
        var nextBlockKeys: [String: String] = [:]
        for item in loaded {
            nextMap[item.conversationId] = item.status
            if item.status == .blocked {
                nextBlockKeys[item.conversationId] = "\(item.blockReason?.rawValue ?? "")|\(item.blockDetail ?? "")"
            }
        }
        previousStatusById = nextMap
        previousBlockKeyById = nextBlockKeys

        tasks = loaded
        isHookConfigured = hookStatus
        lastTaskSyncAt = now
    }

    func refreshQuota() async {
        guard !isRefreshingQuota else { return }
        isRefreshingQuota = true
        defer { isRefreshingQuota = false }
        let rawTasks = taskStore.loadRawTaskStore().tasks.values
        let transcriptPaths = rawTasks.compactMap(\.transcriptPath)
        let snapshot = await quotaService.fetchQuota(
            settings: settings,
            extraTranscriptPaths: transcriptPaths
        )
        quota = snapshot
    }

    // MARK: - 用户交互操作

    /// 手动校准本地剩余百分比（自动反推并学习当前套餐真实预算容量）
    func applyQuotaCalibration(fiveHourPercent: Double?, weeklyPercent: Double) {
        var cal = settings.calibration
        cal.applySelfLearningCalibration(
            realFiveHourPercent: fiveHourPercent,
            currentFiveHourUsedUnits: quota.fiveHour?.weightedUnits ?? 0,
            realWeeklyPercent: weeklyPercent,
            currentWeeklyUsedUnits: quota.weekly?.weightedUnits ?? 0
        )
        settings.calibration = cal
        settings.quotaMode = .autoLocal
        if let five = fiveHourPercent {
            showToast("已自学习校准：5h \(Int(five.rounded()))% · 周 \(Int(weeklyPercent.rounded()))%")
        } else {
            showToast("已自学习校准：周 \(Int(weeklyPercent.rounded()))%")
        }
    }

    func resetQuotaCalibration() {
        settings.calibration = QuotaCalibration.forPlan(settings.subscriptionPlan)
        showToast("已恢复 \(settings.subscriptionPlan.displayName) 默认预算基准")
    }

    func openConfigDirectory() {
        try? paths.ensureBaseDirectory()
        NSWorkspace.shared.open(paths.baseDirectory)
    }

    func openAntigravityApp() {
        let candidates = [
            "/Applications/Antigravity.app",
            "\(FileManager.default.homeDirectoryForCurrentUser.path)/Applications/Antigravity.app"
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            return
        }
        showToast("未在 /Applications 找到 Antigravity.app")
    }

    func copyToPasteboard(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast("已复制\(label)")
    }

    func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - 私有辅助

    private func persistSettings() {
        try? taskStore.saveSettings(settings)
    }

    private func showToast(_ message: String) {
        toastMessage = message
        toastClearTask?.cancel()
        toastClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    private func requestNotificationAuthorizationIfBundled() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // MARK: - 切回 Antigravity 自动已读

    private func isAntigravityFrontmost() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        if app.bundleIdentifier == Self.antigravityBundleID {
            return true
        }
        return app.localizedName?.localizedCaseInsensitiveContains("antigravity") == true
    }

    private func observeAntigravityActivation() {
        if let existing = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(existing)
        }
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleFrontmostApplicationChanged()
            }
        }
    }

    private func handleFrontmostApplicationChanged() {
        guard settings.autoMarkReadOnAntigravityFocus else { return }
        autoReadTask?.cancel()
        guard isAntigravityFrontmost() else { return }

        // 切回 Antigravity 停留满 0.8 秒后，自动将未读的已完成任务标为已读并清零 ✓N
        autoReadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self, self.isAntigravityFrontmost() else { return }
            let unreadCompleted = self.tasks.filter { $0.status == .completed && !$0.isSimulated }
            guard !unreadCompleted.isEmpty else { return }
            try? self.taskStore.markAllCompletedAsRead(tasks: unreadCompleted)
            self.refreshTasks()
        }
    }

    private func dispatchNotificationsForTransitions(
        newTasks: [AgentTaskItem],
        suppressCompletedWhenFrontmost: Bool
    ) {
        guard Bundle.main.bundleIdentifier != nil else { return }

        for task in newTasks where !task.isSimulated {
            let oldStatus = previousStatusById[task.conversationId]
            let currentBlockKey = "\(task.blockReason?.rawValue ?? "")|\(task.blockDetail ?? "")"
            let oldBlockKey = previousBlockKeyById[task.conversationId]

            if task.status == .blocked && (oldStatus != .blocked || oldBlockKey != currentBlockKey) {
                // 明确阻塞（等待回复 / 等待批准 / 执行异常）在首次进入或切换为新阻塞项时可靠推送通知
                sendNotification(
                    id: "blocked-\(task.conversationId)-\(abs(currentBlockKey.hashValue))",
                    title: "🔴 Antigravity \(task.blockReason?.displayLabel ?? "任务阻塞")",
                    body: "\(task.title)\n\(task.blockDetail ?? "")"
                )
            } else if task.status == .completed && oldStatus == .running && !suppressCompletedWhenFrontmost {
                sendNotification(
                    id: "done-\(task.conversationId)-\(Int(task.updatedAt.timeIntervalSince1970))",
                    title: "🟢 Antigravity 任务已完成",
                    body: task.title
                )
            }
        }
    }

    private func sendNotification(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

/// 轻量目录变更监听器（基于 kqueue DispatchSource，低能耗感知 Hook 写入）
final class DirectoryWatcher: @unchecked Sendable {
    private let url: URL
    private let onChange: @Sendable () -> Void
    private var fileDescriptor: CInt = -1
    private var source: DispatchSourceFileSystemObject?
    private let queue = DispatchQueue(label: "com.antigravity.statusbar.dirwatcher", qos: .utility)

    init(url: URL, onChange: @escaping @Sendable () -> Void) {
        self.url = url
        self.onChange = onChange
    }

    func start() {
        stop()
        fileDescriptor = open(url.path, O_EVTONLY)
        guard fileDescriptor >= 0 else { return }

        let dispatchSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fileDescriptor,
            eventMask: [.write, .rename, .extend, .delete],
            queue: queue
        )
        let callback = onChange
        dispatchSource.setEventHandler {
            callback()
        }
        let fd = fileDescriptor
        dispatchSource.setCancelHandler {
            close(fd)
        }
        source = dispatchSource
        dispatchSource.resume()
    }

    func stop() {
        source?.cancel()
        source = nil
        fileDescriptor = -1
    }

    deinit {
        stop()
    }
}
