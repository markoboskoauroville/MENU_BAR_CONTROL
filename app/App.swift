import AppKit

let VERSION = 7
let APP_NAME = "Menu Bar Control (Mantra)"
let AUTOSAVE = "menubarcontrol"          // "NSStatusItem Preferred Position menubarcontrol" in our own defaults
let RIGHT_MOST: Double = -1              // lower = further right; -1 measured 12.12.2026: right of every value 0 and up

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let shared = AppDelegate()
    var item: NSStatusItem!

    static func main() {
        let args = CommandLine.arguments
        if args.contains("--print-bar-colour") { print(AppDelegate.drawnColour()); exit(0) }   // tests/bar_colour_test.py
        if args.contains("--print-bar") { Bar.printBar(); exit(0) }
        if args.contains("--login-status") { print("login item: " + Login.words); exit(0) }
        let app = NSApplication.shared
        app.delegate = AppDelegate.shared
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        UserDefaults.standard.set(RIGHT_MOST, forKey: Bar.PREFIX + AUTOSAVE)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = AUTOSAVE
        if let b = item.button {
            b.image = AppDelegate.threeLines()
            b.toolTip = APP_NAME
            b.target = self
            b.action = #selector(clicked)
            b.sendAction(on: [.leftMouseDown, .rightMouseDown])   // v3: opens at the press, nothing in between
            b.setAccessibilityLabel(APP_NAME)
        }
        Login.applyAtStart()
        if CommandLine.arguments.contains("--open") { Panel.show() }
        Updater.checkAtStart()
    }

    @objc func clicked() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseDown || e?.modifierFlags.contains(.control) == true {
            let m = NSMenu()
            m.addItem(withTitle: "Open the menu bar list", action: #selector(openPanel), keyEquivalent: "").target = self
            m.addItem(.separator())
            let login = m.addItem(withTitle: "Start with the Mac", action: #selector(toggleLogin), keyEquivalent: "")
            login.target = self
            login.state = Login.wanted ? .on : .off
            m.addItem(withTitle: "Check for update", action: #selector(checkUpdate), keyEquivalent: "").target = self
            m.addItem(.separator())
            m.addItem(withTitle: "Quit \(APP_NAME)", action: #selector(quit), keyEquivalent: "q").target = self
            item.menu = m
            item.button?.performClick(nil)
            item.menu = nil
        } else {
            Panel.toggle(at: NSEvent.mouseLocation)
        }
    }
    @objc func openPanel() { Panel.show() }
    @objc func toggleLogin() { Login.set(!Login.wanted); Panel.shared?.refreshLogin() }
    @objc func checkUpdate() { Updater.checkAtStart(delay: 0, manual: true) }
    @objc func quit() { NSApp.terminate(nil) }

    static func drawnColour() -> String {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 18, pixelsHigh: 18, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return "no bitmap" }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        threeLines().draw(in: NSRect(x: 0, y: 0, width: 18, height: 18))
        NSGraphicsContext.restoreGraphicsState()
        guard let c = rep.colorAt(x: 9, y: 9), c.alphaComponent > 0.99 else { return "nothing drawn" }
        return String(format: "#%02x%02x%02x", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }

    static func threeLines() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor(srgbRed: 0xe9/255.0, green: 0x85/255.0, blue: 0x3b/255.0, alpha: 1).setFill()
            for i in 0..<3 {
                let r = NSRect(x: 4 + CGFloat(i) * 4, y: 3, width: 2, height: 12)
                NSBezierPath(roundedRect: r, xRadius: 1, yRadius: 1).fill()
            }
            return true
        }
        img.isTemplate = false
        img.accessibilityDescription = APP_NAME
        return img
    }
}
