import AntigravityStatusBarCore
import SwiftUI

/// 内嵌设置面板（状态栏显示风格、额度源、任务监控与接入状态）
struct SettingsSectionView: View {
    @Bindable var viewModel: MonitorViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            subscriptionPlanCard
            menuBarStyleCard
            quotaSettingsCard
            taskSettingsCard
            hookStatusCard
        }
    }

    private var subscriptionPlanCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Antigravity 订阅套餐")
                .font(.system(size: 12, weight: .semibold))

            Picker("订阅套餐", selection: $viewModel.settings.subscriptionPlan) {
                ForEach(SubscriptionPlan.allCases) { plan in
                    Text(plan.displayName).tag(plan)
                }
            }
            .pickerStyle(.segmented)

            Text(
                viewModel.settings.subscriptionPlan.hasFiveHourWindow
                    ? "\(viewModel.settings.subscriptionPlan.fullLabel)：状态栏显示双半圆进度（左 5h / 右周），可在总览页一键校准。"
                    : "\(viewModel.settings.subscriptionPlan.fullLabel)：该套餐无 5 小时额度，状态栏自动切换为完整单圆环显示本周剩余。"
            )
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 11))
    }

    private var menuBarStyleCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("顶部状态栏样式")
                .font(.system(size: 12, weight: .semibold))

            VStack(spacing: 5) {
                ForEach(MenuBarStyle.allCases) { style in
                    let selected = viewModel.settings.menuBarStyle == style
                    Button {
                        viewModel.settings.menuBarStyle = style
                    } label: {
                        HStack {
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected ? Color.accentColor : .secondary)
                                .font(.system(size: 12))
                            Text(style.title)
                                .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                            Spacer()
                            Text(style.previewExample)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.035))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }

            Text("原生透明模板图标自动适配浅色/深色状态栏：中央 A 翼，左半圆 = 5h 实时剩余，右半圆 = 一周实时剩余。")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .padding(11)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 11))
    }

    private var quotaSettingsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("额度数据源")
                .font(.system(size: 12, weight: .semibold))

            Picker("来源模式", selection: $viewModel.settings.quotaMode) {
                ForEach(QuotaProviderMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Text(viewModel.settings.quotaMode.subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if viewModel.settings.quotaMode == .customCommand {
                VStack(alignment: .leading, spacing: 5) {
                    TextField(
                        "例如：python3 ~/.antigravity-menubar/my_quota.py",
                        text: $viewModel.settings.customQuotaCommand
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))

                    Button("立即执行检查") {
                        Task { await viewModel.refreshQuota() }
                    }
                    .controlSize(.small)
                }
            }

            if viewModel.settings.quotaMode == .sharedFile {
                Button("打开数据目录（quota.json）") {
                    viewModel.openConfigDirectory()
                }
                .controlSize(.small)
            }

            HStack {
                Text("刷新频率")
                    .font(.system(size: 11))
                Spacer()
                Picker("", selection: $viewModel.settings.quotaRefreshIntervalSeconds) {
                    Text("5 秒").tag(5.0)
                    Text("15 秒").tag(15.0)
                    Text("30 秒").tag(30.0)
                    Text("60 秒").tag(60.0)
                }
                .labelsHidden()
                .frame(width: 88)
            }
        }
        .padding(11)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 11))
    }

    private var taskSettingsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("红绿灯任务监控")
                .font(.system(size: 12, weight: .semibold))

            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Strict 审批超时提醒")
                        .font(.system(size: 11))
                    Text("默认仅对明确提问与沙箱外审批报警；严格模式可按需开启")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: $viewModel.settings.approvalWaitThresholdSeconds) {
                    Text("关闭").tag(0.0)
                    Text("60 秒").tag(60.0)
                    Text("120 秒").tag(120.0)
                }
                .labelsHidden()
                .frame(width: 82)
            }

            Toggle(isOn: $viewModel.settings.notificationsEnabled) {
                Text("红灯阻塞或后台完成时发送 macOS 通知")
                    .font(.system(size: 11))
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            Toggle(isOn: $viewModel.settings.autoMarkReadOnAntigravityFocus) {
                Text("切回 Antigravity 窗口时自动将已完成任务标为已读")
                    .font(.system(size: 11))
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            Toggle(isOn: $viewModel.settings.showUnreadCompletedBadgeInBar) {
                Text("后台完成且未切回查看时，状态栏显示 ✓N")
                    .font(.system(size: 11))
            }
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .padding(11)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 11))
    }

    private var hookStatusCard: some View {
        HStack(spacing: 7) {
            Image(systemName: viewModel.isHookConfigured ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(viewModel.isHookConfigured ? .green : .orange)
            VStack(alignment: .leading, spacing: 1.5) {
                Text("Lifecycle Hook 接入状态")
                    .font(.system(size: 11, weight: .semibold))
                Text(
                    viewModel.isHookConfigured
                        ? "已连接 ~/.gemini/config/hooks.json 实时任务事件流"
                        : "未检测到 Hook 配置，请运行 scripts/install_hooks.py"
                )
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(11)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 11))
    }
}
