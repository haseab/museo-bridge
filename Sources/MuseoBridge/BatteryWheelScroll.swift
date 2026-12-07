import AppKit
import SwiftUI

/// Swift Charts' selection/scroll recognizers can swallow horizontal wheel events on macOS.
/// Handle only horizontal scrolling inside this graph, leaving vertical window scrolling alone.
@MainActor
struct BatteryWheelScroll: NSViewRepresentable {
    let onScroll: (Double, Double) -> Void

    final class Region: NSView {
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    final class Coordinator {
        weak var view: NSView?
        var onScroll: (Double, Double) -> Void
        var monitor: Any?
        init(onScroll: @escaping (Double, Double) -> Void) { self.onScroll = onScroll }
        func install() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let view = self.view, let window = view.window,
                      event.windowNumber == window.windowNumber, !view.isHiddenOrHasHiddenAncestor,
                      view.visibleRect.contains(view.convert(event.locationInWindow, from: nil)) else { return event }
                let horizontal = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
                let shifted = event.modifierFlags.contains(.shift) && abs(event.scrollingDeltaY) > 0
                guard horizontal || shifted else { return event }
                let delta = horizontal ? event.scrollingDeltaX : event.scrollingDeltaY
                guard abs(delta) > 0.01 else { return event }
                self.onScroll(Double(delta) * (event.hasPreciseScrollingDeltas ? 1 : 10), Double(view.bounds.width))
                return nil
            }
        }
        func stop() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
    func makeCoordinator() -> Coordinator { Coordinator(onScroll: onScroll) }
    func makeNSView(context: Context) -> NSView {
        let view = Region()
        context.coordinator.view = view
        context.coordinator.install()
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { context.coordinator.onScroll = onScroll }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.stop() }
}
