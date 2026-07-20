import SwiftUI
import AppKit

@main
struct WeChatReplyAssistantApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings { SettingsView(model: delegate.model) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = AssistantModel()
    private var panel: NSPanel?
    private var timer: Timer?
    private var chatMonitor: ChatMonitor?
    private var isProgrammaticMove = false
    private var hasManualPosition = UserDefaults.standard.bool(forKey: "hasManualPanelPosition")
    private var isProgrammaticResize = false
    private var hasManualWidth = UserDefaults.standard.bool(forKey: "hasManualPanelWidth")

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        showPanel()
        AccessibilityService.requestPermission()
        chatMonitor = ChatMonitor(model: model)
        chatMonitor?.start()
        timer = .scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.positionPanel() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.saveCurrentChatProfile()
    }

    private func showPanel() {
        let content = SuggestionPanel(model: model)
        let panel = AssistantPanel(
            contentRect: NSRect(x: 300, y: 180, width: 720, height: 150),
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.minSize = NSSize(width: 520, height: 150)
        panel.maxSize = NSSize(width: 1400, height: 320)
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: content)
        if hasManualPosition {
            let x = UserDefaults.standard.double(forKey: "panelPositionX")
            let y = UserDefaults.standard.double(forKey: "panelPositionY")
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }
        panel.orderFrontRegardless()
        self.panel = panel
    }

    private func positionPanel() {
        guard let panel else { return }
        let weChatFrame = AccessibilityService.weChatWindowFrame()
        let automaticWidth = weChatFrame.map { min(max($0.width - 450, 520), 820) } ?? panel.frame.width
        let savedWidth = UserDefaults.standard.double(forKey: "manualPanelWidth")
        let width = hasManualWidth && savedWidth > 0 ? min(max(savedWidth, 520), 1400) : automaticWidth
        isProgrammaticResize = true
        panel.setContentSize(NSSize(width: width, height: model.isExpanded ? 270 : 150))
        isProgrammaticResize = false
        guard !hasManualPosition, let frame = weChatFrame else { return }
        isProgrammaticMove = true
        panel.setFrameOrigin(NSPoint(x: frame.maxX - width - 22, y: frame.minY + 54))
        isProgrammaticMove = false
    }

    func windowDidMove(_ notification: Notification) {
        guard !isProgrammaticMove, let panel else { return }
        hasManualPosition = true
        UserDefaults.standard.set(true, forKey: "hasManualPanelPosition")
        UserDefaults.standard.set(panel.frame.origin.x, forKey: "panelPositionX")
        UserDefaults.standard.set(panel.frame.origin.y, forKey: "panelPositionY")
    }

    func windowDidResize(_ notification: Notification) {
        guard !isProgrammaticResize, let panel else { return }
        hasManualWidth = true
        UserDefaults.standard.set(true, forKey: "hasManualPanelWidth")
        UserDefaults.standard.set(panel.frame.width, forKey: "manualPanelWidth")
    }
}

final class AssistantPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show(model: AssistantModel) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 820),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "微信 AI 回复助手设置"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView(model: model))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }
}

@MainActor
final class HistoryWindowController {
    static let shared = HistoryWindowController()
    private var window: NSWindow?

    func show(model: AssistantModel) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 620),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "历史对话"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ConversationHistoryView(model: model))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }
}
