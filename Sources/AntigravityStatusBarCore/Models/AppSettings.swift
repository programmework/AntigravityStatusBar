import Foundation

/// Antigravity 订阅套餐类型（决定限额周期形态与默认容量基准）
public enum SubscriptionPlan: String, Codable, Sendable, CaseIterable, Identifiable {
    /// Free / Google AI Plus：仅一周限额（无 5 小时滑动限额）
    case freePlus = "free_plus"
    /// Google AI Pro：5 小时滑动限额 + 一周总上限
    case pro = "pro"
    /// Google AI Ultra (5x)：5 小时 + 一周（约 5 倍 Pro 上限）
    case ultra5x = "ultra_5x"
    /// Google AI Ultra (20x)：5 小时 + 一周（约 20 倍 Pro 上限）
    case ultra20x = "ultra_20x"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .freePlus: return "Free / Plus"
        case .pro: return "Pro"
        case .ultra5x: return "Ultra 5x"
        case .ultra20x: return "Ultra 20x"
        }
    }

    public var fullLabel: String {
        switch self {
        case .freePlus: return "Free / Google AI Plus（仅周限额）"
        case .pro: return "Google AI Pro（5h + 周限额）"
        case .ultra5x: return "Google AI Ultra 5x（5h + 周限额）"
        case .ultra20x: return "Google AI Ultra 20x（5h + 周限额）"
        }
    }

    /// 是否包含 5 小时滑动限额窗口（Free / Plus 无 5 小时限额，仅按周刷新）
    public var hasFiveHourWindow: Bool {
        self != .freePlus
    }

    /// 按多时间点实测回归拟合的默认 5 小时参考容量（加权 Token 单位）
    public var defaultFiveHourBudgetUnits: Double {
        switch self {
        case .freePlus: return 0
        case .pro: return 6_200_000
        case .ultra5x: return 31_000_000
        case .ultra20x: return 124_000_000
        }
    }

    /// 按多时间点实测回归拟合的默认一周参考容量（加权 Token 单位）
    public var defaultWeeklyBudgetUnits: Double {
        switch self {
        case .freePlus: return 6_000_000
        case .pro: return 24_500_000
        case .ultra5x: return 122_500_000
        case .ultra20x: return 490_000_000
        }
    }
}

/// 状态栏常驻显示样式
public enum MenuBarStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    /// 双半圆/单圆环 + 极简任务数（空闲隐藏 0，最紧凑美观）
    case dualRingCompact = "dual_ring_compact"
    /// 图标 + 单字母额度缩写 + 任务数（如 H67 W92 · 2 或 W92）
    case dualRingSingleLetter = "dual_ring_single_letter"
    /// 纯图标（极限省空间）
    case dualRingIconOnly = "dual_ring_icon_only"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dualRingCompact:
            return "进度环 + 任务数"
        case .dualRingSingleLetter:
            return "进度环 + 百分比缩写"
        case .dualRingIconOnly:
            return "仅进度环图标"
        }
    }

    public var previewExample: String {
        switch self {
        case .dualRingCompact:
            return "◐ 2"
        case .dualRingSingleLetter:
            return "◐ H67 W92"
        case .dualRingIconOnly:
            return "◐"
        }
    }
}

/// 额度数据获取模式
public enum QuotaProviderMode: String, Codable, Sendable, CaseIterable, Identifiable {
    /// 智能模式：优先读取外部 quota.json，无文件时自动基于本地 transcript 日志实时估算剩余额度
    case autoLocal = "auto_local"
    /// 仅读取外部共享文件 ~/.antigravity-menubar/quota.json（如 CLI statusLine 桥接）
    case sharedFile = "shared_file"
    /// 定期执行用户自定义 Shell 命令并解析 stdout JSON
    case customCommand = "custom_command"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .autoLocal:
            return "智能追踪"
        case .sharedFile:
            return "本地 JSON"
        case .customCommand:
            return "自定义命令"
        }
    }

    public var subtitle: String {
        switch self {
        case .autoLocal:
            return "优先读取 quota.json；无外部文件时自动扫描本地 Antigravity 日志按套餐估算剩余额度（支持一键校准）"
        case .sharedFile:
            return "仅监听 ~/.antigravity-menubar/quota.json（适合搭配 agy CLI statusLine 桥接）"
        case .customCommand:
            return "按刷新周期执行自定义脚本并解析其输出的 JSON 额度数据"
        }
    }
}

/// 本地用量估算的套餐参考预算与手动校准锚点
public struct QuotaCalibration: Codable, Sendable, Equatable {
    /// 5 小时参考加权 Token 总预算
    public var fiveHourBudgetUnits: Double
    /// 一周参考加权 Token 总预算
    public var weeklyBudgetUnits: Double
    /// 用户手动校准的 5 小时剩余百分比（可选）
    public var anchoredFiveHourPercent: Double?
    /// 校准当下 5 小时窗口已消耗的加权单位
    public var anchoredFiveHourUsedUnits: Double?
    /// 用户手动校准的一周剩余百分比（可选）
    public var anchoredWeeklyPercent: Double?
    /// 校准当下 7 天窗口已消耗的加权单位
    public var anchoredWeeklyUsedUnits: Double?
    /// 上次校准时间
    public var calibratedAt: Date?

    public init(
        fiveHourBudgetUnits: Double = SubscriptionPlan.pro.defaultFiveHourBudgetUnits,
        weeklyBudgetUnits: Double = SubscriptionPlan.pro.defaultWeeklyBudgetUnits,
        anchoredFiveHourPercent: Double? = nil,
        anchoredFiveHourUsedUnits: Double? = nil,
        anchoredWeeklyPercent: Double? = nil,
        anchoredWeeklyUsedUnits: Double? = nil,
        calibratedAt: Date? = nil
    ) {
        self.fiveHourBudgetUnits = fiveHourBudgetUnits
        self.weeklyBudgetUnits = weeklyBudgetUnits
        self.anchoredFiveHourPercent = anchoredFiveHourPercent
        self.anchoredFiveHourUsedUnits = anchoredFiveHourUsedUnits
        self.anchoredWeeklyPercent = anchoredWeeklyPercent
        self.anchoredWeeklyUsedUnits = anchoredWeeklyUsedUnits
        self.calibratedAt = calibratedAt
    }

    public static func forPlan(_ plan: SubscriptionPlan) -> QuotaCalibration {
        QuotaCalibration(
            fiveHourBudgetUnits: plan.defaultFiveHourBudgetUnits,
            weeklyBudgetUnits: plan.defaultWeeklyBudgetUnits
        )
    }

    /// 自学习校准：根据用户输入的官方真实剩余百分比与当前窗口实际消耗量，同步反推更新专属总预算（斜率）与锚点
    public mutating func applySelfLearningCalibration(
        realFiveHourPercent: Double?,
        currentFiveHourUsedUnits: Double,
        realWeeklyPercent: Double,
        currentWeeklyUsedUnits: Double,
        now: Date = Date()
    ) {
        if let real5h = realFiveHourPercent {
            let clamped5h = min(max(real5h, 0), 100)
            let usedFraction5h = (100.0 - clamped5h) / 100.0
            if currentFiveHourUsedUnits >= 50_000 && usedFraction5h >= 0.02 && usedFraction5h <= 0.98 {
                let inferred5h = currentFiveHourUsedUnits / usedFraction5h
                fiveHourBudgetUnits = min(max(inferred5h, 1_000_000), 300_000_000)
            }
            anchoredFiveHourPercent = clamped5h
            anchoredFiveHourUsedUnits = currentFiveHourUsedUnits
        } else {
            anchoredFiveHourPercent = nil
            anchoredFiveHourUsedUnits = nil
        }

        let clampedW = min(max(realWeeklyPercent, 0), 100)
        let usedFractionW = (100.0 - clampedW) / 100.0
        if currentWeeklyUsedUnits >= 50_000 && usedFractionW >= 0.01 && usedFractionW <= 0.98 {
            let inferredW = currentWeeklyUsedUnits / usedFractionW
            weeklyBudgetUnits = min(max(inferredW, 2_000_000), 1_200_000_000)
        }
        anchoredWeeklyPercent = clampedW
        anchoredWeeklyUsedUnits = currentWeeklyUsedUnits
        calibratedAt = now
    }
}

/// 应用用户配置
public struct AppSettings: Codable, Sendable, Equatable {
    /// 用户的 Antigravity 套餐类型
    public var subscriptionPlan: SubscriptionPlan
    /// 状态栏常驻样式
    public var menuBarStyle: MenuBarStyle
    /// 额度数据源模式
    public var quotaMode: QuotaProviderMode
    /// 自定义命令（当 quotaMode == .customCommand 时生效）
    public var customQuotaCommand: String
    /// 额度刷新间隔（秒）
    public var quotaRefreshIntervalSeconds: Double
    /// 任务轮询间隔（秒）
    public var taskRefreshIntervalSeconds: Double
    /// 判定“等待批准/长时间停滞”的阈值（秒，0 表示关闭）
    public var approvalWaitThresholdSeconds: Double
    /// 任务阻塞或完成时是否发送 macOS 通知
    public var notificationsEnabled: Bool
    /// 状态栏是否显示未读完成数（当无进行中任务时显示 ✓N）
    public var showUnreadCompletedBadgeInBar: Bool
    /// 当你在 Antigravity 窗口前台查看或切回 Antigravity 时，自动将已完成任务标为已读
    public var autoMarkReadOnAntigravityFocus: Bool
    /// 本地用量校准参数
    public var calibration: QuotaCalibration

    public init(
        subscriptionPlan: SubscriptionPlan = .pro,
        menuBarStyle: MenuBarStyle = .dualRingCompact,
        quotaMode: QuotaProviderMode = .autoLocal,
        customQuotaCommand: String = "",
        quotaRefreshIntervalSeconds: Double = 15,
        taskRefreshIntervalSeconds: Double = 2,
        approvalWaitThresholdSeconds: Double = 0,
        notificationsEnabled: Bool = true,
        showUnreadCompletedBadgeInBar: Bool = true,
        autoMarkReadOnAntigravityFocus: Bool = true,
        calibration: QuotaCalibration? = nil
    ) {
        self.subscriptionPlan = subscriptionPlan
        self.menuBarStyle = menuBarStyle
        self.quotaMode = quotaMode
        self.customQuotaCommand = customQuotaCommand
        self.quotaRefreshIntervalSeconds = quotaRefreshIntervalSeconds
        self.taskRefreshIntervalSeconds = taskRefreshIntervalSeconds
        self.approvalWaitThresholdSeconds = approvalWaitThresholdSeconds
        self.notificationsEnabled = notificationsEnabled
        self.showUnreadCompletedBadgeInBar = showUnreadCompletedBadgeInBar
        self.autoMarkReadOnAntigravityFocus = autoMarkReadOnAntigravityFocus
        self.calibration = calibration ?? QuotaCalibration.forPlan(subscriptionPlan)
    }

    public static let `default` = AppSettings()

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedPlan = try c.decodeIfPresent(SubscriptionPlan.self, forKey: .subscriptionPlan)
        self.subscriptionPlan = decodedPlan ?? .pro
        self.menuBarStyle = (try? c.decodeIfPresent(MenuBarStyle.self, forKey: .menuBarStyle)) ?? .dualRingCompact
        self.quotaMode = (try? c.decodeIfPresent(QuotaProviderMode.self, forKey: .quotaMode)) ?? .autoLocal
        self.customQuotaCommand = try c.decodeIfPresent(String.self, forKey: .customQuotaCommand) ?? ""
        self.quotaRefreshIntervalSeconds = try c.decodeIfPresent(Double.self, forKey: .quotaRefreshIntervalSeconds) ?? 15
        self.taskRefreshIntervalSeconds = try c.decodeIfPresent(Double.self, forKey: .taskRefreshIntervalSeconds) ?? 2
        let decodedThreshold = try c.decodeIfPresent(Double.self, forKey: .approvalWaitThresholdSeconds) ?? 0
        // 将旧版默认 8s / 30s 启发式猜测自动迁移为 0（仅用精确确定性信号，彻底避免正常写文件/编译误报）
        self.approvalWaitThresholdSeconds = (decodedThreshold == 8 || decodedThreshold == 30) ? 0 : decodedThreshold
        self.notificationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? true
        self.showUnreadCompletedBadgeInBar = try c.decodeIfPresent(Bool.self, forKey: .showUnreadCompletedBadgeInBar) ?? true
        self.autoMarkReadOnAntigravityFocus = try c.decodeIfPresent(Bool.self, forKey: .autoMarkReadOnAntigravityFocus) ?? true

        if let existingCal = try c.decodeIfPresent(QuotaCalibration.self, forKey: .calibration) {
            // 未手动校准且仍为旧公式默认预算时，自动平滑升级至最新黄金加权公式基准
            let legacyFiveHourBudgets: Set<Double> = [2_500_000, 9_500_000, 12_500_000]
            if existingCal.calibratedAt == nil && legacyFiveHourBudgets.contains(existingCal.fiveHourBudgetUnits) {
                self.calibration = QuotaCalibration.forPlan(self.subscriptionPlan)
            } else {
                self.calibration = existingCal
            }
        } else {
            self.calibration = QuotaCalibration.forPlan(self.subscriptionPlan)
        }
    }
}
