import Foundation

/// 交通灯主状态（参考红绿灯直觉：红=阻塞、黄=执行中、绿=已完成未读、灰=空闲）
public enum TrafficLightState: String, Sendable, Equatable {
    case red
    case yellow
    case green
    case idle

    public var label: String {
        switch self {
        case .red: return "有任务阻塞"
        case .yellow: return "任务执行中"
        case .green: return "有未读完成"
        case .idle: return "全部空闲"
        }
    }
}

/// 状态栏常驻展示模型（驱动双半圆环绘制与极简文字）
public struct StatusBarPresentation: Sendable, Equatable {
    /// 左半圆：5 小时剩余百分比（0...100，nil 表示暂无数据）
    public let fiveHourPercent: Double?
    /// 右半圆：一周剩余百分比（0...100，nil 表示暂无数据）
    public let weeklyPercent: Double?
    /// 圆心红绿灯状态
    public let trafficLight: TrafficLightState
    /// 图标右侧紧凑文字（可能为空字符串，例如纯图标模式）
    public let titleText: String
    /// 任务计数明细
    public let runningCount: Int
    public let blockedCount: Int
    public let unreadCompletedCount: Int

    public var activeTaskCount: Int {
        runningCount + blockedCount
    }

    public var totalVisibleCount: Int {
        runningCount + blockedCount + unreadCompletedCount
    }

    public init(
        fiveHourPercent: Double?,
        weeklyPercent: Double?,
        trafficLight: TrafficLightState,
        titleText: String,
        runningCount: Int,
        blockedCount: Int,
        unreadCompletedCount: Int
    ) {
        self.fiveHourPercent = fiveHourPercent
        self.weeklyPercent = weeklyPercent
        self.trafficLight = trafficLight
        self.titleText = titleText
        self.runningCount = runningCount
        self.blockedCount = blockedCount
        self.unreadCompletedCount = unreadCompletedCount
    }
}

public enum StatusBarFormatter {
    public static func makePresentation(
        quota: QuotaSnapshot,
        tasks: [AgentTaskItem],
        style: MenuBarStyle = .dualRingCompact,
        showUnreadCompletedBadge: Bool = true
    ) -> StatusBarPresentation {
        let runningCount = tasks.filter { $0.status == .running }.count
        let blockedCount = tasks.filter { $0.status == .blocked }.count
        let unreadCompletedCount = tasks.filter { $0.status == .completed && $0.isUnread }.count
        let activeCount = runningCount + blockedCount

        let trafficLight: TrafficLightState
        if blockedCount > 0 {
            trafficLight = .red
        } else if runningCount > 0 {
            trafficLight = .yellow
        } else if unreadCompletedCount > 0 {
            trafficLight = .green
        } else {
            trafficLight = .idle
        }

        let taskBadge: String = {
            if blockedCount > 0 {
                return "\(activeCount)·!\(blockedCount)"
            } else if activeCount > 0 {
                return "\(activeCount)"
            } else if showUnreadCompletedBadge && unreadCompletedCount > 0 {
                return "✓\(unreadCompletedCount)"
            } else {
                return ""
            }
        }()

        let titleText: String
        switch style {
        case .dualRingCompact:
            // 极省空间：空闲/已读归零时不显示 0，大于 0 才显示计数
            titleText = taskBadge

        case .dualRingSingleLetter:
            // 单字母缩写：支持双限额（H67 W92）以及仅周限额套餐（W92）
            var quotaParts: [String] = []
            if let five = quota.fiveHour {
                quotaParts.append("H\(five.roundedPercent)")
            }
            if let week = quota.weekly {
                quotaParts.append("W\(week.roundedPercent)")
            }
            let quotaText = quotaParts.isEmpty ? "--" : quotaParts.joined(separator: " ")
            titleText = taskBadge.isEmpty ? quotaText : "\(quotaText) · \(taskBadge)"

        case .dualRingIconOnly:
            titleText = ""
        }

        return StatusBarPresentation(
            fiveHourPercent: quota.fiveHour?.remainingPercent,
            weeklyPercent: quota.weekly?.remainingPercent,
            trafficLight: trafficLight,
            titleText: titleText,
            runningCount: runningCount,
            blockedCount: blockedCount,
            unreadCompletedCount: unreadCompletedCount
        )
    }
}
