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
        setupMainMenu()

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

    /// Accessory apps (`LSUIElement = true`) still need an Edit menu in `NSApp.mainMenu`
    /// so standard keyboard shortcuts like Cmd+V / Cmd+C / Cmd+X / Cmd+A / Cmd+W work in text fields.
    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "Закрыть окно", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Выйти", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem(title: "Правка", action: nil, keyEquivalent: "")
        let editMenu = NSMenu(title: "Правка")
        editMenu.addItem(NSMenuItem(title: "Отменить", action: Selector(("undo:")), keyEquivalent: "z"))
        editMenu.addItem(NSMenuItem(title: "Повторить", action: Selector(("redo:")), keyEquivalent: "Z"))
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "Вырезать", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Копировать", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Вставить", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Выбрать всё", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }
}
