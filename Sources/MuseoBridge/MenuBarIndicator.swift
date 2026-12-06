import AppKit

/// A single compact icon; only its background changes with the live state.
@MainActor
enum MenuBarIndicator {
    static let idle = makeImage(state: .idle)
    static let routing = makeImage(state: .routing)
    static let recording = makeImage(state: .recording)
    static let routingRequired = makeImage(state: .routingRequired)

    enum State { case idle, routing, recording, routingRequired }

    static func image(routing: Bool, holding: Bool) -> NSImage {
        if !routing { return holding ? routingRequired : idle }
        return holding ? recording : self.routing
    }

    static func description(routing: Bool, holding: Bool) -> String {
        if holding && !routing { return "Museo Bridge: routing required. Start routing to send ring audio to Superwhisper." }
        if holding { return "Museo Bridge: recording ring audio, routing on" }
        return "Museo Bridge: audio routing \(routing ? "on" : "off")"
    }

    private static func makeImage(state: State) -> NSImage {
        let image = NSImage(size: NSSize(width: 28, height: 22), flipped: false) { bounds in
            if state == .routing || state == .recording {
                let background: NSColor = state == .routing ? .white
                    : NSColor(srgbRed: 0.83, green: 0.08, blue: 0.14, alpha: 1)
                background.setFill()
                NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: 6, yRadius: 6).fill()
            }
            let foreground: NSColor = state == .routing ? .black
                : (state == .routingRequired ? .systemOrange : .white)
            let symbolName = state == .routingRequired ? "exclamationmark.triangle" : "waveform"
            let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)!
                .withSymbolConfiguration(.init(paletteColors: [foreground]))!
            symbol.draw(in: NSRect(x: 5, y: 3, width: 18, height: 16))
            return true
        }
        image.isTemplate = false
        return image
    }
}
