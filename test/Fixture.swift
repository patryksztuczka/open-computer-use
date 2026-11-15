import AppKit

final class Canvas: NSView {
    var clicks = 0, drags = 0, wheels = 0, rights = 0
    var dragged = false
    var changed: (() -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemBlue.withAlphaComponent(0.15).setFill(); bounds.fill()
        NSString(string: "Raw canvas: click, drag, scroll here").draw(at: NSPoint(x: 15, y: 35), withAttributes: [.font: NSFont.systemFont(ofSize: 15)])
    }
    override func mouseDown(with event: NSEvent) { clicks += 1; dragged = false; changed?() }
    override func mouseDragged(with event: NSEvent) { dragged = true }
    override func mouseUp(with event: NSEvent) { if dragged { drags += 1 }; changed?() }
    override func rightMouseDown(with event: NSEvent) { rights += 1; changed?() }
    override func scrollWheel(with event: NSEvent) { wheels += 1; changed?() }
}

final class Delegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    let counter = NSTextField(labelWithString: "Count: 0")
    var count = 0
    let canvas = Canvas(frame: NSRect(x: 30, y: 380, width: 480, height: 120))
    let canvasStatus = NSTextField(labelWithString: "Canvas clicks: 0 drags: 0 wheels: 0 rights: 0")
    var input: NSTextField!
    var scrollView: NSScrollView!
    var oracleTimer: Timer?
    func updateOracle() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "--oracle"), arguments.indices.contains(index + 1) else { return }
        func screenRect(_ rect: NSRect) -> [String: Double] {
            ["x": rect.minX, "y": (NSScreen.screens.first?.frame.maxY ?? 0) - rect.maxY, "width": rect.width, "height": rect.height]
        }
        let value: [String: Any] = ["pid": ProcessInfo.processInfo.processIdentifier, "text": input?.stringValue ?? "",
            "count": count, "canvasClicks": canvas.clicks, "canvasDrags": canvas.drags, "canvasWheels": canvas.wheels,
            "canvasRights": canvas.rights, "scrollY": scrollView?.contentView.bounds.origin.y ?? 0,
            "windowId": window?.windowNumber ?? 0, "window": screenRect(window.frame),
            "canvas": screenRect(window.convertToScreen(canvas.convert(canvas.bounds, to: nil))),
            "input": screenRect(window.convertToScreen(input.convert(input.bounds, to: nil))),
            "scroll": screenRect(window.convertToScreen(scrollView.convert(scrollView.bounds, to: nil)))]
        if let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) {
            try? data.write(to: URL(fileURLWithPath: arguments[index + 1]), options: [.atomic])
        }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let main = NSMenu()
        let applicationItem = NSMenuItem()
        let applicationMenu = NSMenu(title: "Open CUA Fixture")
        applicationMenu.addItem(NSMenuItem(title: "Quit Open CUA Fixture", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        applicationItem.submenu = applicationMenu
        main.addItem(applicationItem)
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [("Select All", "selectAll:", "a"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Undo", "undo:", "z")] {
            edit.addItem(NSMenuItem(title: title, action: Selector(action), keyEquivalent: key))
        }
        editItem.submenu = edit; main.addItem(editItem); NSApp.mainMenu = main
        window = NSWindow(contentRect: NSRect(x: 80, y: 100, width: 560, height: 570), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Open Computer Use Test"
        let content = window.contentView!
        canvas.setAccessibilityElement(true)
        canvas.setAccessibilityRole(.group)
        canvas.setAccessibilityIdentifier("test-canvas")
        content.addSubview(canvas)
        canvasStatus.frame = NSRect(x: 30, y: 525, width: 490, height: 25)
        canvasStatus.setAccessibilityIdentifier("test-canvas-status")
        content.addSubview(canvasStatus)
        canvas.changed = { [weak self] in
            guard let self else { return }
            self.canvasStatus.stringValue = "Canvas clicks: \(self.canvas.clicks) drags: \(self.canvas.drags) wheels: \(self.canvas.wheels) rights: \(self.canvas.rights)"
        }
        let text = NSTextField(string: "initial text")
        input = text
        text.frame = NSRect(x: 30, y: 265, width: 480, height: 30)
        text.setAccessibilityIdentifier("test-input")
        content.addSubview(text)
        let button = NSButton(title: "Increment", target: self, action: #selector(increment))
        button.frame = NSRect(x: 30, y: 205, width: 150, height: 35)
        button.setAccessibilityIdentifier("test-increment")
        content.addSubview(button)
        counter.frame = NSRect(x: 210, y: 210, width: 200, height: 25)
        counter.setAccessibilityIdentifier("test-counter")
        content.addSubview(counter)
        let scroll = NSScrollView(frame: NSRect(x: 30, y: 20, width: 480, height: 160))
        scrollView = scroll
        scroll.hasVerticalScroller = true
        let document = NSTextView(frame: NSRect(x: 0, y: 0, width: 460, height: 1800))
        document.string = (1...80).map { "Test line \($0)" }.joined(separator: "\n")
        document.setAccessibilityIdentifier("test-scroll-text")
        scroll.documentView = document
        content.addSubview(scroll)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(text)
        oracleTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.updateOracle() }
        updateOracle()
    }
    @objc func increment() { count += 1; counter.stringValue = "Count: \(count)" }
}
let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
