import AppKit
import ApplicationServices

enum MenuShortcut {
    static func perform(app: NSRunningApplication, character: String, flags: CGEventFlags) -> Bool {
        guard flags.contains(.maskCommand), character.count == 1,
              let menu = attribute(AXUIElementCreateApplication(app.processIdentifier), kAXMenuBarAttribute) else { return false }
        var remaining = 400
        let wanted = (flags.contains(.maskShift) ? 1 : 0) | (flags.contains(.maskAlternate) ? 2 : 0) | (flags.contains(.maskControl) ? 4 : 0)
        func find(_ element: AXUIElement, _ depth: Int) -> AXUIElement? {
            remaining -= 1
            guard remaining > 0, depth < 8 else { return nil }
            if stringValue(attribute(element, kAXMenuItemCmdCharAttribute)).lowercased() == character.lowercased(),
               let modifiers = attribute(element, kAXMenuItemCmdModifiersAttribute) as? Int, modifiers == wanted,
               attribute(element, kAXEnabledAttribute) as? Bool == true { return element }
            for child in attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                if let result = find(child, depth + 1) { return result }
            }
            return nil
        }
        guard CFGetTypeID(menu) == AXUIElementGetTypeID(), let item = find(menu as! AXUIElement, 0) else { return false }
        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
    }
}
