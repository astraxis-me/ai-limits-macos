import AppKit
import SwiftUI
import Combine
import AILimitsCore

private final class DraggableNonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class WidgetHostingView: NSHostingView<DesktopWidgetView> {
    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
public final class FloatingWidgetController: NSObject, NSWindowDelegate {
    private let manager: UsageManager
    private var panel: DraggableNonActivatingPanel?
    private var hostingView: WidgetHostingView?
    private var cancellables: Set<AnyCancellable> = []
    private var isDragging = false

    public init(manager: UsageManager) {
        self.manager = manager
        super.init()

        Publishers.CombineLatest3(manager.$snapshots, manager.$settings, manager.$states)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _ in
                DispatchQueue.main.async {
                    self?.resizeToFit()
                }
            }
            .store(in: &cancellables)

        applyVisibilityAndLevel()
    }

    public func applyVisibilityAndLevel() {
        if manager.settings.showDesktopWidget {
            ensurePanel()
            guard let panel else { return }
            updateLevel(for: panel)
            panel.alphaValue = max(0.35, min(1.0, manager.settings.widgetOpacity))
            // Desktop-pinned panels often sit under Finder and never receive drags.
            // Keep them frontmost within their level so clicks/drags hit the widget.
            panel.orderFront(nil)
            resizeToFit()
        } else {
            panel?.orderOut(nil)
        }
    }

    private func ensurePanel() {
        if panel != nil { return }

        let widgetView = DesktopWidgetView(manager: manager)
        let hosting = WidgetHostingView(rootView: widgetView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        // Match DesktopWidgetView GlisseSurface radius so corners aren't black fills.
        hosting.layer?.cornerRadius = GlisseTokens.Radius.desktopShell
        hosting.layer?.cornerCurve = .continuous
        hosting.layer?.masksToBounds = true

        let initialSize = hosting.fittingSize
        let origin = initialOrigin(size: initialSize)
        let rect = NSRect(origin: origin, size: initialSize)

        let p = DraggableNonActivatingPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.isMovable = true
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.delegate = self
        p.contentView = hosting
        p.acceptsMouseMovedEvents = true

        self.panel = p
        self.hostingView = hosting
        updateLevel(for: p)
        p.invalidateShadow()
    }

    private func updateLevel(for panel: NSPanel) {
        switch manager.settings.widgetLevel {
        case .desktopPinned:
            // Above desktop icons, below normal windows — but still clickable.
            let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
            panel.level = NSWindow.Level(rawValue: desktopLevel)
            // Drop `.stationary` — it fights user dragging on some macOS versions.
            panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        case .floatingAboveWindows:
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        }
    }

    private func resizeToFit() {
        guard let panel, panel.isVisible, let hostingView, !isDragging else { return }
        hostingView.layoutSubtreeIfNeeded()
        let targetSize = hostingView.fittingSize
        guard targetSize.width > 10, targetSize.height > 10 else { return }
        var frame = panel.frame
        let topY = frame.origin.y + frame.size.height
        frame.size = targetSize
        frame.origin.y = topY - targetSize.height
        panel.setFrame(clampedFrame(frame), display: true)
    }

    private func initialOrigin(size: NSSize) -> NSPoint {
        if let x = manager.settings.widgetOriginX,
           let y = manager.settings.widgetOriginY {
            let candidate = NSRect(origin: NSPoint(x: x, y: y), size: size)
            return clampedFrame(candidate).origin
        }
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(
            x: visible.maxX - size.width - 24,
            y: visible.maxY - size.height - 24
        )
    }

    private func clampedFrame(_ frame: NSRect) -> NSRect {
        let screen = panel?.screen ?? NSScreen.main
        let screenFrame: NSRect
        if manager.settings.widgetLevel == .desktopPinned {
            screenFrame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        } else {
            screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        }
        var result = frame
        result.origin.x = max(screenFrame.minX + 8, min(result.origin.x, screenFrame.maxX - result.width - 8))
        result.origin.y = max(screenFrame.minY + 8, min(result.origin.y, screenFrame.maxY - result.height - 8))
        return result
    }

    public func windowWillMove(_ notification: Notification) {
        isDragging = true
    }

    public func windowDidMove(_ notification: Notification) {
        guard let panel else { return }
        let clamped = clampedFrame(panel.frame)
        if clamped.origin != panel.frame.origin {
            panel.setFrameOrigin(clamped.origin)
        }
        manager.settings.widgetOriginX = Double(panel.frame.origin.x)
        manager.settings.widgetOriginY = Double(panel.frame.origin.y)
        manager.configStore.saveSettings(manager.settings)
        isDragging = false
    }
}
