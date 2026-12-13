import AppKit
import ApplicationServices

enum Mover {
    static func pointer() -> CGPoint { CGEvent(source: nil)?.location ?? .zero }

    static func waitQuiet(timeout: Double = 8) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        var last = pointer()
        var stillSince = Date()
        while Date() < end {
            usleep(50_000)
            let p = pointer()
            let mods = CGEventSource.flagsState(.combinedSessionState)
                .intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl])
            let busy = !mods.isEmpty
                || CGEventSource.buttonState(.combinedSessionState, button: .left)
                || CGEventSource.buttonState(.combinedSessionState, button: .right)
            if p != last || busy { last = p; stillSince = Date(); continue }
            if Date().timeIntervalSince(stillSince) >= 0.3 { return true }
        }
        return false
    }

    static func commandDrag(from: CGPoint, to: CGPoint) {
        let src = CGEventSource(stateID: .hidSystemState)
        let back = pointer()
        func key(_ down: Bool) {
            let k = CGEvent(keyboardEventSource: src, virtualKey: 0x37, keyDown: down)   // 0x37: left Command
            k?.flags = down ? .maskCommand : []
            k?.post(tap: .cghidEventTap)
        }
        func mouse(_ t: CGEventType, _ p: CGPoint) {
            let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left)
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
        }
        key(true)
        usleep(30_000)
        defer {
            key(false)
            usleep(20_000)
            _ = CGWarpMouseCursorPosition(back)
            _ = CGAssociateMouseAndMouseCursorPosition(1)
        }
        mouse(.mouseMoved, from); usleep(50_000)
        mouse(.leftMouseDown, from); usleep(90_000)
        let n = max(10, Int(abs(to.x - from.x) / 10))
        for i in 1...n {
            let f = CGFloat(i) / CGFloat(n)
            mouse(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * f, y: from.y + (to.y - from.y) * f))
            usleep(7_000)
        }
        usleep(90_000)
        mouse(.leftMouseUp, to)
        usleep(60_000)
    }

    static func onActiveBar(_ w: CGWindowID, _ t: CGWindowID) -> (CGWindowID, CGWindowID)? {
        guard let f = Bar.frame(of: w) else { return nil }
        if Bar.isActiveBar(at: f) { return (w, t) }
        DispatchQueue.main.sync {
            NSApp.activate(ignoringOtherApps: true)
            if let win = Panel.shared?.window, win.isVisible { win.makeKeyAndOrderFront(nil) }
        }
        for _ in 0..<30 { usleep(50_000); if Bar.isActiveBar(at: f) { return (w, t) } }
        if let top = Bar.activeBarTop(), let w2 = Bar.copy(of: w, onBarAt: top), let t2 = Bar.copy(of: t, onBarAt: top) {
            return (w2, t2)
        }
        return nil
    }
    static let notActive = "its menu bar is not the active one (click once on that screen, then try again)"

    static func waitSettled(_ w: CGWindowID) {
        var last = Bar.frame(of: w)
        var still = 0
        for _ in 0..<40 {
            usleep(25_000)
            let f = Bar.frame(of: w)
            if f == last { still += 1; if still >= 6 { return } } else { still = 0; last = f }
        }
    }

    static func apply(order: [CGWindowID], log: @escaping (String) -> Void) -> Bool {
        guard Perm.accessibility else { log("Needs Accessibility: open System Settings."); return false }
        let now = Bar.read().items
        guard let me = now.first(where: { $0.mine }) else { log("This app's own icon is not in the menu bar."); return false }
        let present = Set(now.map { $0.windowID })
        var chain = [me.windowID] + order.filter { present.contains($0) && $0 != me.windowID }
        let listed = Set(chain)
        let rest = now.filter { $0.movable && !listed.contains($0.windowID) }.map { $0.windowID }
        chain += rest
        var name: [CGWindowID: String] = [:]
        for it in now { name[it.windowID] = it.detail.isEmpty ? it.app : "\(it.app) · \(it.detail)" }

        var moves = 0
        var failed: [String] = []
        for i in 1..<chain.count {
            let w = chain[i], leftOf = chain[i - 1]
            var ok = false
            for attempt in 1...3 {
                guard let f = Bar.frame(of: w), let t = Bar.frame(of: leftOf) else { break }
                if abs(f.maxX - t.minX) <= 2 { ok = true; break }          // already just left of the one before
                log("\(i) of \(chain.count - 1): moving \(name[w] ?? "?")")
                if !waitQuiet() {
                    log("The mouse or a key is in use, so I stopped after \(moves) moves. Press APPLY again when your hand is off.")
                    return false
                }
                guard let pair = onActiveBar(w, leftOf), let df = Bar.frame(of: pair.0), let dtf = Bar.frame(of: pair.1) else {
                    log("Stopped after \(moves) moves: \(notActive).")
                    return false
                }
                let x = attempt == 2 ? dtf.minX - df.width / 2 : dtf.minX - 1
                commandDrag(from: CGPoint(x: df.midX, y: df.midY), to: CGPoint(x: x, y: dtf.midY))
                moves += 1
                waitSettled(pair.0); waitSettled(w)
            }
            if !ok, let f = Bar.frame(of: w), let t = Bar.frame(of: leftOf), abs(f.maxX - t.minX) <= 2 { ok = true }
            if !ok { failed.append(name[w] ?? "?") }
        }

        let after = Bar.read().items.map { $0.windowID }.filter { chain.contains($0) }
        if after == chain {
            log("Done: the menu bar is in your order (\(chain.count) icons, \(moves) moves).")
            return true
        }
        let which = failed.isEmpty ? "" : " Did not move: " + failed.joined(separator: ", ") + "."
        log("Finished, but the menu bar is not exactly in your order.\(which) Press READ THE BAR AGAIN to see it as it is.")
        return false
    }

    static func moveOne(_ w: CGWindowID, next t: CGWindowID, rightOf: Bool) -> String? {
        guard Perm.accessibility else { return "needs Accessibility" }
        func inPlace() -> Bool {
            guard let f = Bar.frame(of: w), let g = Bar.frame(of: t) else { return false }
            return rightOf ? abs(f.minX - g.maxX) <= 2 : abs(f.maxX - g.minX) <= 2
        }
        for attempt in 1...3 {
            if inPlace() { return nil }
            if !waitQuiet() { return "the mouse or a key was in use" }
            guard let pair = onActiveBar(w, t) else { return notActive }
            let dw = pair.0
            guard let f = Bar.frame(of: dw), let g = Bar.frame(of: pair.1) else { return "the icon is gone" }
            let x: CGFloat
            if rightOf { x = attempt == 2 ? g.maxX - f.width / 2 : g.maxX + 1 }
            else { x = attempt == 2 ? g.minX + f.width / 2 : g.minX - 1 }
            commandDrag(from: CGPoint(x: f.midX, y: f.midY), to: CGPoint(x: x, y: g.midY))
            waitSettled(dw)
            waitSettled(w)
        }
        return inPlace() ? nil : "macOS did not move it"
    }

    static func activate(_ it: BarItem) {
        if let el = it.ax, AXUIElementPerformAction(el, kAXPressAction as CFString) == .success { return }
        guard Perm.accessibility else { return }
        let src = CGEventSource(stateID: .hidSystemState)
        let back = pointer()
        guard let f = Bar.frame(of: it.windowID) else { return }
        let p = CGPoint(x: f.midX, y: f.midY)
        for t in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
            usleep(40_000)
        }
        _ = CGWarpMouseCursorPosition(back)
    }
}
