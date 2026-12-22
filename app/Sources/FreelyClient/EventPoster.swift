import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import FreelyCore

/// Where OS events go.
public enum PostTarget: Hashable, Sendable {
    /// The HID event stream (drive mode): moves the real pointer.
    case system
    /// One process (background mode): the real pointer does not move.
    case process(pid_t)
}

public protocol EventPoster: AnyObject {
    func post(_ e: OSEvent, to target: PostTarget) throws
}

public enum PostError: Error, CustomStringConvertible, Equatable {
    case createFailed(String)
    case noPostAccess
    public var description: String {
        switch self {
        case .createFailed(let k): return "could not create \(k) event"
        case .noPostAccess: return "no permission to post events (Accessibility)"
        }
    }
}

/// Records events instead of posting them (dry-run and tests).
public final class RecordingPoster: EventPoster {
    public private(set) var log: [(OSEvent, PostTarget)] = []
    public init() {}
    public func post(_ e: OSEvent, to target: PostTarget) throws { log.append((e, target)) }
    public func clear() { log.removeAll() }
}

/// Builds CGEvents tagged with `Freely.eventTag` and posts them.
public final class CGEventPoster: EventPoster {
    let source: CGEventSource?
    /// Notified right before we post a key/unicode event with modifiers so the
    /// listen-only input tap can ignore synthesized `flagsChanged` echoes.
    public var onModifierPosted: (() -> Void)?
    /// Last position we sent to each target, used for button events without coordinates.
    var lastPoint: [PostTarget: CGPoint] = [:]

    public init() {
        source = CGEventSource(stateID: .privateState)
        source?.userData = Freely.eventTag
        // Let our events through right after real user input.
        source?.localEventsSuppressionInterval = 0
    }

    public static var canPost: Bool { CGPreflightPostEventAccess() }

    /// kCGMouseEventWindowUnderMousePointer(ThatCanHandleThisEvent).
    static let windowUnderPointer = CGEventField(rawValue: 91)!
    static let windowThatCanHandle = CGEventField(rawValue: 92)!

    private static let lock = NSLock()
    private static var eventCounter: Int = 1000

    private static func nextEventNumber() -> Int {
        lock.withLock {
            eventCounter += 1
            return eventCounter
        }
    }

    private static func primaryScreenHeight() -> Double {
        let h = Double(CGDisplayBounds(CGMainDisplayID()).height)
        return h > 0 ? h : 1440.0
    }

    /// The target app's window id and bounds under `p`, else its frontmost normal window.
    public static func windowInfo(pid: pid_t, at p: CGPoint) -> (id: CGWindowID, bounds: CGRect)? {
        for option in [CGWindowListOption([.optionOnScreenOnly, .excludeDesktopElements]),
                       CGWindowListOption([.optionAll, .excludeDesktopElements])] {
            guard let info = CGWindowListCopyWindowInfo(option, kCGNullWindowID) as? [[String: Any]] else {
                continue
            }
            var fallback: (CGWindowID, CGRect)?
            for w in info {
                guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid,
                      (w[kCGWindowLayer as String] as? Int) == 0,
                      let id = w[kCGWindowNumber as String] as? CGWindowID,
                      let b = w[kCGWindowBounds as String] as? [String: CGFloat]
                else { continue }
                let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
                guard r.width > 1, r.height > 1 else { continue }
                if r.contains(p) { return (id, r) }
                if fallback == nil { fallback = (id, r) }
            }
            if let fallback { return fallback }
        }
        return nil
    }

    /// The target app's on-screen window under `p`, else its frontmost normal window.
    public static func windowID(pid: pid_t, at p: CGPoint) -> CGWindowID? {
        windowInfo(pid: pid, at: p)?.id
    }

    /// True if `pid` owns a normal (layer 0) window whose bounds contain `point`, even when occluded.
    public static func windowContains(pid: pid_t, point: CGPoint) -> Bool {
        guard let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for w in info {
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat]
            else { continue }
            let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
            if r.width > 1, r.height > 1, r.contains(point) { return true }
        }
        return false
    }

    private static func toNSFlags(_ flags: UInt64) -> NSEvent.ModifierFlags {
        let cg = CGEventFlags(rawValue: flags)
        var out: NSEvent.ModifierFlags = []
        if cg.contains(.maskCommand) { out.insert(.command) }
        if cg.contains(.maskControl) { out.insert(.control) }
        if cg.contains(.maskAlternate) { out.insert(.option) }
        if cg.contains(.maskShift) { out.insert(.shift) }
        if cg.contains(.maskSecondaryFn) { out.insert(.function) }
        return out
    }

    private static func keyChars(for key: String, flags: UInt64) -> (String, String) {
        switch key.lowercased() {
        case "return", "enter": return ("\r", "\r")
        case "tab": return ("\t", "\t")
        case "space": return (" ", " ")
        case "escape": return ("\u{1b}", "\u{1b}")
        case "backspace": return ("\u{7f}", "\u{7f}")
        case "delete": return ("\u{f728}", "\u{f728}")
        default: break
        }
        if key.count == 1, let ch = key.first {
            let base = ch.lowercased()
            let shifted = CGEventFlags(rawValue: flags).contains(.maskShift) ? ch.uppercased() : base
            return (shifted, base)
        }
        return ("", "")
    }

    private func withKeyWindow(pid: pid_t, targetID: CGWindowID, body: () -> Void) {
        guard targetID != 0 else { body(); return }
        let appEl = AXUIElementCreateApplication(pid)
        var prevRef: CFTypeRef?
        let prevMain = (AXUIElementCopyAttributeValue(appEl, kAXMainWindowAttribute as CFString, &prevRef) == .success)
            ? prevRef.map { $0 as! AXUIElement } : nil
        if let prevMain {
            if let num = Self.axWindowID(of: prevMain), num == targetID {
                body()
                return
            }
        }
        var winsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &winsRef) == .success,
              let wins = winsRef as? [AXUIElement],
              let targetWin = wins.first(where: { Self.axWindowID(of: $0) == targetID })
        else {
            body()
            return
        }
        let switched = AXUIElementSetAttributeValue(targetWin, kAXMainAttribute as CFString, kCFBooleanTrue) == .success
        defer {
            if switched, let prevMain {
                _ = AXUIElementSetAttributeValue(prevMain, kAXMainAttribute as CFString, kCFBooleanTrue)
            }
        }
        body()
    }

    private static func axWindowID(of el: AXUIElement) -> CGWindowID? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef
        else { return nil }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        guard AXValueGetValue(posRef as! AXValue, .cgPoint, &pt),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &sz)
        else { return nil }
        guard let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for w in info {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let wid = w[kCGWindowNumber as String] as? CGWindowID
            else { continue }
            if abs(Double(b["X"] ?? 0) - Double(pt.x)) < 2 &&
               abs(Double(b["Y"] ?? 0) - Double(pt.y)) < 2 &&
               abs(Double(b["Width"] ?? 0) - Double(sz.width)) < 2 &&
               abs(Double(b["Height"] ?? 0) - Double(sz.height)) < 2 {
                return wid
            }
        }
        return nil
    }

    func tag(_ ev: CGEvent, flags: UInt64) {
        ev.setIntegerValueField(.eventSourceUserData, value: Freely.eventTag)
        ev.flags = CGEventFlags(rawValue: flags)
    }

    func deliver(_ ev: CGEvent, _ target: PostTarget) {
        switch target {
        case .system: ev.post(tap: .cghidEventTap)
        case .process(let pid): ev.postToPid(pid)
        }
    }

    func mouseTypes(_ b: MouseButton) -> (down: CGEventType, up: CGEventType, drag: CGEventType, cg: CGMouseButton) {
        switch b {
        case .left: return (.leftMouseDown, .leftMouseUp, .leftMouseDragged, .left)
        case .right: return (.rightMouseDown, .rightMouseUp, .rightMouseDragged, .right)
        case .middle: return (.otherMouseDown, .otherMouseUp, .otherMouseDragged, .center)
        }
    }

    func currentPoint(_ target: PostTarget) -> CGPoint {
        if let p = lastPoint[target] { return p }
        return CGEvent(source: nil)?.location ?? .zero
    }

    private var downStrokes: [String: KeyStroke] = [:]

    public func post(_ e: OSEvent, to target: PostTarget) throws {
        let point = (e.x != nil && e.y != nil) ? CGPoint(x: e.x!, y: e.y!) : currentPoint(target)
        switch e.kind {
        case .sleep:
            if e.ms > 0 { usleep(useconds_t(e.ms) * 1000) }
        case .mouseMove, .mouseDown, .mouseUp, .mouseDrag:
            let t = mouseTypes(e.button)
            let type: CGEventType
            let nsType: NSEvent.EventType
            switch e.kind {
            case .mouseMove: type = .mouseMoved; nsType = .mouseMoved
            case .mouseDown:
                type = t.down
                nsType = e.button == .right ? .rightMouseDown : (e.button == .middle ? .otherMouseDown : .leftMouseDown)
            case .mouseUp:
                type = t.up
                nsType = e.button == .right ? .rightMouseUp : (e.button == .middle ? .otherMouseUp : .leftMouseUp)
            default:
                type = t.drag
                nsType = e.button == .right ? .rightMouseDragged : (e.button == .middle ? .otherMouseDragged : .leftMouseDragged)
            }
            if case .process(let pid) = target, let win = Self.windowInfo(pid: pid, at: point) {
                let localX = point.x - win.bounds.minX
                let localY = point.y - win.bounds.minY
                let nsLoc = CGPoint(x: localX, y: Self.primaryScreenHeight() - localY)
                let evNum = e.kind == .mouseMove ? 0 : Self.nextEventNumber()
                let pressure: Float = (e.kind == .mouseDown || e.kind == .mouseDrag) ? 1.0 : 0.0
                if let nsEv = NSEvent.mouseEvent(
                    with: nsType,
                    location: nsLoc,
                    modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: Int(win.id),
                    context: nil,
                    eventNumber: evNum,
                    clickCount: (e.kind == .mouseDown || e.kind == .mouseUp) ? e.clickState : 1,
                    pressure: pressure
                ), let ev = nsEv.cgEvent {
                    ev.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(pid))
                    ev.setIntegerValueField(Self.windowUnderPointer, value: Int64(win.id))
                    ev.setIntegerValueField(Self.windowThatCanHandle, value: Int64(win.id))
                    if e.kind == .mouseDown || e.kind == .mouseUp {
                        ev.setIntegerValueField(.mouseEventClickState, value: Int64(e.clickState))
                    }
                    tag(ev, flags: e.flags)
                    deliver(ev, target)
                    lastPoint[target] = point
                    return
                }
            }
            guard let ev = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: t.cg) else {
                throw PostError.createFailed(e.kind.rawValue)
            }
            if e.kind == .mouseDown || e.kind == .mouseUp {
                ev.setIntegerValueField(.mouseEventClickState, value: Int64(e.clickState))
            }
            if case .process(let pid) = target, let wid = Self.windowID(pid: pid, at: point) {
                // Events posted to a process skip the window server's hit test;
                // without a window number AppKit cannot route the click.
                ev.setIntegerValueField(Self.windowUnderPointer, value: Int64(wid))
                ev.setIntegerValueField(Self.windowThatCanHandle, value: Int64(wid))
            }
            tag(ev, flags: e.flags)
            deliver(ev, target)
            lastPoint[target] = point
        case .keyDown, .keyUp:
            // Character keys follow the user's layout (AZERTY code 0 is "q").
            guard let key = e.key, let stroke = downStrokes[key] ?? KeyboardLayout.shared.resolveStroke(key) else {
                throw PostError.createFailed(e.kind.rawValue)
            }
            let combinedFlags = e.flags | stroke.flags
            if case .process(let pid) = target, let winID = Self.windowID(pid: pid, at: currentPoint(target)) {
                let (chars, charsIgnoring) = Self.keyChars(for: key, flags: combinedFlags)
                if let nsEv = NSEvent.keyEvent(
                    with: e.kind == .keyDown ? .keyDown : .keyUp,
                    location: .zero,
                    modifierFlags: Self.toNSFlags(combinedFlags),
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: Int(winID),
                    context: nil,
                    characters: chars,
                    charactersIgnoringModifiers: charsIgnoring,
                    isARepeat: false,
                    keyCode: CGKeyCode(stroke.code)
                ), let ev = nsEv.cgEvent {
                    tag(ev, flags: combinedFlags)
                    if combinedFlags != 0 || Keys.modifierFlags[key] != nil { onModifierPosted?() }
                    withKeyWindow(pid: pid, targetID: winID) { deliver(ev, target) }
                    downStrokes[key] = e.kind == .keyDown ? stroke : nil
                    return
                }
            }
            guard let ev = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(stroke.code), keyDown: e.kind == .keyDown) else {
                throw PostError.createFailed(e.kind.rawValue)
            }
            tag(ev, flags: combinedFlags)
            if combinedFlags != 0 || Keys.modifierFlags[key] != nil { onModifierPosted?() }
            deliver(ev, target)
            downStrokes[key] = e.kind == .keyDown ? stroke : nil
        case .unicode:
            let str = e.text ?? ""
            if case .process(let pid) = target, let winID = Self.windowID(pid: pid, at: currentPoint(target)) {
                withKeyWindow(pid: pid, targetID: winID) {
                    for ch in str {
                        let s = String(ch)
                        if ch == "\n" || ch == "\r" {
                            if let nsEv = NSEvent.keyEvent(
                                with: .keyDown, location: .zero, modifierFlags: Self.toNSFlags(e.flags),
                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: Int(winID),
                                context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                                isARepeat: false, keyCode: 36
                            )?.cgEvent {
                                tag(nsEv, flags: e.flags); deliver(nsEv, target)
                            }
                            if let nsEv = NSEvent.keyEvent(
                                with: .keyUp, location: .zero, modifierFlags: Self.toNSFlags(e.flags),
                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: Int(winID),
                                context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                                isARepeat: false, keyCode: 36
                            )?.cgEvent {
                                tag(nsEv, flags: e.flags); deliver(nsEv, target)
                            }
                        } else if ch == "\t" {
                            for down in [true, false] {
                                if let nsEv = NSEvent.keyEvent(
                                    with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: Self.toNSFlags(e.flags),
                                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: Int(winID),
                                    context: nil, characters: "\t", charactersIgnoringModifiers: "\t",
                                    isARepeat: false, keyCode: 48
                                )?.cgEvent {
                                    tag(nsEv, flags: e.flags); deliver(nsEv, target)
                                }
                            }
                        } else {
                            let units = Array(s.utf16)
                            let stroke = ch.isASCII ? KeyboardLayout.shared.resolveStroke(s.lowercased()) : nil
                            let upperFlag: UInt64 = (ch.isASCII && ch.isUppercase) ? (Keys.modifierFlags["shift"] ?? 0) : 0
                            let charFlags = e.flags | (stroke?.flags ?? 0) | upperFlag
                            let vk = CGKeyCode(stroke?.code ?? 0)
                            for down in [true, false] {
                                if let nsEv = NSEvent.keyEvent(
                                    with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: Self.toNSFlags(charFlags),
                                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: Int(winID),
                                    context: nil, characters: s, charactersIgnoringModifiers: s.lowercased(),
                                    isARepeat: false, keyCode: vk
                                )?.cgEvent {
                                    units.withUnsafeBufferPointer { nsEv.keyboardSetUnicodeString(stringLength: units.count, unicodeString: $0.baseAddress) }
                                    tag(nsEv, flags: charFlags)
                                    deliver(nsEv, target)
                                }
                            }
                        }
                        usleep(3_500)
                    }
                }
                return
            }
            let units = Array(str.utf16)
            for down in [true, false] {
                guard let ev = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else {
                    throw PostError.createFailed("unicode")
                }
                units.withUnsafeBufferPointer { ev.keyboardSetUnicodeString(stringLength: units.count, unicodeString: $0.baseAddress) }
                tag(ev, flags: e.flags)
                if e.flags != 0 { onModifierPosted?() }
                deliver(ev, target)
            }
        case .scroll:
            guard let ev = CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 2, wheel1: Int32(e.dy), wheel2: Int32(e.dx), wheel3: 0) else {
                throw PostError.createFailed("scroll")
            }
            ev.location = point
            tag(ev, flags: e.flags)
            deliver(ev, target)
        }
    }
}
