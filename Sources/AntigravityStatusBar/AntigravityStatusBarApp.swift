import AppKit
import SwiftUI

@main
struct AntigravityStatusBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // 状态栏入口完全由 AppDelegate 中的原生 StatusBarController（NSStatusItem + NSPopover + NSMenu）托管
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var viewModel: MonitorViewModel?
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 仅常驻顶部状态栏，不显示 Dock 图标
        NSApp.setActivationPolicy(.accessory)

        let vm = MonitorViewModel()
        let controller = StatusBarController(viewModel: vm)
        self.viewModel = vm
        self.statusBarController = controller
    }
}
