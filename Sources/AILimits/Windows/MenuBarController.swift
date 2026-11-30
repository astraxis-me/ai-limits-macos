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
           let snap = manager.snapshots[preferredId] {
            return snap
        }
        if let firstWithData = manager.enabledProviders.first(where: { manager.snapshots[$0.id] != nil }) {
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
