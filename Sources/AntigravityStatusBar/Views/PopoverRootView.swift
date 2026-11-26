import AntigravityStatusBarCore
import AppKit
import SwiftUI

/// 点击状态栏图标后展开的详细监控面板（固定顶部标题栏 + 中间自适应/滚动内容 + 固定底部栏）
struct PopoverRootView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var viewModel: MonitorViewModel
    let onPreferredHeightChange: (CGFloat) -> Void

    private var palette: ThemePalette { ThemePalette(colorScheme: colorScheme) }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider().opacity(0.65)

            if let toast = viewModel.toastMessage {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(palette.weeklyBadgeFill)
                        .font(.system(size: 11))
                    Text(toast)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(2)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(palette.weeklyBadgeFill.opacity(0.12))
                Divider().opacity(0.45)
            }

            if viewModel.activeTab == .settings {
                ScrollView(.vertical, showsIndicators: true) {
                    SettingsSectionView(viewModel: viewModel)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 11)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.tasks.count > 4 {
                ScrollView(.vertical, showsIndicators: true) {
                    overviewContent
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                overviewContent
                    .background(
                        GeometryReader { proxy in
                            Color.clear
                                .onAppear { reportOverviewHeight(contentHeight: proxy.size.height) }
                                .onChange(of: proxy.size.height) { _, newHeight in
                                    reportOverviewHeight(contentHeight: newHeight)
                                }
                        }
                    )
            }

            Divider().opacity(0.65)

            footerBar
        }
        .frame(width: 400)
        .onChange(of: viewModel.activeTab) { _, tab in
            if tab == .settings {
                onPreferredHeightChange(520)
            }
        }
        .onChange(of: viewModel.tasks.count) { _, count in
            if viewModel.activeTab == .overview && count > 4 {
                onPreferredHeightChange(540)
            }
        }
        .background {
            ZStack {
                Rectangle().fill(.regularMaterial)
                palette.popoverOverlay
            }
        }
    }

    private func reportOverviewHeight(contentHeight: CGFloat) {
        guard viewModel.activeTab == .overview else { return }
        // header (~54) + footer (~36) + dividers (2) + 可选 toast (30)
        let chromeHeight: CGFloat = viewModel.toastMessage == nil ? 92 : 122
        onPreferredHeightChange(contentHeight + chromeHeight)
    }

    private var overviewContent: some View {
        VStack(alignment: .leading, spacing: 11) {
            QuotaSectionView(
                quota: viewModel.quota,
                isRefreshing: viewModel.isRefreshingQuota,
                isCalibrated: viewModel.settings.calibration.calibratedAt != nil,
                onRefresh: { Task { await viewModel.refreshQuota() } },
                onCalibrate: { h, w in viewModel.applyQuotaCalibration(fiveHourPercent: h, weeklyPercent: w) },
                onResetCalibration: { viewModel.resetQuotaCalibration() },
                onOpenSettings: { viewModel.activeTab = .settings }
            )

            TaskListSectionView(
                tasks: viewModel.tasks,
                isHookConfigured: viewModel.isHookConfigured,
                onOpenAntigravity: { viewModel.openAntigravityApp() },
                onCopyID: { viewModel.copyToPasteboard($0, label: "会话 ID") }
            )
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            if viewModel.activeTab == .settings {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.activeTab = .overview
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                        Text("返回")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(palette.subtleChipSurface)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Text("偏好设置")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))

                Spacer()
            } else {
                AppIconHeaderBadge()

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Antigravity")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))

                        Text(viewModel.statusBarPresentation.trafficLight.label)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(trafficBadgeFill)
                            .foregroundStyle(trafficBadgeForeground)
                            .clipShape(Capsule())
                    }

                    HStack(spacing: 5) {
                        Circle()
                            .fill(viewModel.isHookConfigured ? palette.greenBar : palette.amberBar)
                            .frame(width: 6, height: 6)
                        Text(viewModel.isHookConfigured ? "Hook 实时监控中" : "Hook 未配置")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("·")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                        Text(viewModel.quota.source.displayName)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Button {
                    viewModel.refreshAllNow()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .background(palette.subtleChipSurface)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("立即刷新额度与任务状态")

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.activeTab = .settings
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .background(palette.subtleChipSurface)
                        .foregroundStyle(.primary)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("打开偏好设置")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var trafficBadgeFill: Color {
        switch viewModel.statusBarPresentation.trafficLight {
        case .red: return palette.redBadgeFill
        case .yellow: return palette.amberBadgeFill
        case .green: return palette.greenBadgeFill
        case .idle: return palette.subtleChipSurface
        }
    }

    private var trafficBadgeForeground: Color {
        viewModel.statusBarPresentation.trafficLight == .idle ? .secondary : .white
    }

    private var footerBar: some View {
        HStack(spacing: 12) {
            Button {
                viewModel.openAntigravityApp()
            } label: {
                Label("打开 Antigravity", systemImage: "arrow.up.forward.app.fill")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary.opacity(0.78))

            Button {
                viewModel.openConfigDirectory()
            } label: {
                Label("数据目录", systemImage: "folder")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            Spacer()

            Button {
                viewModel.quitApp()
            } label: {
                Label("退出", systemImage: "power")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

/// 弹窗左上角专属 App Icon 展示（直接加载应用内高质量 AppIcon 资源）
private struct AppIconHeaderBadge: View {
    var body: some View {
        Group {
            if let icon = loadAppIcon() {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
            }
        }
        .frame(width: 34, height: 34)
    }

    private func loadAppIcon() -> NSImage? {
        if let icnsURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: icnsURL) {
            return image
        }
        return NSApp.applicationIconImage
    }
}
