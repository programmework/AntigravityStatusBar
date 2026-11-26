import AntigravityStatusBarCore
import SwiftUI

/// 双半圆可视化仪表盘 + 5 小时 / 一周剩余额度卡片 + 一键校准 + 模型分组明细（高对比色板）
struct QuotaSectionView: View {
    @Environment(\.colorScheme) private var colorScheme

    let quota: QuotaSnapshot
    let isRefreshing: Bool
    let isCalibrated: Bool
    let onRefresh: () -> Void
    let onCalibrate: (Double?, Double) -> Void
    let onResetCalibration: () -> Void
    let onOpenSettings: () -> Void

    @State private var showCalibrationEditor = false
    @State private var showModelBreakdown = true
    @State private var draftFiveHour: Double = 80
    @State private var draftWeekly: Double = 70

    private var palette: ThemePalette { ThemePalette(colorScheme: colorScheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 6) {
                Text("实时额度仪表盘")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.secondary)

                if let tier = quota.planTier, !tier.isEmpty {
                    Text(tier)
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(sourceBadgeColor.opacity(0.14))
                        .foregroundStyle(sourceBadgeColor)
                        .clipShape(Capsule())
                }

                Spacer()

                if quota.source == .localTranscript {
                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                            draftFiveHour = quota.fiveHour?.remainingPercent ?? 80
                            draftWeekly = quota.weekly?.remainingPercent ?? 70
                            showCalibrationEditor.toggle()
                        }
                    } label: {
                        Label(showCalibrationEditor ? "收起" : "校准", systemImage: "tuningfork")
                            .font(.system(size: 10.5, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(palette.subtleChipSurface)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("对照 Antigravity 客户端实际剩余比例校准本地追踪锚点")
                }

                if isRefreshing {
                    ProgressView()
                        .controlSize(.mini)
                }
            }

            if quota.hasQuotaData {
                VStack(spacing: 11) {
                    HStack(spacing: 13) {
                        DualSemiRingHeroGauge(
                            fiveHourPercent: quota.fiveHour?.remainingPercent,
                            weeklyPercent: quota.weekly?.remainingPercent,
                            palette: palette
                        )
                        .frame(width: 66, height: 66)

                        VStack(spacing: 9) {
                            if quota.fiveHour != nil {
                                CompactQuotaBarRow(
                                    shortCode: "H",
                                    title: "5 小时剩余",
                                    window: quota.fiveHour,
                                    badgeFill: fiveHourBadgeFill,
                                    barColor: palette.fiveHourBarColor(quota.fiveHour?.severity),
                                    textColor: palette.fiveHourTextColor(quota.fiveHour?.severity),
                                    trackColor: palette.trackBackground
                                )
                            }
                            CompactQuotaBarRow(
                                shortCode: "W",
                                title: "一周剩余",
                                window: quota.weekly,
                                badgeFill: weeklyBadgeFill,
                                barColor: palette.weeklyBarColor(quota.weekly?.severity),
                                textColor: palette.weeklyTextColor(quota.weekly?.severity),
                                trackColor: palette.trackBackground
                            )
                        }
                    }

                    if showCalibrationEditor {
                        calibrationPanel
                    }

                    if !quota.modelGroups.isEmpty || quota.aiCreditsRemaining != nil {
                        Divider().opacity(0.5)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        showModelBreakdown.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: showModelBreakdown ? "chevron.down" : "chevron.right")
                                            .font(.system(size: 9, weight: .bold))
                                        Text("模型组用量分布（\(quota.modelGroups.count)）")
                                            .font(.system(size: 10.5, weight: .semibold))
                                    }
                                    .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)

                                Spacer()

                                if let credits = quota.aiCreditsRemaining {
                                    Label("AI Credits \(Int(credits.rounded()))", systemImage: "bolt.circle.fill")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                } else {
                                    Text("更新于 \(formattedUpdatedTime)")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }

                            if showModelBreakdown {
                                VStack(spacing: 5.5) {
                                    ForEach(quota.modelGroups) { group in
                                        ModelGroupQuotaRow(group: group, palette: palette)
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }
                    }
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(palette.cardSurface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(palette.cardBorder, lineWidth: 0.75)
                        )
                )
            } else {
                unavailableCard
            }
        }
    }

    private var calibrationPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().opacity(0.5)
            Text("对照 Antigravity 客户端设置里的剩余百分比输入校准值，后续对话自动实时扣减：")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                if quota.fiveHour != nil {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("5 小时 (H)")
                                .font(.system(size: 10, weight: .semibold))
                            Spacer()
                            Text("\(Int(draftFiveHour.rounded()))%")
                                .font(.system(size: 11, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(palette.greenText)
                        }
                        Slider(value: $draftFiveHour, in: 0...100, step: 1)
                            .controlSize(.mini)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("一周 (W)")
                            .font(.system(size: 10, weight: .semibold))
                        Spacer()
                        Text("\(Int(draftWeekly.rounded()))%")
                            .font(.system(size: 11, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(palette.weeklyText)
                    }
                    Slider(value: $draftWeekly, in: 0...100, step: 1)
                        .controlSize(.mini)
                }
            }

            HStack(spacing: 8) {
                Button("保存校准") {
                    onCalibrate(quota.fiveHour != nil ? draftFiveHour : nil, draftWeekly)
                    withAnimation { showCalibrationEditor = false }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)

                if isCalibrated {
                    Button("清除校准") {
                        onResetCalibration()
                        withAnimation { showCalibrationEditor = false }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                Spacer()
            }
        }
    }

    private var unavailableCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(quota.errorMessage ?? "当前未获取到额度数据")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button("前往设置数据源") { onOpenSettings() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button("重试") { onRefresh() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.cardSurface)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(palette.cardBorder, lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var sourceBadgeColor: Color {
        switch quota.source {
        case .sharedFile, .customCommand: return palette.greenText
        case .localTranscript: return palette.weeklyText
        case .demo: return .purple
        case .unavailable: return .secondary
        }
    }

    private var fiveHourBadgeFill: Color {
        switch quota.fiveHour?.severity {
        case .critical: return palette.redBadgeFill
        case .warning: return palette.amberBadgeFill
        case .healthy, .none: return palette.greenBadgeFill
        }
    }

    private var weeklyBadgeFill: Color {
        switch quota.weekly?.severity {
        case .critical: return palette.redBadgeFill
        case .warning: return palette.amberBadgeFill
        case .healthy, .none: return palette.weeklyBadgeFill
        }
    }

    private var formattedUpdatedTime: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: quota.updatedAt)
    }
}

/// 面板内高清仪表盘（Pro/Ultra 双半圆：左=5h 右=周；Free/Plus 单满圆：仅一周）
private struct DualSemiRingHeroGauge: View {
    let fiveHourPercent: Double?
    let weeklyPercent: Double?
    let palette: ThemePalette

    private var isWeeklyOnly: Bool {
        fiveHourPercent == nil && weeklyPercent != nil
    }

    var body: some View {
        ZStack {
            if isWeeklyOnly, let week = weeklyPercent {
                Circle()
                    .stroke(palette.trackBackground, lineWidth: 6.8)
                Circle()
                    .trim(from: 0, to: CGFloat(max(0.02, min(week / 100.0, 1.0))))
                    .stroke(rightBarColor(week), style: StrokeStyle(lineWidth: 6.8, lineCap: .round))
                    .rotationEffect(.degrees(-90))

                VStack(spacing: 1) {
                    Text("W")
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                    Text("\(Int(week.rounded()))%")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(rightTextColor(week))
                        .monospacedDigit()
                }
            } else {
                SemiArcShape(isLeft: true, fraction: 1.0)
                    .stroke(palette.trackBackground, style: StrokeStyle(lineWidth: 6.8, lineCap: .round))
                if let five = fiveHourPercent {
                    SemiArcShape(isLeft: true, fraction: max(0.02, five / 100.0))
                        .stroke(leftBarColor(five), style: StrokeStyle(lineWidth: 6.8, lineCap: .round))
                }

                SemiArcShape(isLeft: false, fraction: 1.0)
                    .stroke(palette.trackBackground, style: StrokeStyle(lineWidth: 6.8, lineCap: .round))
                if let week = weeklyPercent {
                    SemiArcShape(isLeft: false, fraction: max(0.02, week / 100.0))
                        .stroke(rightBarColor(week), style: StrokeStyle(lineWidth: 6.8, lineCap: .round))
                }

                VStack(spacing: 1) {
                    Text("H · W")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 1) {
                        Text(fiveHourPercent.map { "\(Int($0.rounded()))" } ?? "--")
                            .foregroundStyle(leftTextColor(fiveHourPercent ?? 100))
                        Text("/")
                            .foregroundStyle(.secondary)
                        Text(weeklyPercent.map { "\(Int($0.rounded()))" } ?? "--")
                            .foregroundStyle(rightTextColor(weeklyPercent ?? 100))
                    }
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                }
            }
        }
        .padding(4)
    }

    private func leftBarColor(_ pct: Double) -> Color {
        if pct <= 15 { return palette.redBar }
        if pct <= 35 { return palette.amberBar }
        return palette.greenBar
    }

    private func leftTextColor(_ pct: Double) -> Color {
        if pct <= 15 { return palette.redText }
        if pct <= 35 { return palette.amberText }
        return palette.greenText
    }

    private func rightBarColor(_ pct: Double) -> Color {
        if pct <= 15 { return palette.redBar }
        if pct <= 35 { return palette.amberBar }
        return palette.weeklyBar
    }

    private func rightTextColor(_ pct: Double) -> Color {
        if pct <= 15 { return palette.redText }
        if pct <= 35 { return palette.amberText }
        return palette.weeklyText
    }
}

private struct SemiArcShape: Shape {
    let isLeft: Bool
    let fraction: Double

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2.0
        let gap: Double = 14
        let span: Double = 180 - gap * 2
        let clamped = min(max(fraction, 0), 1)

        var path = Path()
        if isLeft {
            let start = Angle.degrees(90 + gap)
            let end = Angle.degrees(90 + gap + span * clamped)
            path.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
        } else {
            let start = Angle.degrees(90 - gap)
            let end = Angle.degrees(90 - gap - span * clamped)
            path.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: true)
        }
        return path
    }
}

private struct CompactQuotaBarRow: View {
    let shortCode: String
    let title: String
    let window: QuotaWindow?
    let badgeFill: Color
    let barColor: Color
    let textColor: Color
    let trackColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3.5) {
            HStack(alignment: .firstTextBaseline, spacing: 5.5) {
                Text(shortCode)
                    .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                    .frame(width: 16, height: 16)
                    .background(badgeFill)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 4.5))

                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))

                Spacer()

                if let window {
                    Text("\(window.roundedPercent)%")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(textColor)
                        .monospacedDigit()
                } else {
                    Text("--")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(.tertiary)
                }
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(trackColor)
                    if let window {
                        Capsule()
                            .fill(barColor)
                            .frame(width: max(4, proxy.size.width * CGFloat(window.remainingPercent / 100.0)))
                    }
                }
            }
            .frame(height: 5.5)

            HStack(spacing: 4) {
                Text(window?.detailText ?? "暂无记录")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if let reset = window?.formattedResetCountdown() {
                    Text(reset)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

private struct ModelGroupQuotaRow: View {
    let group: ModelGroupQuota
    let palette: ThemePalette

    var body: some View {
        HStack(spacing: 8) {
            Text(group.name)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
            if let detail = group.detailText {
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.trackBackground)
                    Capsule()
                        .fill(barColor)
                        .frame(width: max(3, proxy.size.width * CGFloat(group.remainingPercent / 100.0)))
                }
            }
            .frame(width: 66, height: 5)
            Text("\(group.roundedPercent)%")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .monospacedDigit()
                .frame(width: 34, alignment: .trailing)
                .foregroundStyle(textColor)
        }
    }

    private var barColor: Color {
        if group.remainingPercent <= 15 { return palette.redBar }
        if group.remainingPercent <= 35 { return palette.amberBar }
        return palette.greenBar
    }

    private var textColor: Color {
        if group.remainingPercent <= 15 { return palette.redText }
        if group.remainingPercent <= 35 { return palette.amberText }
        return palette.greenText
    }
}
