import AntigravityStatusBarCore
import SwiftUI

/// 高对比红绿灯任务监控面板（红=阻塞呼吸脉冲、黄=执行中慢呼吸、绿=已完成常亮）
struct TaskListSectionView: View {
    @Environment(\.colorScheme) private var colorScheme

    let tasks: [AgentTaskItem]
    let isHookConfigured: Bool
    let onOpenAntigravity: () -> Void
    let onCopyID: (String) -> Void

    enum StatusFilter: String, CaseIterable {
        case all = "全部"
        case blocked = "阻塞"
        case running = "执行中"
        case completed = "已完成"
    }

    @State private var selectedFilter: StatusFilter = .all
    @State private var expandedTaskIDs: Set<String> = []

    private var palette: ThemePalette { ThemePalette(colorScheme: colorScheme) }
    private var blockedCount: Int { tasks.filter { $0.status == .blocked }.count }
    private var runningCount: Int { tasks.filter { $0.status == .running }.count }
    private var completedCount: Int { tasks.filter { $0.status == .completed }.count }

    private var filteredTasks: [AgentTaskItem] {
        switch selectedFilter {
        case .all: return tasks
        case .blocked: return tasks.filter { $0.status == .blocked }
        case .running: return tasks.filter { $0.status == .running }
        case .completed: return tasks.filter { $0.status == .completed }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            headerRow

            if !tasks.isEmpty {
                filterBar
            }

            if filteredTasks.isEmpty {
                emptyStateCard
            } else {
                VStack(spacing: 6) {
                    ForEach(filteredTasks) { task in
                        TrafficLightTaskCard(
                            task: task,
                            palette: palette,
                            isExpanded: expandedTaskIDs.contains(task.id),
                            onToggleExpand: { toggleExpand(task.id) },
                            onOpenAntigravity: onOpenAntigravity,
                            onCopyID: { onCopyID(task.conversationId) }
                        )
                    }
                }
            }
        }
    }

    private var headerRow: some View {
        HStack(spacing: 6) {
            Text("任务红绿灯")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(.secondary)

            Text("\(tasks.count)")
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(palette.subtleChipSurface)
                .clipShape(Capsule())
                .monospacedDigit()

            Spacer()

            Text("近 24 小时未读")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
    }

    private var filterBar: some View {
        HStack(spacing: 6) {
            filterChip(.all, count: tasks.count, dotColor: nil)
            filterChip(.blocked, count: blockedCount, dotColor: palette.redBar)
            filterChip(.running, count: runningCount, dotColor: Color(red: 0.96, green: 0.68, blue: 0.05))
            filterChip(.completed, count: completedCount, dotColor: palette.greenBar)
            Spacer()
        }
    }

    private func filterChip(_ filter: StatusFilter, count: Int, dotColor: Color?) -> some View {
        let isSelected = selectedFilter == filter
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedFilter = filter
            }
        } label: {
            HStack(spacing: 4) {
                if let dotColor {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6.5, height: 6.5)
                }
                Text("\(filter.rawValue) \(count)")
                    .font(.system(size: 10.5, weight: isSelected ? .bold : .medium))
                    .monospacedDigit()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(isSelected ? palette.cardSurface : palette.subtleChipSurface)
            .overlay(
                Capsule().strokeBorder(
                    isSelected ? palette.weeklyBadgeFill.opacity(0.6) : palette.cardBorder,
                    lineWidth: isSelected ? 1.0 : 0.5
                )
            )
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var emptyStateCard: some View {
        HStack(spacing: 10) {
            TrafficLightOrb(status: .completed, palette: palette, isDimmed: true)
                .frame(width: 16, height: 16)

            VStack(alignment: .leading, spacing: 2) {
                Text(tasks.isEmpty ? "当前无活跃任务" : "当前筛选下无任务")
                    .font(.system(size: 12, weight: .semibold))

                if !isHookConfigured {
                    Text("未检测到 ~/.gemini/config/hooks.json，请运行 scripts/install_hooks.py")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(palette.cardSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(palette.cardBorder, lineWidth: 0.75)
                )
        )
    }

    private func toggleExpand(_ id: String) {
        withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
            if expandedTaskIDs.contains(id) {
                expandedTaskIDs.remove(id)
            } else {
                expandedTaskIDs.insert(id)
            }
        }
    }
}

/// 呼吸交通灯圆珠（红灯双圈呼吸脉冲、黄灯柔和慢呼吸、绿灯常亮）
private struct TrafficLightOrb: View {
    let status: AgentTaskStatus
    let palette: ThemePalette
    var isDimmed: Bool = false

    @State private var pulse = false

    var body: some View {
        let orbColor = palette.taskOrbColor(status)
        ZStack {
            if !isDimmed && status == .blocked {
                Circle()
                    .stroke(orbColor.opacity(pulse ? 0.0 : 0.72), lineWidth: 2)
                    .frame(width: pulse ? 22 : 11, height: pulse ? 22 : 11)
            } else if !isDimmed && status == .running {
                Circle()
                    .fill(orbColor.opacity(pulse ? 0.36 : 0.14))
                    .frame(width: pulse ? 18 : 13, height: pulse ? 18 : 13)
            }

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white.opacity(isDimmed ? 0.15 : 0.55),
                            isDimmed ? orbColor.opacity(0.28) : orbColor
                        ],
                        center: .topLeading,
                        startRadius: 1,
                        endRadius: 8
                    )
                )
                .frame(width: 11, height: 11)
                .overlay(
                    Circle().strokeBorder(Color.black.opacity(0.14), lineWidth: 0.5)
                )
                .shadow(color: isDimmed ? .clear : orbColor.opacity(0.45), radius: 3)
        }
        .onAppear {
            guard !isDimmed else { return }
            if status == .blocked {
                withAnimation(.easeOut(duration: 1.15).repeatForever(autoreverses: false)) {
                    pulse = true
                }
            } else if status == .running {
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
        }
    }
}

/// 紧凑高对比任务红绿灯卡片（未展开仅展示：红绿灯 + 会话名 + 状态 + 时间）
private struct TrafficLightTaskCard: View {
    let task: AgentTaskItem
    let palette: ThemePalette
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onOpenAntigravity: () -> Void
    let onCopyID: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 9) {
                TrafficLightOrb(status: task.status, palette: palette)
                    .frame(width: 18, height: 18)

                VStack(alignment: .leading, spacing: 3) {
                    // 第一行：精炼会话名 + 状态胶囊
                    HStack(alignment: .center, spacing: 6) {
                        Text(task.title)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(isExpanded ? 3 : 1)

                        Spacer(minLength: 4)

                        Text(statusPillTitle)
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(palette.taskBadgeFill(task.status))
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 4.5))
                    }

                    // 第二行：仅时间（阻塞时简短附原因）+ 展开指示箭头
                    HStack(spacing: 6) {
                        if task.status == .blocked, let detail = task.blockDetail, !detail.isEmpty {
                            Text(detail)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.redText)
                                .lineLimit(1)
                            Text("·")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }

                        Text("\(task.formattedDuration()) · \(task.formattedElapsed())")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()

                        Spacer(minLength: 4)

                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                onToggleExpand()
            }

            if isExpanded {
                Divider()
                    .opacity(0.5)
                    .padding(.vertical, 7)

                VStack(alignment: .leading, spacing: 5.5) {
                    HStack(spacing: 8) {
                        Label(task.friendlyModelName, systemImage: "cpu")
                        Label(task.workspaceDisplayName, systemImage: "folder")
                        if task.stepCount > 0 {
                            Text("\(task.stepCount)步")
                        }
                    }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                    if let blockDetail = task.blockDetail, !blockDetail.isEmpty {
                        detailBlock(title: "阻塞原因", text: blockDetail, color: palette.redText)
                    }

                    if let lastError = task.lastError, !lastError.isEmpty {
                        detailBlock(title: "最近错误输出", text: lastError, color: palette.redText)
                    }

                    if task.totalTokens > 0 || task.totalCacheReadTokens > 0 {
                        HStack(spacing: 8) {
                            tokenPill("输入", TokenFormatter.compact(task.totalInputTokens))
                            tokenPill("缓存命中", TokenFormatter.compact(task.totalCacheReadTokens))
                            tokenPill("输出", TokenFormatter.compact(task.totalOutputTokens))
                        }
                    }

                    HStack(spacing: 8) {
                        Text("ID: \(task.conversationId.prefix(16))…")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)

                        Spacer()

                        Button("复制 ID") { onCopyID() }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)

                        Button("切到 Antigravity") { onOpenAntigravity() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                    }
                    .padding(.top, 1)
                }
                .padding(.leading, 27)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(palette.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(borderColor, lineWidth: task.status == .blocked ? 1.1 : 0.7)
        )
    }

    private func detailBlock(title: String, text: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(title)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.system(size: 10.5))
                .foregroundStyle(color)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func tokenPill(_ label: String, _ value: String) -> some View {
        HStack(spacing: 3) {
            Text(label)
                .foregroundStyle(.secondary)
            Text(value)
                .fontWeight(.bold)
                .foregroundStyle(.primary)
                .monospacedDigit()
        }
        .font(.system(size: 9.5))
        .padding(.horizontal, 6.5)
        .padding(.vertical, 2.5)
        .background(palette.subtleChipSurface)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private var statusPillTitle: String {
        switch task.status {
        case .blocked:
            return task.blockReason?.displayLabel ?? "阻塞"
        case .running:
            return "执行中"
        case .completed:
            return "已完成"
        }
    }

    private var borderColor: Color {
        switch task.status {
        case .blocked: return palette.redBar.opacity(0.65)
        case .running: return palette.amberBar.opacity(0.50)
        case .completed: return palette.greenBar.opacity(0.42)
        }
    }
}
