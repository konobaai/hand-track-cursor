import AppKit

/// Moves the real cursor, clicks, scrolls and types. Needs the Accessibility permission.
@MainActor
final class MacControl {
    private var scrollRest = CGPoint.zero

    static func isAllowed(askUser: Bool) -> Bool {
        // Same value as kAXTrustedCheckOptionPrompt, which Swift 6 won't let us read safely.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": askUser] as CFDictionary)
    }

    /// `place` runs 0 to 1 across the screen the cursor is on, y down.
    func move(to place: CGPoint) {
        let screen = Self.currentScreen
        let point = CGPoint(x: screen.minX + place.x * (screen.width - 1), y: screen.minY + place.y * (screen.height - 1))
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }

    /// `count` 2 makes the second click of a double click.
    func click(count: Int) {
        guard let place = CGEvent(source: nil)?.location else { return }
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: place, mouseButton: .left)
            event?.setIntegerValueField(.mouseEventClickState, value: Int64(count))
            event?.post(tap: .cghidEventTap)
        }
    }

    /// Pushes the page in screen heights, y down, like a finger on a touchscreen.
    func scroll(dx: CGFloat, dy: CGFloat) {
        let height = Self.currentScreen.height
        let x = scrollRest.x + dx * height, y = scrollRest.y + dy * height
        let whole = CGPoint(x: x.rounded(.towardZero), y: y.rounded(.towardZero))
        scrollRest = CGPoint(x: x - whole.x, y: y - whole.y)
        guard whole != .zero else { return }
        CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                wheel1: Int32(whole.y), wheel2: Int32(whole.x), wheel3: 0)?.post(tap: .cghidEventTap)
    }

    func type(_ text: String) {
        // One event per character: long strings in a single event get cut off.
        for character in text {
            let units = Array(String(character).utf16)
            for isDown in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: isDown)
                event?.flags = []
                event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                event?.post(tap: .cghidEventTap)
            }
        }
    }

    private static var currentScreen: CGRect {
        var display = CGMainDisplayID(), count: UInt32 = 0
        if let place = CGEvent(source: nil)?.location { CGGetDisplaysWithPoint(place, 1, &display, &count) }
        return CGDisplayBounds(count > 0 ? display : CGMainDisplayID())
    }
}
