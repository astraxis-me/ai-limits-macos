import AppKit
import AILimitsCore

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var manager: UsageManager!
    private var menuBarController: MenuBarController!
    private var floatingWidgetController: FloatingWidgetController!
    private var settingsWindowController: SettingsWindowController!
    private var browserAuthWindowController: BrowserAuthWindowController!

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        manager = UsageManager()
        floatingWidgetController = FloatingWidgetController(manager: manager)
        menuBarController = MenuBarController(manager: manager)
        settingsWindowController = SettingsWindowController(manager: manager)
        browserAuthWindowController = BrowserAuthWindowController(manager: manager)

        manager.onOpenSettings = { [weak self] in
            self?.menuBarController.closePopover()
            self?.settingsWindowController.show()
        }

        manager.onOpenWebAuth = { [weak self] providerId in
            self?.menuBarController.closePopover()
            self?.browserAuthWindowController.show(providerId: providerId)
        }

        manager.onWidgetSettingsChanged = { [weak self] in
            self?.floatingWidgetController.applyVisibilityAndLevel()
            // Menu bar panel reads opacity from settings on next open / Combine sink.
        }

        Task {
            if await manager.hasAnyProviderCredentials() {
                await manager.refreshAll()
            } else {
                settingsWindowController.show()
            }
            // Check GitHub Releases for a newer build (silent if up to date).
            await AppUpdater.shared.checkOnLaunchIfNeeded()
        }
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
