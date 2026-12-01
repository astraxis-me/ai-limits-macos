import AppKit
import SwiftUI
import Combine
import AILimitsCore

private final class MenuBarGlassPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
public final class MenuBarController: NSObject {
    private let manager: UsageManager
    private let statusItem: NSStatusItem
    private var panel: MenuBarGlassPanel?
    private var hostingView: NSHostingView<MenuBarPopoverView>?
    private var cancellables: Set<AnyCancellable> = []
    private var localClickMonitor: Any?
    private var globalClickMonitor: Any?

    public init(manager: UsageManager) {
        self.manager = manager
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        super.init()

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePanel(_:))
        }

        Publishers.CombineLatest3(manager.$snapshots, manager.$settings, manager.$states)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _ in
                self?.updateStatusButton()
                self?.applyPanelAppearance()
                self?.resizeToFitIfVisible()
            }
            .store(in: &cancellables)

        updateStatusButton()
    }

    private func updateStatusButton() {
        guard let button = statusItem.button else { return }
        let image = NSImage(systemSymbolName: "gauge.with.dots.needle.67percent", accessibilityDescription: "AI Лимиты")
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading

        if manager.settings.menuBarDisplayMode == .iconOnly {
            button.title = ""
            return
        }

        guard let snap = selectedMenuBarSnapshot() else {
            button.title = ""
            return
        }

        let useRemaining = manager.settings.showRemainingPercent
        let fiveText = snap.fiveHour.map {
            Formatting.formatPercent(useRemaining ? $0.remainingPercent : $0.usedPercent)
        }
        let weekText = snap.weekly.map {
            Formatting.formatPercent(useRemaining ? $0.remainingPercent : $0.usedPercent)
        }

        switch manager.settings.menuBarDisplayMode {
        case .iconOnly:
            button.title = ""
        case .iconAndPercent:
            button.title = singlePercentTitle(fiveText: fiveText, weekText: weekText)
        case .compactDual:
            switch (fiveText, weekText) {
            case let (f?, w?):
                button.title = " \(f) · \(w)"
            case let (f?, nil):
                button.title = " \(f)"
            case let (nil, w?):
                button.title = " \(w)"
            case (nil, nil):
                button.title = ""
            }
        }
    }

    private func selectedMenuBarSnapshot() -> UsageSnapshot? {
        let preferredId = manager.settings.menuBarProviderId?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let preferredId, !preferredId.isEmpty,
           manager.enabledProviders.contains(where: { $0.id == preferredId }),
           manager.states[preferredId] != .needsAuth,
           let snap = manager.snapshots[preferredId] {
            return snap
        }
        if let firstWithData = manager.enabledProviders.first(where: {
            manager.states[$0.id] != .needsAuth && manager.snapshots[$0.id] != nil
        }) {
            return manager.snapshots[firstWithData.id]
        }
        return nil
    }

    private func singlePercentTitle(fiveText: String?, weekText: String?) -> String {
        switch manager.settings.menuBarMetric {
        case .fiveHour:
            if let fiveText { return " \(fiveText)" }
            return weekText.map { " \($0)" } ?? ""
        case .weekly:
            if let weekText { return " \(weekText)" }
            return fiveText.map { " \($0)" } ?? ""
        case .auto:
            if let fiveText { return " \(fiveText)" }
            if let weekText { return " \(weekText)" }
            return ""
        }
    }

    @objc private func togglePanel(_ sender: AnyObject?) {
        if panel?.isVisible == true {
            closePopover()
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        ensurePanel()
        guard let panel, let button = statusItem.button, let buttonWindow = button.window else { return }

        applyPanelAppearance()
        hostingView?.layoutSubtreeIfNeeded()
        let size = hostingView?.fittingSize ?? NSSize(width: 300, height: 280)
        let buttonRect = button.convert(button.bounds, to: nil)
        let screenRect = buttonWindow.convertToScreen(buttonRect)
        var origin = NSPoint(
            x: screenRect.midX - size.width / 2,
            y: screenRect.minY - size.height - 6
        )
        if let screen = buttonWindow.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            origin.x = max(visible.minX + 8, min(origin.x, visible.maxX - size.width - 8))
            if origin.y < visible.minY + 8 {
                origin.y = screenRect.maxY + 6
            }
        }

        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.makeFirstResponder(nil)
        panel.orderFrontRegardless()
        startClickOutsideMonitor()
    }

    private func ensurePanel() {
        if panel != nil { return }

        let root = MenuBarPopoverView(manager: manager)
        let hosting = NSHostingView(rootView: root)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        // Match MenuBarPopoverView GlisseSurface radius so panel corners stay clear.
        hosting.layer?.cornerRadius = GlisseTokens.Radius.menuTrayShell
        hosting.layer?.cornerCurve = .continuous
        hosting.layer?.masksToBounds = true

        let p = MenuBarGlassPanel(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 280),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.becomesKeyOnlyIfNeeded = true
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.hidesOnDeactivate = false
        p.contentView = hosting

        self.panel = p
        self.hostingView = hosting
        applyPanelAppearance()
        p.invalidateShadow()
    }

    private func applyPanelAppearance() {
        guard let panel else { return }
        panel.alphaValue = max(0.35, min(1.0, manager.settings.widgetOpacity))
    }

    private func resizeToFitIfVisible() {
        guard let panel, panel.isVisible, let hostingView else { return }
        hostingView.layoutSubtreeIfNeeded()
        let size = hostingView.fittingSize
        guard size.width > 10, size.height > 10 else { return }
        var frame = panel.frame
        let topY = frame.origin.y + frame.size.height
        frame.size = size
        frame.origin.y = topY - size.height
        panel.setFrame(frame, display: true)
    }

    private func startClickOutsideMonitor() {
        stopClickOutsideMonitor()
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.handleOutsideClick(event)
            return event
        }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.handleOutsideClick(event)
        }
    }

    private func handleOutsideClick(_ event: NSEvent) {
        guard let panel, panel.isVisible else { return }
        if event.window == panel { return }
        if let button = statusItem.button,
           let buttonWindow = button.window,
           event.window == buttonWindow {
            let local = button.convert(event.locationInWindow, from: nil)
            if button.bounds.contains(local) { return }
        }
        closePopover()
    }

    private func stopClickOutsideMonitor() {
        if let localClickMonitor {
            NSEvent.removeMonitor(localClickMonitor)
            self.localClickMonitor = nil
        }
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
    }

    public func closePopover() {
        stopClickOutsideMonitor()
        panel?.orderOut(nil)
    }
}
