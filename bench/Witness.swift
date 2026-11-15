import AppKit
import CoreGraphics

let output = CommandLine.arguments[1]
let started = Date()
let initialApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
let initialPoint = CGEvent(source: nil)?.location ?? .zero
var samples = 0, frontChanges = 0
var maxCursorDistance = 0.0
var episodes: [[String: Any]] = []
var lastApp = initialApp
func sample() {
    samples += 1
    let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
    let point = CGEvent(source: nil)?.location ?? .zero
    maxCursorDistance = max(maxCursorDistance, hypot(point.x - initialPoint.x, point.y - initialPoint.y))
    if app != lastApp {
        frontChanges += 1; lastApp = app
        episodes.append(["ms": Int(Date().timeIntervalSince(started) * 1000), "app": app])
    }
    let result: [String: Any] = ["initialApp": initialApp, "currentApp": app, "samples": samples,
        "foregroundChanges": frontChanges, "maxCursorDistance": maxCursorDistance, "episodes": episodes]
    if let data = try? JSONSerialization.data(withJSONObject: result) { try? data.write(to: URL(fileURLWithPath: output), options: [.atomic]) }
}
_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
let timer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in sample() }
sample()
RunLoop.main.run()
