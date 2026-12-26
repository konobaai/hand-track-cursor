import AppKit

/// Moves the real cursor, clicks, scrolls and types. Needs the Accessibility permission.
@MainActor
final class MacControl {
    private var cursor = CGPoint.zero
    private var scrollRest = CGPoint.zero

    static func isAllowed(askUser: Bool) -> Bool {
        // Same value as kAXTrustedCheckOptionPrompt, which Swift 6 won't let us read safely.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": askUser] as CFDictionary)
    }

    /// Movement in screen widths, y down.
    func move(dx: CGFloat, dy: CGFloat) {
        let actual = CGEvent(source: nil)?.location ?? cursor
        // Keep our own fractional position unless the mouse or trackpad moved the cursor.
        if hypot(actual.x - cursor.x, actual.y - cursor.y) > 2 { cursor = actual }

        let screen = Self.screen(at: actual) ?? CGDisplayBounds(CGMainDisplayID())
        var next = CGPoint(x: cursor.x + dx * screen.width, y: cursor.y + dy * screen.width)
        if Self.screen(at: next) == nil {
            next.x = min(max(next.x, screen.minX), screen.maxX - 1)
            next.y = min(max(next.y, screen.minY), screen.maxY - 1)
        }
        cursor = next
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: next, mouseButton: .left)?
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
        let place = CGEvent(source: nil)?.location ?? cursor
        let height = (Self.screen(at: place) ?? CGDisplayBounds(CGMainDisplayID())).height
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

    private static func screen(at point: CGPoint) -> CGRect? {
        var display = CGDirectDisplayID(), count: UInt32 = 0
        guard CGGetDisplaysWithPoint(point, 1, &display, &count) == .success, count > 0 else { return nil }
        return CGDisplayBounds(display)
    }
}
