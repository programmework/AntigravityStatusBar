import AntigravityStatusBarCore
import AppKit
import Observation
import SwiftUI

/// 原生 AppKit 状态栏控制器：
/// - 左键单击：弹出自适应高度的 NSPopover 详细监控面板
/// - 右键单击（或 Control+左键）：弹出原生 NSMenu 快捷菜单（打开 / 刷新 / 偏好设置 / 退出）
@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let viewModel: MonitorViewModel
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private var hostingController: NSHostingController<PopoverRootView>!
    private let contextMenu: NSMenu

    private var currentPopoverHeight: CGFloat = 380

    init(viewModel: MonitorViewModel) {
        self.viewModel = viewModel
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        self.contextMenu = NSMenu()
        super.init()

        setupStatusButton()
        setupContextMenu()
        setupPopover()
        updateStatusButtonAppearance()
        observeViewModel()
    }

    // MARK: - 初始化

    private func setupStatusButton() {
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageLeft
        button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        button.target = self
        button.action = #selector(handleStatusButtonClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func setupContextMenu() {
        contextMenu.autoenablesItems = false

        let openItem = NSMenuItem(
            title: "打开 Antigravity",
            action: #selector(menuOpenAntigravity),
            keyEquivalent: ""
        )
        openItem.target = self
        openItem.image = NSImage(systemSymbolName: "arrow.up.forward.app", accessibilityDescription: nil)
        contextMenu.addItem(openItem)

        let refreshItem = NSMenuItem(
            title: "立即刷新额度与状态",
            action: #selector(menuRefreshNow),
            keyEquivalent: "r"
        )
        refreshItem.target = self
        refreshItem.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        contextMenu.addItem(refreshItem)

        let settingsItem = NSMenuItem(
            title: "偏好设置…",
            action: #selector(menuOpenSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
        contextMenu.addItem(settingsItem)

        contextMenu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "退出 Antigravity 状态栏",
            action: #selector(menuQuitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        quitItem.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        contextMenu.addItem(quitItem)
    }

    private func setupPopover() {
        let rootView = PopoverRootView(
            viewModel: viewModel,
            onPreferredHeightChange: { [weak self] newHeight in
                self?.applyPopoverHeight(newHeight)
            }
        )
        let controller = NSHostingController(rootView: rootView)
        hostingController = controller

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = controller
        popover.contentSize = NSSize(width: 400, height: currentPopoverHeight)
    }

    // MARK: - 响应式监听 @Observable ViewModel

    private func observeViewModel() {
        withObservationTracking {
            _ = viewModel.statusBarPresentation
            _ = viewModel.activeTab
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.updateStatusButtonAppearance()
                if self.viewModel.activeTab == .settings {
                    self.applyPopoverHeight(520)
                }
                self.observeViewModel()
            }
        }
    }

    private func updateStatusButtonAppearance() {
        guard let button = statusItem.button else { return }
        let presentation = viewModel.statusBarPresentation
        button.image = DualSemiRingIconRenderer.render(presentation: presentation)
        button.title = presentation.titleText.isEmpty ? "" : " \(presentation.titleText)"
        button.toolTip = buildTooltip(presentation: presentation)
    }

    private func buildTooltip(presentation: StatusBarPresentation) -> String {
        var parts: [String] = ["Antigravity 状态监控"]
        if let five = presentation.fiveHourPercent {
            parts.append("5h 剩余 \(Int(five.rounded()))%")
        }
        if let week = presentation.weeklyPercent {
            parts.append("周剩余 \(Int(week.rounded()))%")
        }
        if presentation.blockedCount > 0 {
            parts.append("阻塞 \(presentation.blockedCount)")
        } else if presentation.runningCount > 0 {
            parts.append("执行中 \(presentation.runningCount)")
        }
        return parts.joined(separator: " · ")
    }

    private func applyPopoverHeight(_ rawHeight: CGFloat) {
        let clamped = min(max(rawHeight.rounded(.up), 260), 560)
        guard abs(clamped - currentPopoverHeight) >= 2 else { return }
        currentPopoverHeight = clamped
        popover.contentSize = NSSize(width: 400, height: clamped)
    }

    // MARK: - 鼠标事件处理（区分左键与右键）

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }

        let isRightClick = event.type == .rightMouseUp
            || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))

        if isRightClick {
            if popover.isShown {
                popover.performClose(nil)
            }
            // 使用原生弹出菜单显示在状态栏按钮正下方
            statusItem.menu = contextMenu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        // 每次打开前确保刷新状态，且若之前停留在设置页可根据需要保持或复位
        viewModel.refreshTasks()
        popover.contentSize = NSSize(width: 400, height: currentPopoverHeight)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    // MARK: - NSPopoverDelegate

    func popoverDidClose(_ notification: Notification) {
        // 关闭弹窗后自动复位到总览页，下次点击状态栏永远直接看到实时状态
        if viewModel.activeTab != .overview {
            viewModel.activeTab = .overview
        }
    }

    // MARK: - 右键快捷菜单响应

    @objc private func menuOpenAntigravity() {
        viewModel.openAntigravityApp()
    }

    @objc private func menuRefreshNow() {
        viewModel.refreshAllNow()
    }

    @objc private func menuOpenSettings() {
        viewModel.activeTab = .settings
        applyPopoverHeight(520)
        if !popover.isShown {
            showPopover()
        }
    }

    @objc private func menuQuitApp() {
        viewModel.quitApp()
    }
}
