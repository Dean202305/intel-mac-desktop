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
    return ["stopped": FileManager.default.fileExists(atPath: stopURL.path), "accessibility": AXIsProcessTrusted(), "screenRecording": CGPreflightScreenCaptureAccess(),
            "inputMonitoring": CGPreflightListenEventAccess(), "locked": locked(),
            "macOS": ProcessInfo.processInfo.operatingSystemVersionString,
            "coordinateSystem": "global display points, origin at top-left; screenshot provides mapping"]
}
func inputGuard() throws {
    guard !locked() else { throw DesktopError("Screen is locked. Unlock this Mac first; Locked Use is unsupported.") }
    guard AXIsProcessTrusted() else { throw DesktopError("Enable Accessibility for Intel Mac Desktop (or its responsible ChatGPT process), then retry.") }
    guard !FileManager.default.fileExists(atPath: stopURL.path) else { throw DesktopError("Desktop input disabled by STOP file. Remove it to resume.") }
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
    if target.isActive { return target }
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
    let (raw, bounds) = try capture(args)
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
func performCommand(_ command: String, _ args: [String: Any]) throws -> [String: Any] {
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
    case "windows": return try listWindows(args)
    case "click", "move", "drag", "scroll": return try pointer(command, args)
    case "type": return try typeText(args)
    case "key":
        let key = try text(args, "key").lowercased()
        guard let code = keys[key] else { throw DesktopError("Unsupported key") }
        var flags: CGEventFlags = []
        for modifier in args["modifiers"] as? [String] ?? [] {
            switch modifier { case "command": flags.insert(.maskCommand); case "shift": flags.insert(.maskShift)
            case "option": flags.insert(.maskAlternate); case "control": flags.insert(.maskControl)
            default: throw DesktopError("Unsupported modifier") }
        }
        let target = try focus(args)
        let before = focusedElement(target)
        try requireFront(target)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { throw DesktopError("Keyboard event failed") }
            event.flags = down ? flags : []; event.post(tap: .cghidEventTap)
        }
        return feedback(target, before: before)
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

func respond(_ data: Data) {
    do {
        guard let request = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let command = request["command"] as? String else { throw DesktopError("Expected JSON command") }
        let arguments = request["arguments"] as? [String: Any] ?? [:]
        let result: [String: Any]
        if ["activate", "click", "drag", "move", "scroll", "key", "type"].contains(command) {
            result = try withInputLock { try performCommand(command, arguments) }
        } else {
            result = try performCommand(command, arguments)
        }
        emit(["ok": true, "result": result] as [String: Any])
    } catch {
        emit(["ok": false, "error": String(describing: error)] as [String: Any])
    }
}

_ = NSApplication.shared
if CommandLine.arguments.contains("--fixture") {
    Fixture().run()
} else if CommandLine.arguments.contains("--worker") {
    NSApplication.shared.setActivationPolicy(.prohibited)
    DispatchQueue.global().async {
        while let line = readLine() {
            DispatchQueue.main.sync { autoreleasepool { respond(Data(line.utf8)) } }
        }
        DispatchQueue.main.async { NSApplication.shared.terminate(nil) }
    }
    NSApplication.shared.run()
} else if CommandLine.arguments.contains("--menu") || isatty(STDIN_FILENO) != 0 || fcntl(STDIN_FILENO, F_GETFL) < 0 {
    try DesktopMenu().run()
} else {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    if data.isEmpty {
        try DesktopMenu().run()
    } else {
        respond(data)
    }
}
