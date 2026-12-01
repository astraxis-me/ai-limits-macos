import AppKit
import SwiftUI

@MainActor
public final class SettingsWindowController: NSObject {
    private var window: NSWindow?
    private let manager: UsageManager

    public init(manager: UsageManager) {
        self.manager = manager
        super.init()
    }

    public func show() {
        if let existing = window {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 748, height: 556),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        let hosting = NSHostingController(rootView: SettingsView(manager: manager))
        win.contentViewController = hosting
        win.title = "Настройки AI Лимитов"
        win.isReleasedWhenClosed = false
        win.center()
        self.window = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }
}
