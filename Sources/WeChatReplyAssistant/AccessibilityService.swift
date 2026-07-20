import AppKit
import ApplicationServices

enum AccessibilityService {
    static func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func weChatWindowFrame() -> CGRect? {
        let apps = NSWorkspace.shared.runningApplications
        guard let app = apps.first(where: {
            let name = ($0.localizedName ?? "").lowercased()
            return name == "wechat" || name == "微信"
        }) else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let window = value else { return nil }
        return frame(of: window as! AXUIElement)
    }

    static func insertIntoWeChat(_ text: String, sendAfterInsert: Bool, sendShortcut: String) -> Bool {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        guard let weChat = weChatApplication(), let inputPoint = weChatInputPoint() else { return false }
        weChat.activate(options: [.activateIgnoringOtherApps])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            postMouseClick(at: inputPoint)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            postPasteShortcut()
            if sendAfterInsert {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    if sendShortcut == "smart" {
                        postSmartSendSequence()
                    } else {
                        postReturnKey(command: sendShortcut == "commandReturn")
                    }
                }
            }
        }
        return true
    }

    private static func weChatApplication() -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first(where: {
            let name = ($0.localizedName ?? "").lowercased()
            return name == "wechat" || name == "微信"
        })
    }

    private static func postPasteShortcut() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    private static func postReturnKey(command: Bool) {
        if postReturnWithSystemEvents(command: command) { return }
        let source = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: 36, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: 36, keyDown: false)
        if command {
            down?.flags = .maskCommand
            up?.flags = .maskCommand
        }
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    private static func postReturnWithSystemEvents(command: Bool) -> Bool {
        let scriptSource: String
        if command {
            scriptSource = "tell application \"System Events\" to key code 36 using command down"
        } else {
            scriptSource = "tell application \"System Events\" to key code 36"
        }
        guard let script = NSAppleScript(source: scriptSource) else { return false }
        var errorInfo: NSDictionary?
        script.executeAndReturnError(&errorInfo)
        return errorInfo == nil
    }

    private static func postSmartSendSequence() {
        // WeChat installations differ: one shortcut sends while the other inserts a newline.
        // Trying both sends exactly once; the final cleanup removes a newline left in an empty composer.
        postReturnKey(command: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            postReturnKey(command: true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            postSelectAllAndDelete()
        }
    }

    private static func postSelectAllAndDelete() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let selectDown = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true)
        let selectUp = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
        selectDown?.flags = .maskCommand
        selectUp?.flags = .maskCommand
        selectDown?.post(tap: .cghidEventTap)
        selectUp?.post(tap: .cghidEventTap)
        let deleteDown = CGEvent(keyboardEventSource: source, virtualKey: 51, keyDown: true)
        let deleteUp = CGEvent(keyboardEventSource: source, virtualKey: 51, keyDown: false)
        deleteDown?.post(tap: .cghidEventTap)
        deleteUp?.post(tap: .cghidEventTap)
    }

    private static func postMouseClick(at point: CGPoint) {
        let source = CGEventSource(stateID: .combinedSessionState)
        CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
    }


    private static func weChatInputPoint() -> CGPoint? {
        guard let app = weChatApplication() else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var windowRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &windowRef) == .success,
              let windowRef else { return nil }
        let window = windowRef as! AXUIElement
        var positionRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let positionRef, let sizeRef else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionRef as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &size) else { return nil }
        return CGPoint(x: position.x + size.width * 0.68, y: position.y + size.height - 105)
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        var positionRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let positionValue = positionRef, let sizeValue = sizeRef else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
        // Accessibility uses a top-left origin; AppKit uses bottom-left.
        guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(CGRect(origin: point, size: size)) }) ?? NSScreen.main else { return nil }
        return CGRect(x: point.x, y: screen.frame.maxY - point.y - size.height, width: size.width, height: size.height)
    }
}
