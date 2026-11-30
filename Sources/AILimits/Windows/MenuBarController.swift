import AppKit
import SwiftUI
import Combine
import AILimitsCore

@MainActor
public final class MenuBarController: NSObject {
    private let manager: UsageManager
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private var cancellables: Set<AnyCancellable> = []

    public init(manager: UsageManager) {
        self.manager = manager
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()

        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 340, height: 420)
        popover.contentViewController = NSHostingController(rootView: MenuBarPopoverView(manager: manager))

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
        }

        Publishers.CombineLatest3(manager.$snapshots, manager.$settings, manager.$states)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _ in
                self?.updateStatusButton()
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

        let primary = manager.enabledProviders.first { manager.snapshots[$0.id] != nil }
            ?? manager.enabledProviders.first

        guard let primary, let snap = manager.snapshots[primary.id] else {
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
            if let fiveText {
                button.title = " \(fiveText)"
            } else if let weekText {
                button.title = " \(weekText)"
            } else {
                button.title = ""
            }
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

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    public func closePopover() {
        if popover.isShown {
            popover.performClose(nil)
        }
    }
}
