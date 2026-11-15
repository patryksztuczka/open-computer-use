import AppKit
import ApplicationServices
import ScreenCaptureKit

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

func axCheck(_ result: AXError, _ operation: String) throws {
    if result != .success { throw Failure("\(operation) failed: AXError \(result.rawValue)") }
}

func frameValues(_ p: CFTypeRef?, _ s: CFTypeRef?) -> CGRect? {
    guard let p, let s,
          CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
    var point = CGPoint.zero, size = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &point)
    AXValueGetValue(s as! AXValue, .cgSize, &size)
    return CGRect(origin: point, size: size)
}

func frameOf(_ element: AXUIElement) -> CGRect? {
    frameValues(attribute(element, kAXPositionAttribute), attribute(element, kAXSizeAttribute))
}

func attributes(_ element: AXUIElement, _ names: [String]) -> [String: CFTypeRef] {
    var values: CFArray?
    guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &values) == .success,
          let values = values as? [CFTypeRef] else { return [:] }
    return Dictionary(uniqueKeysWithValues: zip(names, values))
}

func rectJSON(_ r: CGRect) -> [String: Double] {
    ["x": r.minX, "y": r.minY, "width": r.width, "height": r.height]
}

func stringValue(_ value: CFTypeRef?) -> String {
    guard let value else { return "" }
    if let text = value as? String { return String(text.prefix(2000)) }
    if CFGetTypeID(value) == CFBooleanGetTypeID() || CFGetTypeID(value) == CFNumberGetTypeID() { return "\(value)" }
    return ""
}

struct Snapshot {
    let token: String
    let elements: [AXUIElement]
    let rows: [String]
}

@MainActor final class Computer {
    var snapshots: [pid_t: Snapshot] = [:]
    var lastAction: Date = .distantPast

    var sessionLocked: Bool {
        // This diagnostic dictionary key is observed on this host, not a stable documented Apple contract.
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    func permissions(_ prompt: Bool = false) -> [String: Any] {
        if prompt {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            _ = CGRequestScreenCaptureAccess()
        }
        return ["accessibility": AXIsProcessTrusted(), "screenRecording": CGPreflightScreenCaptureAccess(), "sessionLocked": sessionLocked,
                "helperPath": Bundle.main.executablePath ?? "", "pid": ProcessInfo.processInfo.processIdentifier]
    }

    func resolve(_ name: String, launch: Bool = false) async throws -> NSRunningApplication {
        if let app = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == name || $0.localizedName?.caseInsensitiveCompare(name) == .orderedSame || $0.bundleURL?.path == name
        }) { return app }
        guard launch else { throw Failure("App is not running: \(name). Call open_app first.") }
        let url = name.hasPrefix("/") ? URL(fileURLWithPath: name) : NSWorkspace.shared.urlForApplication(withBundleIdentifier: name)
        guard let url else { throw Failure("Cannot resolve app. Use its bundle identifier or absolute .app path: \(name)") }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        return try await NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    func requireAX() throws {
        guard !sessionLocked else { throw Failure("SESSION_LOCKED: Unlock the Mac normally. This independent helper does not support Codex's locked-use integration.") }
        guard AXIsProcessTrusted() else { throw Failure("Accessibility permission is missing. Run npm run doctor -- --request and enable Open Computer Use or its host in System Settings > Privacy & Security > Accessibility.") }
    }

    func windowInfo(_ pid: pid_t) -> [[String: Any]] {
        let rows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return rows.filter { ($0[kCGWindowOwnerPID as String] as? Int) == Int(pid) && ($0[kCGWindowLayer as String] as? Int) == 0 }
    }

    func state(_ app: NSRunningApplication, _ args: [String: Any]) async throws -> [String: Any] {
        try requireAX()
        let remaining = 0.12 - Date().timeIntervalSince(lastAction)
        if remaining > 0 { try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000)) }
        let start = Date()
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.2)
        let windows = attribute(root, kAXWindowsAttribute) as? [AXUIElement] ?? []
        let maxNodes = max(1, min(args["maxNodes"] as? Int ?? 500, 2000))
        var elements: [AXUIElement] = [], rows: [String] = [], visited: [CFHashCode: [AXUIElement]] = [:]
        var truncated = false
        func walk(_ element: AXUIElement, _ depth: Int) {
            guard elements.count < maxNodes, depth < 24, Date().timeIntervalSince(start) < 2 else { truncated = true; return }
            let hash = CFHash(element)
            guard !(visited[hash] ?? []).contains(where: { CFEqual($0, element) }) else { return }
            visited[hash, default: []].append(element)
            AXUIElementSetMessagingTimeout(element, 0.2)
            let data = attributes(element, [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute,
                kAXValueAttribute, kAXIdentifierAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute])
            let index = elements.count
            elements.append(element)
            let role = stringValue(data[kAXRoleAttribute])
            let subrole = stringValue(data[kAXSubroleAttribute])
            let secure = subrole == kAXSecureTextFieldSubrole
            var parts = ["[\(index)]", role]
            for (label, name) in [("title", kAXTitleAttribute), ("description", kAXDescriptionAttribute), ("value", kAXValueAttribute), ("id", kAXIdentifierAttribute)] {
                let value = secure ? "" : stringValue(data[name])
                if !value.isEmpty {
                    let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
                    parts.append("\(label)=\(data.flatMap { String(data: $0, encoding: .utf8) } ?? "\"\"")")
                }
            }
            if secure { parts.append("secure=true") }
            var actionNames: CFArray?
            if AXUIElementCopyActionNames(element, &actionNames) == .success, let actions = actionNames as? [String], !actions.isEmpty {
                parts.append("actions=\(actions.joined(separator: ","))")
            }
            if let frame = frameValues(data[kAXPositionAttribute], data[kAXSizeAttribute]) { parts.append("frame=\(Int(frame.minX)),\(Int(frame.minY)),\(Int(frame.width)),\(Int(frame.height))") }
            rows.append(String(repeating: " ", count: depth) + parts.joined(separator: " "))
            for child in data[kAXChildrenAttribute] as? [AXUIElement] ?? [] { walk(child, depth + 1) }
        }
        for window in windows { walk(window, 0) }
        let old = snapshots[app.processIdentifier]
        let token = UUID().uuidString
        snapshots[app.processIdentifier] = Snapshot(token: token, elements: elements, rows: rows)
        let diff = args["diff"] as? Bool ?? true
        var text = rows.joined(separator: "\n"), isDiff = false
        if diff, let old {
            isDiff = true
            let removed = old.rows.enumerated().compactMap { i, row in i >= rows.count || rows[i] != row ? "- " + row : nil }
            let added = rows.enumerated().compactMap { i, row in i >= old.rows.count || old.rows[i] != row ? "+ " + row : nil }
            text = (removed + added).joined(separator: "\n")
            if text.isEmpty { text = "UI unchanged" }
        }
        var out: [String: Any] = ["app": app.bundleIdentifier ?? "", "pid": app.processIdentifier,
            "snapshot": token, "baseSnapshot": isDiff ? old!.token as Any : NSNull(), "isDiff": isDiff,
            "tree": text, "nodeCount": elements.count, "truncated": truncated,
            "windows": windowInfo(app.processIdentifier).map { row -> [String: Any] in
                ["id": row[kCGWindowNumber as String] ?? 0, "title": row[kCGWindowName as String] ?? "",
                 "bounds": row[kCGWindowBounds as String] ?? [:]]
            }]
        if args["screenshot"] as? Bool == true {
            do { out["screenshot"] = try await screenshot(app, args) }
            catch { out["screenshotError"] = String(describing: error) }
        }
        out["elapsedMs"] = Int(Date().timeIntervalSince(start) * 1000)
        return out
    }

    func screenshot(_ app: NSRunningApplication, _ args: [String: Any]) async throws -> [String: Any] {
        guard !sessionLocked else { throw Failure("SESSION_LOCKED: Unlock the Mac before capturing app windows.") }
        guard CGPreflightScreenCaptureAccess() else { throw Failure("Screen Recording permission is missing. Enable Open Computer Use or its host in Privacy & Security > Screen & System Audio Recording.") }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        let candidates = content.windows.filter { $0.owningApplication?.processID == app.processIdentifier && $0.windowLayer == 0 }
        let selectedID = args["windowId"] as? UInt32
        let window = selectedID.flatMap { id in candidates.first { $0.windowID == id } } ?? (selectedID == nil ? candidates.first(where: { $0.isOnScreen }) ?? candidates.first : nil)
        guard let window else { throw Failure("No capturable window for app or windowId") }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        let scale = min(1, Double(args["maxWidth"] as? Int ?? 1440) / max(1, window.frame.width))
        config.width = max(1, Int(window.frame.width * scale))
        config.height = max(1, Int(window.frame.height * scale))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw Failure("PNG encoding failed") }
        return ["data": png.base64EncodedString(), "mimeType": "image/png", "width": image.width, "height": image.height,
                "windowId": window.windowID, "bounds": rectJSON(window.frame), "coordinateSpace": "global screen points, origin at top-left; convert screenshot pixels with bounds"]
    }

    func element(_ app: NSRunningApplication, _ args: [String: Any]) throws -> AXUIElement {
        guard let snapshot = snapshots[app.processIdentifier], args["snapshot"] as? String == snapshot.token,
              let index = args["element"] as? Int, snapshot.elements.indices.contains(index) else {
            throw Failure("Missing, stale or invalid element reference. Call get_app_state and pass its snapshot and element index.")
        }
        return snapshot.elements[index]
    }

    func point(_ app: NSRunningApplication, _ args: [String: Any]) throws -> CGPoint {
        guard let x = args["x"] as? Double, let y = args["y"] as? Double, x.isFinite, y.isFinite else { throw Failure("x and y must be finite global screen point coordinates") }
        // Prevent coordinates outside this app's windows from reaching an unrelated app.
        let p = CGPoint(x: x, y: y)
        let windows = attribute(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement] ?? []
        guard windows.contains(where: { frameOf($0)?.contains(p) == true }) else { throw Failure("Coordinates are outside the target app's windows") }
        return p
    }

    func setMouseWindow(_ event: CGEvent, _ app: NSRunningApplication, _ point: CGPoint) {
        let windows = windowInfo(app.processIdentifier)
        if let window = windows.first(where: { row in
            guard row[kCGWindowIsOnscreen as String] as? Bool == true,
                  let bounds = row[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return false }
            return rect.contains(point)
        }), let id = window[kCGWindowNumber as String] as? Int64 {
            event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: id)
            event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: id)
        }
    }

    func inputWindow(_ app: NSRunningApplication, _ point: CGPoint, _ args: [String: Any]) throws -> BackgroundInput.Window {
        let requested = args["windowId"] as? Int
        for row in windowInfo(app.processIdentifier) {
            guard let id = row[kCGWindowNumber as String] as? UInt32,
                  requested == nil || Int(id) == requested,
                  let data = row[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: data as CFDictionary), rect.contains(point),
                  row[kCGWindowIsOnscreen as String] as? Bool == true else { continue }
            return BackgroundInput.Window(id: id, bounds: rect)
        }
        throw Failure("No on-screen target window contains the requested point")
    }

    func postKey(_ app: NSRunningApplication, _ code: CGKeyCode, _ flags: CGEventFlags = [], text: String? = nil) throws {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else { throw Failure("Cannot create keyboard event") }
        down.flags = flags; up.flags = flags
        if let window = windowInfo(app.processIdentifier).first(where: { $0[kCGWindowIsOnscreen as String] as? Bool == true }),
           let id = window[kCGWindowNumber as String] as? Int64 {
            down.setIntegerValueField(CGEventField(rawValue: 51)!, value: id)
            up.setIntegerValueField(CGEventField(rawValue: 51)!, value: id)
        }
        if let text {
            let units = Array(text.utf16)
            units.withUnsafeBufferPointer { buffer in
                down.keyboardSetUnicodeString(stringLength: units.count, unicodeString: buffer.baseAddress)
                up.keyboardSetUnicodeString(stringLength: units.count, unicodeString: buffer.baseAddress)
            }
        }
        down.postToPid(app.processIdentifier); up.postToPid(app.processIdentifier)
    }

    func key(_ app: NSRunningApplication, _ value: String) throws {
        let parts = value.lowercased().split(separator: "+").map(String.init)
        guard let last = parts.last else { throw Failure("Empty key") }
        var flags: CGEventFlags = []
        for modifier in parts.dropLast() {
            switch modifier {
            case "cmd", "command", "super", "meta": flags.insert(.maskCommand)
            case "ctrl", "control": flags.insert(.maskControl)
            case "alt", "option": flags.insert(.maskAlternate)
            case "shift": flags.insert(.maskShift)
            default: throw Failure("Unknown modifier: \(modifier)")
            }
        }
        let codes: [String: CGKeyCode] = ["a":0,"s":1,"d":2,"f":3,"h":4,"g":5,"z":6,"x":7,"c":8,"v":9,"b":11,"q":12,"w":13,"e":14,"r":15,"y":16,"t":17,"1":18,"2":19,"3":20,"4":21,"6":22,"5":23,"=":24,"9":25,"7":26,"-":27,"8":28,"0":29,
            "]":30,"o":31,"u":32,"[":33,"i":34,"p":35,"return":36,"enter":36,"l":37,"j":38,"'":39,"k":40,";":41,"\\":42,",":43,"/":44,"n":45,"m":46,".":47,"tab":48,"space":49,"backspace":51,"escape":53,"delete":117,"home":115,"end":119,"pageup":116,"pagedown":121,"left":123,"right":124,"down":125,"up":126]
        guard let code = codes[last] else { throw Failure("Unsupported key: \(last). Use type_text for Unicode text. Letter shortcut keycodes use the US keyboard layout.") }
        if last == "a", flags == .maskCommand,
           let focused = attribute(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedUIElementAttribute),
           CFGetTypeID(focused) == AXUIElementGetTypeID(),
           let value = attribute(focused as! AXUIElement, kAXValueAttribute) as? String {
            var range = CFRange(location: 0, length: value.utf16.count)
            if let selection = AXValueCreate(.cfRange, &range),
               AXUIElementSetAttributeValue(focused as! AXUIElement, kAXSelectedTextRangeAttribute as CFString, selection) == .success { return }
        }
        if MenuShortcut.perform(app: app, character: last, flags: flags) { return }
        try postKey(app, code, flags, text: last.count == 1 ? last : nil)
    }

    func act(_ app: NSRunningApplication, _ args: [String: Any]) async throws -> [String: Any] {
        try requireAX()
        // AX mutations can overtake already-posted keyboard/mouse events in the target.
        let pending = 0.08 - Date().timeIntervalSince(lastAction)
        if pending > 0 { try await Task.sleep(nanoseconds: UInt64(pending * 1_000_000_000)) }
        let kind = args["action"] as? String ?? ""
        var method = kind
        switch kind {
        case "click":
            let button = args["button"] as? String ?? "left"
            let count = args["count"] as? Int ?? 1
            var p: CGPoint
            if args["element"] != nil {
                let target = try element(app, args)
                if args["raw"] as? Bool != true, button == "left", count == 1, AXUIElementPerformAction(target, kAXPressAction as CFString) == .success {
                    lastAction = Date(); return ["ok": true, "method": "AXPress"]
                }
                guard let frame = frameOf(target) else { throw Failure("Element has no frame or AXPress action") }
                p = CGPoint(x: frame.midX, y: frame.midY)
            } else {
                p = try point(app, args)
                if args["raw"] as? Bool != true, button == "left", count == 1 {
                    var hit: AXUIElement?
                    let root = AXUIElementCreateApplication(app.processIdentifier)
                    if AXUIElementCopyElementAtPosition(root, Float(p.x), Float(p.y), &hit) == .success, let hit {
                        var pid: pid_t = 0
                        AXUIElementGetPid(hit, &pid)
                        if pid == app.processIdentifier, AXUIElementPerformAction(hit, kAXPressAction as CFString) == .success {
                            lastAction = Date(); return ["ok": true, "method": "AXPress.hitTest"]
                        }
                    }
                }
            }
            try BackgroundInput.click(point: p, window: inputWindow(app, p, args), app: app, button: button, count: max(1, min(count, 3)))
            if button == "left" {
                try await Task.sleep(nanoseconds: 25_000_000)
                var hit: AXUIElement?
                if AXUIElementCopyElementAtPosition(AXUIElementCreateApplication(app.processIdentifier), Float(p.x), Float(p.y), &hit) == .success, let hit,
                   [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(stringValue(attribute(hit, kAXRoleAttribute))) {
                    _ = AXUIElementSetAttributeValue(hit, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                }
            }
            method = "window-targeted CGEvent"
        case "set_value":
            let target = try element(app, args)
            guard stringValue(attribute(target, kAXSubroleAttribute)) != kAXSecureTextFieldSubrole else { throw Failure("Secure text fields are not supported") }
            try axCheck(AXUIElementSetAttributeValue(target, kAXValueAttribute as CFString, (args["text"] as? String ?? "") as CFString), "Set value")
        case "focus":
            let target = try element(app, args)
            try axCheck(AXUIElementSetAttributeValue(target, kAXFocusedAttribute as CFString, kCFBooleanTrue), "Focus element")
        case "select_text":
            let target = try element(app, args)
            guard stringValue(attribute(target, kAXSubroleAttribute)) != kAXSecureTextFieldSubrole,
                  let value = attribute(target, kAXValueAttribute) as? String,
                  let text = args["text"] as? String, !text.isEmpty else { throw Failure("select_text requires a non-secure text element and nonempty matching text") }
            let found = (value as NSString).range(of: text)
            guard found.location != NSNotFound else { throw Failure("Text was not found in element value") }
            var range = CFRange(location: found.location, length: found.length)
            guard let selection = AXValueCreate(.cfRange, &range) else { throw Failure("Cannot create text range") }
            try axCheck(AXUIElementSetAttributeValue(target, kAXSelectedTextRangeAttribute as CFString, selection), "Select text")
        case "type_text":
            let text = args["text"] as? String ?? ""
            // Characters keep surrogate pairs together. Return is explicit because it can submit forms.
            guard !text.contains("\n"), !text.contains("\r") else { throw Failure("Use set_value for multiline text, or explicit press_key Return to submit") }
            for char in text { try postKey(app, 0, text: String(char)) }
            method = "CGEvent.postToPid"
        case "press_key": try key(app, args["key"] as? String ?? "")
        case "paste":
            if args["html"] == nil,
               let focused = attribute(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedUIElementAttribute),
               CFGetTypeID(focused) == AXUIElementGetTypeID(),
               AXUIElementSetAttributeValue(focused as! AXUIElement, kAXSelectedTextAttribute as CFString, (args["text"] as? String ?? "") as CFString) == .success {
                lastAction = Date()
                return ["ok": true, "method": "AXSelectedText insertion", "clipboardRestored": true, "clipboardTouched": false]
            }
            let restored = try await Clipboard.paste(text: args["text"] as? String ?? "", html: args["html"] as? String) {
                try self.key(app, "cmd+v")
            }
            lastAction = Date()
            return ["ok": true, "method": "clipboard paste dispatched", "clipboardRestored": restored, "deliveryVerified": false]
        case "perform_action":
            let target = try element(app, args)
            let action = args["name"] as? String ?? ""
            var names: CFArray?
            try axCheck(AXUIElementCopyActionNames(target, &names), "Read actions")
            guard (names as? [String] ?? []).contains(action) else { throw Failure("Action is not exposed by element") }
            try axCheck(AXUIElementPerformAction(target, action as CFString), action)
        case "scroll":
            let p = try point(app, args)
            try BackgroundInput.scroll(point: p, window: inputWindow(app, p, args), app: app,
                                       dx: args["dx"] as? Int ?? 0, dy: args["dy"] as? Int ?? 0)
            method = "window-targeted wheel"
        case "drag":
            let start = try point(app, args)
            let end = try point(app, ["x": args["toX"] ?? 0, "y": args["toY"] ?? 0])
            let window = try inputWindow(app, start, args)
            guard window.bounds.contains(end) else { throw Failure("Drag must remain in the target window") }
            try await BackgroundInput.drag(from: start, to: end, window: window, app: app)
            method = "window-targeted drag"
        case "activate": app.activate()
        default: throw Failure("Unsupported action: \(kind)")
        }
        lastAction = Date()
        return ["ok": true, "method": method]
    }

    func handle(_ request: [String: Any]) async throws -> [String: Any] {
        let method = request["method"] as? String ?? ""
        let args = request["params"] as? [String: Any] ?? [:]
        switch method {
        case "permissions": return permissions(args["request"] as? Bool ?? false)
        case "list_apps": return ["apps": NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map {
            ["id": $0.bundleIdentifier ?? "", "name": $0.localizedName ?? "", "pid": $0.processIdentifier, "active": $0.isActive] as [String: Any]
        }]
        case "open_app":
            let app = try await resolve(args["app"] as? String ?? "", launch: true)
            return ["id": app.bundleIdentifier ?? "", "pid": app.processIdentifier]
        default:
            let app = try await resolve(args["app"] as? String ?? "")
            if method == "get_app_state" { return try await state(app, args) }
            if method == "screenshot" { return ["screenshot": try await screenshot(app, args)] }
            if method == "action" { return try await act(app, args) }
            throw Failure("Unknown method: \(method)")
        }
    }
}

@main struct Helper {
    @MainActor static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let computer = Computer()
        while let line = readLine() {
            var id: Any = NSNull()
            do {
                guard let data = line.data(using: .utf8), let request = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure("Invalid JSON request") }
                id = request["id"] ?? NSNull()
                let result = try await computer.handle(request)
                emit(["id": id, "result": result])
            } catch { emit(["id": id, "error": String(describing: error)]) }
        }
    }
    static func emit(_ value: [String: Any]) {
        do {
            var data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
            data.append(10)
            FileHandle.standardOutput.write(data)
        } catch { FileHandle.standardError.write(Data("JSON encoding error: \(error)\n".utf8)) }
    }
}
