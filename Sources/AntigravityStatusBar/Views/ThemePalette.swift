import AntigravityStatusBarCore
import SwiftUI

/// 自适应浅色 / 深色模式的高对比语义色板（确保 WCAG AA+ 可读性，且彻底避免与蓝色壁纸融色）
struct ThemePalette {
    let colorScheme: ColorScheme

    private var isDark: Bool { colorScheme == .dark }

    // MARK: - 面板与卡片表面
    var popoverOverlay: Color {
        isDark ? Color.black.opacity(0.24) : Color.white.opacity(0.62)
    }

    var cardSurface: Color {
        isDark ? Color.white.opacity(0.075) : Color.white.opacity(0.84)
    }

    var cardBorder: Color {
        isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.09)
    }

    var subtleChipSurface: Color {
        isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.06)
    }

    var trackBackground: Color {
        isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.11)
    }

    // MARK: - 语义文字色（浅色模式下使用深饱和色，保证极高清晰度）
    var greenText: Color {
        isDark ? Color(red: 0.30, green: 0.90, blue: 0.50) : Color(red: 0.04, green: 0.48, blue: 0.21)
    }

    var greenBar: Color {
        isDark ? Color(red: 0.22, green: 0.86, blue: 0.46) : Color(red: 0.08, green: 0.64, blue: 0.30)
    }

    /// 周额度主色改用高辨识度靛紫色（避免和蓝色壁纸/系统蓝混淆）
    var weeklyText: Color {
        isDark ? Color(red: 0.67, green: 0.58, blue: 1.0) : Color(red: 0.31, green: 0.24, blue: 0.78)
    }

    var weeklyBar: Color {
        isDark ? Color(red: 0.62, green: 0.52, blue: 1.0) : Color(red: 0.39, green: 0.32, blue: 0.88)
    }

    var amberText: Color {
        isDark ? Color(red: 1.0, green: 0.76, blue: 0.25) : Color(red: 0.70, green: 0.34, blue: 0.01)
    }

    var amberBar: Color {
        isDark ? Color(red: 1.0, green: 0.68, blue: 0.14) : Color(red: 0.86, green: 0.46, blue: 0.04)
    }

    var redText: Color {
        isDark ? Color(red: 1.0, green: 0.42, blue: 0.40) : Color(red: 0.76, green: 0.11, blue: 0.14)
    }

    var redBar: Color {
        isDark ? Color(red: 1.0, green: 0.35, blue: 0.33) : Color(red: 0.86, green: 0.17, blue: 0.19)
    }

    // MARK: - 实心高对比徽标底色（配纯白粗字，绝不模糊）
    var greenBadgeFill: Color {
        isDark ? Color(red: 0.11, green: 0.58, blue: 0.29) : Color(red: 0.07, green: 0.55, blue: 0.25)
    }

    var amberBadgeFill: Color {
        isDark ? Color(red: 0.76, green: 0.46, blue: 0.03) : Color(red: 0.78, green: 0.41, blue: 0.02)
    }

    var redBadgeFill: Color {
        isDark ? Color(red: 0.82, green: 0.18, blue: 0.20) : Color(red: 0.80, green: 0.14, blue: 0.17)
    }

    var weeklyBadgeFill: Color {
        isDark ? Color(red: 0.40, green: 0.33, blue: 0.82) : Color(red: 0.34, green: 0.27, blue: 0.80)
    }

    // MARK: - 额度窗口语义映射
    func fiveHourTextColor(_ severity: QuotaSeverity?) -> Color {
        switch severity {
        case .critical: return redText
        case .warning: return amberText
        case .healthy, .none: return greenText
        }
    }

    func fiveHourBarColor(_ severity: QuotaSeverity?) -> Color {
        switch severity {
        case .critical: return redBar
        case .warning: return amberBar
        case .healthy, .none: return greenBar
        }
    }

    func weeklyTextColor(_ severity: QuotaSeverity?) -> Color {
        switch severity {
        case .critical: return redText
        case .warning: return amberText
        case .healthy, .none: return weeklyText
        }
    }

    func weeklyBarColor(_ severity: QuotaSeverity?) -> Color {
        switch severity {
        case .critical: return redBar
        case .warning: return amberBar
        case .healthy, .none: return weeklyBar
        }
    }

    func taskBadgeFill(_ status: AgentTaskStatus) -> Color {
        switch status {
        case .blocked: return redBadgeFill
        case .running: return amberBadgeFill
        case .completed: return greenBadgeFill
        }
    }

    func taskAccentText(_ status: AgentTaskStatus) -> Color {
        switch status {
        case .blocked: return redText
        case .running: return amberText
        case .completed: return greenText
        }
    }

    func taskOrbColor(_ status: AgentTaskStatus) -> Color {
        switch status {
        case .blocked: return redBar
        case .running: return Color(red: 0.96, green: 0.68, blue: 0.05)
        case .completed: return greenBar
        }
    }
}
