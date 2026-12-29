import SwiftUI
import AppKit
import DuoLifeCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var mainWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
                self?.mainWindow = window
                window.delegate = self
                window.isMovableByWindowBackground = true
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.styleMask.insert(.fullSizeContentView)
            }
        }
    }

    @discardableResult
    func showMainWindow() -> NSWindow? {
        if let window = mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain }) {
            mainWindow = window
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return window
        }
        return nil
    }

    // 关闭红色叉叉时隐藏窗口而非真正销毁/退出应用
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    // 点击 Dock 图标时毫秒级唤醒窗口
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        _ = showMainWindow()
        return true
    }

    // 最后一个窗口关闭后不退出进程
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }
}

@main
struct DuoLifeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var dataManager = CalendarDataManager.shared
    @State private var linearManager = LinearDataManager.shared
    @State private var showingCreateSheet = false

    var body: some Scene {
        // 独立完整主窗口 (单实例)
        Window("DuoLife", id: "main-window") {
            MainView(showingCreateSheet: $showingCreateSheet)
                .environment(dataManager)
                .environment(linearManager)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1160, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建日程或待办...") {
                    openCreateSheet()
                }
                .keyboardShortcut("n", modifiers: [.command])
                .disabled(!dataManager.isAuthorized)
            }
        }
    }

    @MainActor
    private func openCreateSheet() {
        guard dataManager.isAuthorized else { return }
        let window = appDelegate.showMainWindow()
        // 已有弹窗（新建/编辑/全局搜索）打开时不重复叠加
        guard window?.attachedSheet == nil else { return }
        showingCreateSheet = true
    }
}
