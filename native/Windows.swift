import AppKit
import ApplicationServices

func rectData(_ rect: CGRect) -> [String: CGFloat] {
    ["x": rect.minX, "y": rect.minY, "width": rect.width, "height": rect.height]
}

struct Window {
    let id: CGWindowID
    let pid: pid_t
    let bounds: CGRect

    init?(_ info: [String: Any]) {
        guard let id = info[kCGWindowNumber as String] as? CGWindowID,
              let pid = info[kCGWindowOwnerPID as String] as? pid_t,
              let rect = info[kCGWindowBounds as String] as? [String: Any],
              let bounds = CGRect(dictionaryRepresentation: rect as CFDictionary),
              (info[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return nil }
        self.id = id
        self.pid = pid
        self.bounds = bounds
    }
}

func visibleWindows() throws -> [Window] {
    guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                              kCGNullWindowID) as? [[String: Any]] else {
        throw DesktopError("Cannot query visible windows")
    }
    return info.compactMap(Window.init)
}

func displays() throws -> [CGDirectDisplayID] {
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
        throw DesktopError("No active display")
    }
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    guard CGGetActiveDisplayList(count, &ids, &count) == .success else {
        throw DesktopError("Cannot list displays")
    }
    return Array(ids.prefix(Int(count)))
}

func listWindows(_ args: [String: Any]) throws -> [String: Any] {
    guard !locked() else { throw DesktopError("Unlock the Mac first") }
    let filter = args["bundleId"] as? String
    let windows = try visibleWindows().compactMap { window -> [String: Any]? in
        guard let running = NSRunningApplication(processIdentifier: window.pid),
              running.activationPolicy == .regular, let id = running.bundleIdentifier,
              filter == nil || filter == id else { return nil }
        return ["windowId": window.id, "bundleId": id, "bounds": rectData(window.bounds)]
    }
    let screens = try displays().map { id -> [String: Any] in
        ["displayId": id, "main": id == CGMainDisplayID(), "bounds": rectData(CGDisplayBounds(id))]
    }
    return ["windows": windows, "displays": screens]
}

func capture(_ args: [String: Any]) throws -> (CGImage, CGRect) {
    if let id = args["windowId"] as? CGWindowID {
        let target = try app(args)
        guard args["displayId"] == nil,
              let window = try visibleWindows().first(where: { $0.id == id && $0.pid == target.processIdentifier }),
              let image = CGWindowListCreateImage(.null, .optionIncludingWindow, id, [.boundsIgnoreFraming, .bestResolution])
        else { throw DesktopError("Window unavailable, mismatched application or conflicting displayId") }
        return (image, window.bounds)
    }
    guard args["bundleId"] == nil else { throw DesktopError("Supply windowId with bundleId") }
    let id = args["displayId"] as? CGDirectDisplayID ?? CGMainDisplayID()
    guard try displays().contains(id), let image = CGDisplayCreateImage(id) else {
        throw DesktopError("Display unavailable")
    }
    return (image, CGDisplayBounds(id))
}

func verifyPoint(_ point: CGPoint, target: NSRunningApplication, windowId: CGWindowID?) throws {
    try requireFront(target)
    // Transparent system overlays can cover the desktop. AX hit testing below identifies the actual recipient.
    guard try displays().contains(where: { CGDisplayBounds($0).contains(point) }),
          let top = try visibleWindows().first(where: { $0.pid == target.processIdentifier && $0.bounds.contains(point) }),
          windowId == nil || windowId == top.id else {
        throw DesktopError("Point is outside the target window or obscured. Observe again.")
    }
    var hit: AXUIElement?
    var pid: pid_t = 0
    let system = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(system, 0.4)
    guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
          let element = hit, AXUIElementGetPid(element, &pid) == .success, pid == top.pid else {
        throw DesktopError("Cannot confirm control under pointer")
    }
    try requireFront(target)
}

func mouseEvent(_ kind: CGEventType, at point: CGPoint, button: CGMouseButton = .left, count: Int = 0) throws {
    guard let event = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: point, mouseButton: button)
    else { throw DesktopError("Cannot create pointer event") }
    if count > 0 { event.setIntegerValueField(.mouseEventClickState, value: Int64(count)) }
    event.post(tap: .cghidEventTap)
}

func pointer(_ command: String, _ args: [String: Any]) throws -> [String: Any] {
    let point: CGPoint
    if command == "scroll", args["x"] == nil, args["y"] == nil, let current = CGEvent(source: nil) {
        point = current.location
    } else {
        point = CGPoint(x: try number(args, "x"), y: try number(args, "y"))
    }
    let target = try focus(args)
    let window = args["windowId"] as? CGWindowID
    let before = focusedElement(target)
    try verifyPoint(point, target: target, windowId: window)
    switch command {
    case "move":
        try mouseEvent(.mouseMoved, at: point)
    case "drag":
        let end = CGPoint(x: try number(args, "toX"), y: try number(args, "toY"))
        try verifyPoint(end, target: target, windowId: window)
        let ms = args["durationMs"] as? Int ?? 300
        guard (80...3000).contains(ms) else { throw DesktopError("Invalid duration") }
        let steps = max(4, ms / 16)
        var last = point
        try mouseEvent(.leftMouseDown, at: point, count: 1)
        defer { try? mouseEvent(.leftMouseUp, at: last, count: 1) }
        for index in 1...steps {
            usleep(useconds_t(ms * 1000 / steps))
            try requireFront(target)
            let fraction = CGFloat(index) / CGFloat(steps)
            let next = CGPoint(x: point.x + (end.x - point.x) * fraction,
                               y: point.y + (end.y - point.y) * fraction)
            if index == steps { try verifyPoint(end, target: target, windowId: window) }
            try mouseEvent(.leftMouseDragged, at: next, count: 1)
            last = next
        }
    case "scroll":
        let amount = try number(args, "lines")
        guard amount.rounded() == amount, (-100...100).contains(amount),
              let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
                                  wheel1: Int32(amount), wheel2: 0, wheel3: 0)
        else { throw DesktopError("Invalid scroll amount") }
        event.location = point
        event.post(tap: .cghidEventTap)
    default:
        let right = args["button"] as? String == "right"
        let count = args["count"] as? Int ?? 1
        guard (1...2).contains(count) else { throw DesktopError("Invalid click count") }
        for index in 1...count {
            if index > 1 {
                usleep(50000)
                try verifyPoint(point, target: target, windowId: window)
            }
            try mouseEvent(right ? .rightMouseDown : .leftMouseDown, at: point,
                           button: right ? .right : .left, count: index)
            try mouseEvent(right ? .rightMouseUp : .leftMouseUp, at: point,
                           button: right ? .right : .left, count: index)
        }
    }
    return feedback(target, before: before)
}
