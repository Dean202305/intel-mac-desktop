import AppKit
import ApplicationServices

func requireFront(_ target: NSRunningApplication) throws {
    try inputGuard()
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier
    else { throw DesktopError("Target lost focus. Input stopped.") }
}

func focusedElement(_ target: NSRunningApplication) -> AXUIElement? {
    let root = AXUIElementCreateApplication(target.processIdentifier)
    AXUIElementSetMessagingTimeout(root, 0.3)
    guard let value = axValue(root, "AXFocusedUIElement"), CFGetTypeID(value) == AXUIElementGetTypeID()
    else { return nil }
    let element = value as! AXUIElement
    AXUIElementSetMessagingTimeout(element, 0.3)
    return element
}

func feedback(_ target: NSRunningApplication, before: AXUIElement?) -> [String: Any] {
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.025))
    let after = focusedElement(target)
    var result: [String: Any] = ["sent": true, "targetFrontmost": target.isActive]
    if let after = after {
        result["focusedRole"] = axValue(after, "AXRole") as? String
        if let before = before { result["focusChanged"] = !CFEqual(before, after) }
    }
    return result
}

func typeText(_ args: [String: Any]) throws -> [String: Any] {
    let value = try text(args, "text")
    let start = args["startAt"] as? Int ?? 0
    let length = value.utf16.count
    guard length <= 10000, (0..<length).contains(start) else { throw DesktopError("Invalid length or offset") }
    var batches = [[UInt16]]()
    var batch = [UInt16]()
    var offset = 0
    for character in value {
        let units = Array(String(character).utf16)
        offset += units.count
        if offset <= start { continue }
        guard offset - units.count >= start, units.count <= 20 else {
            throw DesktopError("Offset splits a character or character exceeds 20 UTF-16 units")
        }
        if batch.count + units.count > 20 {
            batches.append(batch)
            batch = []
        }
        batch.append(contentsOf: units)
    }
    if !batch.isEmpty { batches.append(batch) }
    let target = try focus(args)
    let field = focusedElement(target)
    let selection = field.flatMap(selectedRange)
    let initialCount = field.flatMap { axValue($0, "AXNumberOfCharacters") as? Int }
    let deadline = ProcessInfo.processInfo.systemUptime + 38
    var next = start
    do {
        for units in batches {
            guard ProcessInfo.processInfo.systemUptime < deadline else {
                throw DesktopError("Typing deadline reached")
            }
            try requireFront(target)
            if let field = field {
                guard let current = focusedElement(target), CFEqual(field, current)
                else { throw DesktopError("Focused control changed") }
            }
            guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false)
            else { throw DesktopError("Keyboard event failed") }
            for event in [down, up] {
                units.withUnsafeBufferPointer { event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: $0.baseAddress!) }
                event.flags = []
                event.post(tap: .cghidEventTap)
            }
            next += units.count
            if next < length { usleep(6000) }
        }
    } catch {
        throw DesktopError("\(error); nextOffset=\(next) UTF-16 units posted. Check field before resuming.")
    }
    var result = feedback(target, before: field)
    result["nextOffset"] = next
    result["characters"] = batches.reduce(0) { $0 + String(decoding: $1, as: UTF16.self).count }
    if let field = field, let initial = initialCount, let final = axValue(field, "AXNumberOfCharacters") as? Int {
        result["characterCountDelta"] = final - initial
        if let range = selection {
            result["lengthVerified"] = final == initial - range.length + next - start
        }
    }
    return result
}

let keys: [String: CGKeyCode] = [
    "a":0,"s":1,"d":2,"f":3,"h":4,"g":5,"z":6,"x":7,"c":8,"v":9,"b":11,
    "q":12,"w":13,"e":14,"r":15,"y":16,"t":17,"1":18,"2":19,"3":20,"4":21,
    "6":22,"5":23,"=":24,"9":25,"7":26,"-":27,"8":28,"0":29,"]":30,"o":31,
    "u":32,"[":33,"i":34,"p":35,"return":36,"l":37,"j":38,"'":39,"k":40,
    ";":41,"\\":42,",":43,"/":44,"n":45,"m":46,".":47,"tab":48,"space":49,
    "`":50,"delete":51,"escape":53,"home":115,"pageup":116,"forwarddelete":117,
    "end":119,"pagedown":121,"left":123,"right":124,"down":125,"up":126,
    "f1":122,"f2":120,"f3":99,"f4":118,"f5":96,"f6":97,"f7":98,"f8":100,
    "f9":101,"f10":109,"f11":103,"f12":111,"f13":105,"f14":107,"f15":113,
    "f16":106,"f17":64,"f18":79,"f19":80,"f20":90
]

// Serialize foreground gestures across chats without queuing stale clicks.
func withInputLock<T>(_ operation: () throws -> T) throws -> T {
    let directory = stopURL.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let fd = open(directory.appendingPathComponent("input.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw DesktopError("Cannot open input lock") }
    defer { close(fd) }
    guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
        throw DesktopError("Another session is controlling the desktop. Observe again before retrying.")
    }
    return try operation()
}

func selectedRange(_ field: AXUIElement) -> CFRange? {
    guard let value = axValue(field, "AXSelectedTextRange"), CFGetTypeID(value) == AXValueGetTypeID()
    else { return nil }
    var range = CFRange()
    return AXValueGetValue(value as! AXValue, .cfRange, &range) ? range : nil
}
