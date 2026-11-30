import SwiftUI
import AppKit

/// Invisible AppKit drag region — calls `performDrag` so borderless panels move
/// even when SwiftUI / visual-effect views swallow `mouseDownCanMoveWindow`.
struct WindowDragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> DragHandleNSView {
        DragHandleNSView()
    }

    func updateNSView(_ nsView: DragHandleNSView, context: Context) {}
}

final class DragHandleNSView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Participate in hit-testing so we receive mouseDown.
        bounds.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }

        let startMouse = NSEvent.mouseLocation
        let startOrigin = window.frame.origin

        window.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: .infinity,
            mode: .eventTracking
        ) { dragEvent, stop in
            guard let dragEvent else {
                stop.pointee = true
                return
            }
            if dragEvent.type == .leftMouseUp {
                stop.pointee = true
                NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: window)
                return
            }
            let now = NSEvent.mouseLocation
            window.setFrameOrigin(
                NSPoint(
                    x: startOrigin.x + (now.x - startMouse.x),
                    y: startOrigin.y + (now.y - startMouse.y)
                )
            )
        }
    }
}
