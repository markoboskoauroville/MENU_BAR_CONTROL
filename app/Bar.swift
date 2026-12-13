import AppKit
import ApplicationServices

struct BarItem {
    let windowID: CGWindowID
    let pid: pid_t
    var frame: CGRect             // global, top-left origin (CGWindowList coordinates)
    let app: String               // the app's name
    let bundleID: String?
    let windowTitle: String       // the icon's own name (autosave name); empty without Screen Recording
    var axTitle: String = ""
    var axDescription: String = ""
    var axIdentifier: String = ""
    var ax: AXUIElement?
    var indexInApp = 0            // 0 = the app's right-most icon
    var pinned = false            // Clock, Control Centre: macOS keeps them at the right end
    var mine: Bool { pid == getpid() || (bundleID != nil && bundleID == Bundle.main.bundleIdentifier) }

    var id: String {
        let who = bundleID ?? app
        if !axIdentifier.isEmpty { return who + "#" + axIdentifier }
        if !windowTitle.isEmpty { return who + "#" + windowTitle }
        return who + "#" + String(indexInApp)
    }
    var detail: String {
        for s in [axDescription, axTitle, windowTitle] {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty && t != "Item-0" && t != "\u{2502}" { return t }
        }
        return ""
    }
    var movable: Bool { !pinned && !mine }
}

struct BarRead {
    var items: [BarItem]          // right to left
    var screen: CGRect            // the display read (global, top-left origin)
    var screenName: String
}

enum Bar {
    static let PREFIX = "NSStatusItem Preferred Position "
    static let statusLayer = Int(CGWindowLevelForKey(.statusWindow))

    static func cgRect(_ s: NSScreen) -> CGRect {
        let mainH = NSScreen.screens.first?.frame.height ?? s.frame.height
        return CGRect(x: s.frame.minX, y: mainH - s.frame.maxY, width: s.frame.width, height: s.frame.height)
    }

    static func read() -> BarRead {
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        let screens = NSScreen.screens.map { (cgRect($0), $0.localizedName) }
        var byScreen: [Int: [BarItem]] = [:]
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == statusLayer,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let f = CGRect(dictionaryRepresentation: bd as CFDictionary), f.width > 0, f.height <= 60,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let num = w[kCGWindowNumber as String] as? Int else { continue }
            guard let s = screens.firstIndex(where: { abs(f.minY - $0.0.minY) < 1 && f.midX >= $0.0.minX && f.midX < $0.0.maxX }) else { continue }
            let ra = NSRunningApplication(processIdentifier: pid)
            let owner = (w[kCGWindowOwnerName as String] as? String) ?? "?"
            byScreen[s, default: []].append(BarItem(
                windowID: CGWindowID(num), pid: pid, frame: f,
                app: ra?.localizedName ?? owner, bundleID: ra?.bundleIdentifier,
                windowTitle: (w[kCGWindowName as String] as? String) ?? ""))
        }
        let mainIdx = NSScreen.main.flatMap { m in NSScreen.screens.firstIndex(of: m) } ?? 0
        let pick = byScreen.keys.max { a, b in
            let ca = byScreen[a]!.count, cb = byScreen[b]!.count
            return ca != cb ? ca < cb : (b == mainIdx)
        }
        guard let si = pick else { return BarRead(items: [], screen: .zero, screenName: "") }
        var items = byScreen[si]!.sorted { $0.frame.minX > $1.frame.minX }
        var seen: [pid_t: Int] = [:]
        for i in items.indices { items[i].indexInApp = seen[items[i].pid, default: 0]; seen[items[i].pid, default: 0] += 1 }
        if Perm.accessibility { attachAX(&items) }
        markPinned(&items)
        return BarRead(items: items, screen: screens[si].0, screenName: screens[si].1)
    }

    static func attachAX(_ items: inout [BarItem]) {
        let pids = Set(items.map { $0.pid })
        for pid in pids {
            let app = AXUIElementCreateApplication(pid)
            _ = AXUIElementSetMessagingTimeout(app, 0.5)
            var bar: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, "AXExtrasMenuBar" as CFString, &bar) == .success, let barRef = bar,
                  CFGetTypeID(barRef) == AXUIElementGetTypeID() else { continue }
            let barEl = barRef as! AXUIElement
            var kidsRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(barEl, kAXChildrenAttribute as CFString, &kidsRef) == .success,
                  let kids = kidsRef as? [AXUIElement] else { continue }
            let withX: [(AXUIElement, CGFloat)] = kids.map { ($0, axPoint($0)?.x ?? 0) }
            let ordered = withX.sorted { $0.1 > $1.1 }.map { $0.0 }
            let mineIdx = items.indices.filter { items[$0].pid == pid }      // already right to left
            guard ordered.count == mineIdx.count else { continue }
            for (k, i) in mineIdx.enumerated() {
                let el = ordered[k]
                items[i].ax = el
                items[i].axTitle = axString(el, kAXTitleAttribute)
                items[i].axDescription = axString(el, kAXDescriptionAttribute)
                items[i].axIdentifier = axString(el, "AXIdentifier")
            }
        }
    }
    static func axString(_ el: AXUIElement, _ attr: String) -> String {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success else { return "" }
        return (v as? String) ?? ""
    }
    static func axPoint(_ el: AXUIElement) -> CGPoint? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &v) == .success, let val = v,
              CFGetTypeID(val) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(val as! AXValue, .cgPoint, &p) ? p : nil
    }

    static func markPinned(_ items: inout [BarItem]) {
        let pinnedIDs = ["com.apple.menuextra.clock", "com.apple.menuextra.controlcenter"]
        let pinnedTitles = ["Clock", "BentoBox"]
        var anyKnown = false
        for i in items.indices where items[i].bundleID == "com.apple.controlcenter" {
            if pinnedIDs.contains(items[i].axIdentifier) || pinnedTitles.contains(items[i].windowTitle) {
                items[i].pinned = true; anyKnown = true
            }
        }
        if !anyKnown {
            for i in items.indices.prefix(2) where items[i].bundleID == "com.apple.controlcenter" { items[i].pinned = true }
        }
    }

    static func picture(_ it: BarItem) -> NSImage? {
        if Perm.screenRecording,
           let cg = CGWindowListCreateImage(.null, .optionIncludingWindow, it.windowID, [.boundsIgnoreFraming, .bestResolution]),
           cg.width > 2 {
            return NSImage(cgImage: cg, size: NSSize(width: it.frame.width, height: it.frame.height))
        }
        return NSRunningApplication(processIdentifier: it.pid)?.icon
    }

    static func frame(of windowID: CGWindowID) -> CGRect? {
        guard let l = CGWindowListCopyWindowInfo([.optionIncludingWindow], windowID) as? [[String: Any]],
              let bd = l.first?[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: bd as CFDictionary)
    }


    static func barWindows(at f: CGRect) -> [(id: CGWindowID, pid: pid_t, frame: CGRect, named: Bool)] {
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        var out: [(id: CGWindowID, pid: pid_t, frame: CGRect, named: Bool)] = []
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == statusLayer,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bd as CFDictionary), r.width > 0, r.height <= 60,
                  abs(r.minY - f.minY) < 1,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let num = w[kCGWindowNumber as String] as? Int else { continue }
            out.append((CGWindowID(num), pid, r, !((w[kCGWindowName as String] as? String) ?? "").isEmpty))
        }
        return out.sorted { $0.frame.minX > $1.frame.minX }
    }
    static func isActiveBar(at f: CGRect) -> Bool {
        guard Perm.screenRecording else { return true }
        return barWindows(at: f).contains { $0.named }
    }
    static func activeBarTop() -> CGRect? {
        for s in NSScreen.screens {
            let r = cgRect(s)
            if barWindows(at: r).contains(where: { $0.named }) { return r }
        }
        return nil
    }
    static func copy(of w: CGWindowID, onBarAt top: CGRect) -> CGWindowID? {
        guard let f = frame(of: w) else { return nil }
        let here = barWindows(at: f)
        guard let me = here.first(where: { $0.id == w }) else { return nil }
        let rank = here.filter { $0.pid == me.pid && $0.frame.minX > me.frame.minX }.count
        let there = barWindows(at: top).filter { $0.pid == me.pid }
        return rank < there.count ? there[rank].id : nil
    }

    static func printBar() {
        let r = read()
        print("MENU BAR on \(r.screenName), right to left (\(r.items.count) icons); Accessibility \(Perm.accessibility ? "yes" : "no"), Screen Recording \(Perm.screenRecording ? "yes" : "no")")
        for (i, it) in r.items.enumerated() {
            let tag = it.pinned ? "pinned" : (it.mine ? "this app" : "movable")
            print(String(format: "%2d  %@  %@  x %.0f w %.0f  [%@]  id %@", i + 1, it.app, it.detail.isEmpty ? "-" : it.detail,
                         it.frame.minX, it.frame.width, tag, it.id))
        }
    }
}

enum Perm {
    static var accessibility: Bool { AXIsProcessTrusted() }
    static var screenRecording: Bool { CGPreflightScreenCaptureAccess() }

    static func askAccessibility() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }
    static func askScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    }
    static func open(_ s: String) { if let u = URL(string: s) { NSWorkspace.shared.open(u) } }
}
