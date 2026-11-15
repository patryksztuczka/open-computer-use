import AppKit
import ApplicationServices
import Darwin

/// Window routing metadata is necessary in addition to process routing.
/// The one SPI is dynamically resolved and fails closed if unavailable.
enum BackgroundInput {
    typealias SetWindowLocation = @convention(c) (CGEvent, CGPoint) -> Void
    static let setWindowLocation: SetWindowLocation? = {
        guard let handle = dlopen(nil, RTLD_LAZY), let symbol = dlsym(handle, "CGEventSetWindowLocation") else { return nil }
        return unsafeBitCast(symbol, to: SetWindowLocation.self)
    }()

    struct Window {
        let id: CGWindowID
        let bounds: CGRect
    }

    static func tag(_ event: CGEvent, window: Window, at point: CGPoint) throws {
        guard let setWindowLocation else { throw Failure("BACKGROUND_UNAVAILABLE: CGEventSetWindowLocation is unavailable on this macOS") }
        event.location = point
        // 51 is AppKit's event window number, not the window-under-pointer fields.
        event.setIntegerValueField(CGEventField(rawValue: 51)!, value: Int64(window.id))
        event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.id))
        event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window.id))
        setWindowLocation(event, CGPoint(x: point.x - window.bounds.minX, y: point.y - window.bounds.minY))
    }

    static func mouse(_ type: NSEvent.EventType, point: CGPoint, window: Window, pid: pid_t,
                      button: CGMouseButton = .left, count: Int = 1, flags: CGEventFlags = [], background: Bool) throws {
        guard let nsEvent = NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: Int(window.id), context: nil,
            eventNumber: 0, clickCount: count, pressure: type == .leftMouseUp || type == .rightMouseUp ? 0 : 1),
              let event = nsEvent.cgEvent else { throw Failure("Cannot create window-targeted mouse event") }
        event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button.rawValue))
        event.setIntegerValueField(.mouseEventSubtype, value: 3)
        event.flags = background ? flags.union(.maskCommand) : flags
        try tag(event, window: window, at: point)
        event.postToPid(pid)
    }

    static func click(point: CGPoint, window: Window, app: NSRunningApplication, button: String, count: Int) throws {
        for n in 1...count {
            try mouse(button == "right" ? .rightMouseDown : .leftMouseDown, point: point, window: window,
                      pid: app.processIdentifier, button: button == "right" ? .right : .left, count: n, background: !app.isActive)
            try mouse(button == "right" ? .rightMouseUp : .leftMouseUp, point: point, window: window,
                      pid: app.processIdentifier, button: button == "right" ? .right : .left, count: n, background: !app.isActive)
        }
    }

    static func scroll(point: CGPoint, window: Window, app: NSRunningApplication, dx: Int, dy: Int) throws {
        try mouse(.mouseMoved, point: point, window: window, pid: app.processIdentifier, background: false)
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
            wheel1: Int32(-dy), wheel2: Int32(-dx), wheel3: 0) else { throw Failure("Cannot create wheel event") }
        try tag(event, window: window, at: point)
        event.postToPid(app.processIdentifier)
    }

    static func drag(from start: CGPoint, to end: CGPoint, window: Window, app: NSRunningApplication) async throws {
        try mouse(.leftMouseDown, point: start, window: window, pid: app.processIdentifier, background: !app.isActive)
        for step in 1...20 {
            let t = Double(step) / 20
            let p = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
            try mouse(.leftMouseDragged, point: p, window: window, pid: app.processIdentifier, background: !app.isActive)
            try await Task.sleep(nanoseconds: 8_000_000)
        }
        try mouse(.leftMouseUp, point: end, window: window, pid: app.processIdentifier, background: !app.isActive)
    }
}
