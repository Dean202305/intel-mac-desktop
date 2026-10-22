import AppKit
import ApplicationServices
import ImageIO
import UniformTypeIdentifiers

struct DesktopError: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

func emit(_ value: Any) {
    if let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) {
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write(Data([10]))
    }
}
func locked() -> Bool {
    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    return session == nil || session?["CGSSessionScreenIsLocked"] as? Bool == true
}
func status() -> [String: Any] {
    return ["accessibility": AXIsProcessTrusted(), "screenRecording": CGPreflightScreenCaptureAccess(),
            "inputMonitoring": CGPreflightListenEventAccess(), "locked": locked(),
            "macOS": ProcessInfo.processInfo.operatingSystemVersionString,
            "coordinateSystem": "global display points, origin at top-left; screenshot provides mapping"]
}
func inputGuard() throws {
    guard !locked() else { throw DesktopError("Screen is locked. Unlock this Mac first; Locked Use is unsupported.") }
    guard AXIsProcessTrusted() else { throw DesktopError("Enable Accessibility for Intel Mac Desktop (or its responsible ChatGPT process), then retry.") }
    let stop = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".codex/intel-mac-desktop/STOP")
    guard !FileManager.default.fileExists(atPath: stop.path) else { throw DesktopError("Desktop input disabled by STOP file. Remove it to resume.") }
}
func number(_ args: [String: Any], _ key: String) throws -> Double {
    guard let n = args[key] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else {
        throw DesktopError("Expected finite number: \(key)")
    }
    return n.doubleValue
}
func text(_ args: [String: Any], _ key: String) throws -> String {
    guard let s = args[key] as? String, !s.isEmpty else { throw DesktopError("Expected nonempty string: \(key)") }
    return s
}
func app(_ args: [String: Any]) throws -> NSRunningApplication {
    let id = try text(args, "bundleId")
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0.activationPolicy == .regular }) else {
        throw DesktopError("Application must already be running: \(id)")
    }
    return app
}
func focus(_ args: [String: Any]) throws -> NSRunningApplication {
    try inputGuard()
    let target = try app(args)
    guard target.activate(options: [.activateIgnoringOtherApps]) else { throw DesktopError("Cannot activate application") }
    for _ in 0..<20 {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier { return target }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    }
    throw DesktopError("Target app did not become frontmost; no input sent")
}
func axValue(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}
func tree(_ element: AXUIElement, depth: Int, remaining: inout Int) -> [String: Any] {
    guard remaining > 0 else { return ["truncated": true] }
    remaining -= 1
    var result: [String: Any] = [:]
    let secure = axValue(element, "AXSubrole") as? String == "AXSecureTextField"
    for name in ["AXRole", "AXTitle", "AXDescription", "AXIdentifier", "AXEnabled", "AXValue"] {
        if secure && name == "AXValue" { result[name] = "[secure field redacted]"; continue }
        if let value = axValue(element, name) {
            if let s = value as? String { result[name] = String(s.prefix(4000)) }
            else if let n = value as? NSNumber { result[name] = n }
        }
    }
    if let position = axValue(element, "AXPosition"), CFGetTypeID(position) == AXValueGetTypeID() {
        var p = CGPoint.zero
        if AXValueGetValue(position as! AXValue, .cgPoint, &p) { result["position"] = ["x": p.x, "y": p.y] }
    }
    if let size = axValue(element, "AXSize"), CFGetTypeID(size) == AXValueGetTypeID() {
        var s = CGSize.zero
        if AXValueGetValue(size as! AXValue, .cgSize, &s) { result["size"] = ["width": s.width, "height": s.height] }
    }
    if depth > 0, let children = axValue(element, "AXChildren") as? [AXUIElement] {
        var nodes: [[String: Any]] = []
        for child in children {
            if remaining <= 0 { result["truncated"] = true; break }
            nodes.append(tree(child, depth: depth - 1, remaining: &remaining))
        }
        result["children"] = nodes
    }
    return result
}
func screenshot(_ args: [String: Any]) throws -> [String: Any] {
    guard !locked(), CGPreflightScreenCaptureAccess() else { throw DesktopError("Unlock the Mac and grant Screen Recording first") }
    let display = CGMainDisplayID()
    let bounds = CGDisplayBounds(display)
    guard let raw = CGDisplayCreateImage(display) else { throw DesktopError("Screen capture failed") }
    let requested = (args["maxWidth"] as? NSNumber)?.intValue ?? 1440
    guard (320...2560).contains(requested) else { throw DesktopError("maxWidth must be 320...2560") }
    let width = min(raw.width, requested)
    let height = max(1, Int(Double(raw.height) * Double(width) / Double(raw.width)))
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw DesktopError("Image allocation failed") }
    ctx.draw(raw, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let image = ctx.makeImage() else { throw DesktopError("Image resize failed") }
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { throw DesktopError("PNG writer failed") }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw DesktopError("PNG encoding failed") }
    return ["image": data.base64EncodedString(options: []), "width": width, "height": height,
            "displayBounds": ["x": bounds.minX, "y": bounds.minY, "width": bounds.width, "height": bounds.height],
            "pointsPerImagePixelX": bounds.width / Double(width), "pointsPerImagePixelY": bounds.height / Double(height)]
}
func perform(_ command: String, _ args: [String: Any]) throws -> [String: Any] {
    switch command {
    case "permissions":
        if args["request"] as? Bool == true {
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
        }
        return status()
    case "apps":
        return ["apps": NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map {
            ["name": $0.localizedName ?? "", "bundleId": $0.bundleIdentifier ?? "", "pid": $0.processIdentifier,
             "frontmost": $0.isActive] as [String: Any]
        }]
    case "activate":
        let target = try focus(args)
        return ["activated": target.bundleIdentifier ?? ""]
    case "tree":
        guard !locked(), AXIsProcessTrusted() else { throw DesktopError("Unlock the Mac and grant Accessibility first") }
        let target = try app(args)
        let depth = (args["depth"] as? NSNumber)?.intValue ?? 5
        guard (1...10).contains(depth) else { throw DesktopError("depth must be 1...10") }
        var remaining = 300
        let root = AXUIElementCreateApplication(target.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 2)
        return ["tree": tree(root, depth: depth, remaining: &remaining), "nodes": 300 - remaining]
    case "screenshot": return try screenshot(args)
    case "click":
        let x = try number(args, "x"), y = try number(args, "y")
        guard CGDisplayBounds(CGMainDisplayID()).contains(CGPoint(x: x, y: y)) else { throw DesktopError("Point must lie inside main display") }
        let button = (args["button"] as? String) ?? "left"
        let count = (args["count"] as? NSNumber)?.intValue ?? 1
        guard ["left", "right"].contains(button), (1...2).contains(count) else { throw DesktopError("button left/right; count 1/2") }
        _ = try focus(args)
        let mouse: CGMouseButton = button == "left" ? .left : .right
        for index in 1...count {
            for kind: CGEventType in [button == "left" ? .leftMouseDown : .rightMouseDown, button == "left" ? .leftMouseUp : .rightMouseUp] {
                guard let event = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: mouse) else { throw DesktopError("Mouse event failed") }
                event.setIntegerValueField(.mouseEventClickState, value: Int64(index))
                event.post(tap: .cghidEventTap)
            }
            usleep(60000)
        }
        return ["sent": true]
    case "type":
        let value = try text(args, "text")
        guard value.utf16.count <= 10000 else { throw DesktopError("Text exceeds 10000 UTF-16 units") }
        let target = try focus(args)
        // Character boundaries preserve surrogate pairs; short batches support non-Latin text.
        for character in value {
            try inputGuard()
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier else { throw DesktopError("User changed foreground app; typing stopped") }
            let units = Array(String(character).utf16)
            guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else { throw DesktopError("Keyboard event failed") }
            units.withUnsafeBufferPointer { buffer in
                down.keyboardSetUnicodeString(stringLength: units.count, unicodeString: buffer.baseAddress!)
                up.keyboardSetUnicodeString(stringLength: units.count, unicodeString: buffer.baseAddress!)
            }
            down.flags = []; up.flags = []
            down.post(tap: .cghidEventTap); up.post(tap: .cghidEventTap)
            usleep(5000)
        }
        return ["sent": true, "characters": value.count]
    case "key":
        let keys: [String: CGKeyCode] = ["return":36,"tab":48,"space":49,"delete":51,"escape":53,"left":123,"right":124,"down":125,"up":126,"a":0,"c":8,"v":9,"x":7,"z":6,"s":1,"n":45,"w":13,"f":3]
        let key = try text(args, "key").lowercased()
        guard let code = keys[key] else { throw DesktopError("Unsupported key") }
        var flags: CGEventFlags = []
        for modifier in args["modifiers"] as? [String] ?? [] {
            switch modifier { case "command": flags.insert(.maskCommand); case "shift": flags.insert(.maskShift)
            case "option": flags.insert(.maskAlternate); case "control": flags.insert(.maskControl)
            default: throw DesktopError("Unsupported modifier") }
        }
        _ = try focus(args)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { throw DesktopError("Keyboard event failed") }
            event.flags = down ? flags : []; event.post(tap: .cghidEventTap)
        }
        usleep(60000)
        return ["sent": true]
    case "scroll":
        let amount = try number(args, "lines")
        guard amount.rounded() == amount, (-100...100).contains(amount) else { throw DesktopError("lines must be integer -100...100") }
        _ = try focus(args)
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: Int32(amount), wheel2: 0, wheel3: 0) else { throw DesktopError("Scroll event failed") }
        event.post(tap: .cghidEventTap)
        return ["sent": true]
    default: throw DesktopError("Unknown command")
    }
}

final class Fixture: NSObject {
    let field = NSTextField(string: "")
    let label = NSTextField(labelWithString: "Clicks: 0")
    var clicks = 0
    @objc func click() { clicks += 1; label.stringValue = "Clicks: \(clicks)" }
    func run() {
        NSApplication.shared.setActivationPolicy(.regular)
        let menu = NSMenu()
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = editMenu; menu.addItem(editItem)
        NSApplication.shared.mainMenu = menu
        let window = NSWindow(contentRect: NSRect(x: 200, y: 220, width: 440, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Intel Desktop Verification"
        field.frame = NSRect(x: 30, y: 125, width: 370, height: 30)
        field.setAccessibilityIdentifier("verification-text")
        let button = NSButton(title: "Test click", target: self, action: #selector(click))
        button.frame = NSRect(x: 30, y: 65, width: 140, height: 32)
        button.setAccessibilityIdentifier("verification-button")
        label.frame = NSRect(x: 190, y: 65, width: 170, height: 30)
        window.contentView?.addSubview(field); window.contentView?.addSubview(button); window.contentView?.addSubview(label)
        window.makeKeyAndOrderFront(nil); NSApplication.shared.activate(ignoringOtherApps: true)
        NSApplication.shared.run()
    }
}

_ = NSApplication.shared
if CommandLine.arguments.contains("--fixture") { Fixture().run() }
else {
    NSApplication.shared.setActivationPolicy(.prohibited)
    do {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        guard let request = try JSONSerialization.jsonObject(with: data) as? [String: Any], let command = request["command"] as? String else { throw DesktopError("Expected JSON command") }
        let result = try perform(command, request["arguments"] as? [String: Any] ?? [:])
        emit(["ok": true, "result": result] as [String: Any])
    } catch { emit(["ok": false, "error": String(describing: error)] as [String: Any]); exit(1) }
}
