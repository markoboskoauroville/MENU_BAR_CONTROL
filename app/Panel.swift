import AppKit

final class Panel: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    static var shared: Panel?
    var window: NSWindow!
    let table = NSTableView()
    var rows: [BarItem] = []
    var pictures: [CGWindowID: NSImage] = [:]
    var screenName = ""
    let status = NSTextField(wrappingLabelWithString: "")
    let state = NSTextField(wrappingLabelWithString: "")      // v3: the state that was the hover card
    let axLine = NSStackView()
    let srLine = NSStackView()
    let loginSwitch = NSSwitch()
    let loginWords = NSTextField(labelWithString: "")
    var loginApprove: HoverButton!
    var applyButton: HoverButton!
    var timer: Timer?
    var dirty = false          // he dragged rows since the last read: the live refresh waits
    var applying = false
    var results: [CGWindowID: (ok: Bool, words: String, until: Date)] = [:]   // v4: "moved" / "failed" on the row for 8 s
    let dragType = NSPasteboard.PasteboardType("community.auroville.menubarcontrol.row")

    static func toggle(at click: NSPoint) {
        if let p = shared, p.window.isVisible, p.window.occlusionState.contains(.visible) { p.window.orderOut(nil); return }
        show(at: click)
    }
    static func show(at click: NSPoint? = nil) {
        if shared == nil { shared = Panel() }
        guard let p = shared else { return }
        if let c = click { p.place(under: c) }
        if !p.applying { p.dirty = false; p.reload() }
        p.refreshPerms(); p.refreshLogin()
        NSApp.activate()
        p.window.makeKeyAndOrderFront(nil)
        p.window.orderFrontRegardless()
        p.timer?.invalidate()
        p.timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in p.tick() }
    }

    override init() {
        super.init()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 640),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = APP_NAME
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentMinSize = NSSize(width: 460, height: 380)
        if !window.setFrameUsingName("MenuBarControlWindow") { window.center() }
        _ = window.setFrameAutosaveName("MenuBarControlWindow")
        let v = window.contentView!

        let head = NSTextField(wrappingLabelWithString: "Your menu bar, right to left. \u{25B2} \u{25BC} move an icon one place at once; or drag rows, then APPLY. Click a row to open that icon's menu.")
        head.font = .systemFont(ofSize: 12); head.textColor = .secondaryLabelColor
        let ver = NSButton(title: "v\(VERSION)", target: self, action: #selector(versionClicked))
        ver.isBordered = false; ver.toolTip = "Check for update"
        ver.font = .monospacedSystemFont(ofSize: 11, weight: .regular); ver.contentTintColor = .tertiaryLabelColor
        Updater.onStatus = { [weak ver] t in ver?.title = t.isEmpty ? "v\(VERSION)" : "\(t) \u{00B7} v\(VERSION)" }
        ver.setContentHuggingPriority(.required, for: .horizontal)
        ver.setContentCompressionResistancePriority(.required, for: .horizontal)
        let top = NSStackView(views: [head, ver]); top.orientation = .horizontal; top.alignment = .top
        state.font = .systemFont(ofSize: 12, weight: .medium)

        build(axLine, words: "Needs Accessibility: open System Settings. Without it the icons cannot be moved or opened.",
              button: "OPEN SETTINGS", action: #selector(askAX))
        build(srLine, words: "Pictures of the icons need Screen Recording; until then each row shows its app's icon.",
              button: "OPEN SETTINGS", action: #selector(askSR))

        let col = NSTableColumn(identifier: .init("row")); col.resizingMask = .autoresizingMask; col.width = 400
        table.addTableColumn(col)
        table.headerView = nil
        table.rowHeight = 36
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.dataSource = self; table.delegate = self
        table.registerForDraggedTypes([dragType])
        table.draggingDestinationFeedbackStyle = .gap
        table.selectionHighlightStyle = .none
        table.target = self; table.action = #selector(rowClicked)
        table.setAccessibilityLabel("Menu bar icons, right to left")
        let scroll = NSScrollView(); scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.borderType = .lineBorder
        scroll.setContentHuggingPriority(.defaultLow, for: .vertical)

        let again = HoverButton("READ THE BAR AGAIN", target: self, action: #selector(readAgain))
        let applyB = HoverButton("APPLY", target: self, action: #selector(apply))
        applyB.strong = true
        applyButton = applyB
        let actions = NSStackView(views: [again, NSView(), applyB]); actions.orientation = .horizontal
        status.font = .systemFont(ofSize: 12); status.textColor = .secondaryLabelColor
        status.stringValue = "Nothing moved yet."

        loginSwitch.target = self; loginSwitch.action = #selector(loginChanged)
        let loginName = NSTextField(labelWithString: "START WITH THE MAC")
        loginName.font = .systemFont(ofSize: 12, weight: .semibold)
        loginWords.font = .systemFont(ofSize: 11); loginWords.textColor = .secondaryLabelColor
        let loginText = NSStackView(views: [loginName, loginWords]); loginText.orientation = .vertical; loginText.alignment = .leading; loginText.spacing = 1
        let approve = HoverButton("OPEN LOGIN ITEMS", target: self, action: #selector(openLoginItems))
        loginApprove = approve
        let loginRow = NSStackView(views: [loginSwitch, loginText, NSView(), approve]); loginRow.orientation = .horizontal

        let quit = HoverButton("QUIT", target: self, action: #selector(quit))
        let quitRow = NSStackView(views: [NSView(), quit, NSView()]); quitRow.orientation = .horizontal
        let footer = NSTextField(labelWithString: "\u{00A9} 2026 Mantra Production")
        footer.font = .systemFont(ofSize: 11); footer.textColor = .tertiaryLabelColor; footer.alignment = .center

        let stack = NSStackView(views: [top, state, axLine, srLine, scroll, actions, status, hairline(), loginRow, hairline(), quitRow, footer])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 12, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: v.leadingAnchor), stack.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            stack.topAnchor.constraint(equalTo: v.topAnchor), stack.bottomAnchor.constraint(equalTo: v.bottomAnchor),
        ])
        for w in [top, state, axLine, srLine, scroll, actions, status, loginRow, quitRow, footer] as [NSView] {
            w.leadingAnchor.constraint(equalTo: stack.leadingAnchor, constant: 16).isActive = true
            w.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -16).isActive = true
        }
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true
    }

    func place(under c: NSPoint) {
        guard let scr = NSScreen.screens.first(where: { NSMouseInRect(c, $0.frame, false) }) ?? NSScreen.main else { return }
        let vis = scr.visibleFrame
        var f = window.frame
        f.size.width = min(f.width, vis.width); f.size.height = min(f.height, vis.height)
        f.origin.x = min(max(c.x + 20 - f.width, vis.minX), vis.maxX - f.width)
        f.origin.y = vis.maxY - f.height
        window.setFrame(f, display: false)
    }

    func build(_ line: NSStackView, words: String, button: String, action: Selector) {
        let t = NSTextField(wrappingLabelWithString: words)
        t.font = .systemFont(ofSize: 12, weight: .medium); t.textColor = .systemOrange
        let b = HoverButton(button, target: self, action: action)
        b.setContentHuggingPriority(.required, for: .horizontal)
        b.setContentCompressionResistancePriority(.required, for: .horizontal)
        line.orientation = .horizontal; line.alignment = .centerY; line.spacing = 10
        line.addArrangedSubview(t); line.addArrangedSubview(b)
    }
    func hairline() -> NSView {
        let b = NSBox(); b.boxType = .separator
        return b
    }

    func reload() {
        let r = Bar.read()
        screenName = r.screenName
        rows = r.items.filter { $0.pinned } + r.items.filter { $0.mine } + r.items.filter { $0.movable }
        var pics: [CGWindowID: NSImage] = [:]
        for it in rows { if let p = Bar.picture(it) { pics[it.windowID] = p } }
        pictures = pics
        table.reloadData()
        table.sizeLastColumnToFit()     // the one column is exactly as wide as the list: nothing cut at the right
        refreshState()
    }
    func tick() {
        guard window.isVisible else { timer?.invalidate(); timer = nil; return }
        refreshPerms(); refreshLogin()
        if !dirty && !applying { reload() }
    }
    func refreshPerms() {
        axLine.isHidden = Perm.accessibility
        srLine.isHidden = Perm.screenRecording
        applyButton.isEnabled = Perm.accessibility && !applying
    }
    func refreshState() {
        let ax = Perm.accessibility, sr = Perm.screenRecording
        let words = ["\(rows.count) icons on \(screenName)",
                     "Accessibility " + (ax ? "allowed" : "not allowed yet"),
                     "Screen Recording " + (sr ? "allowed" : "not allowed yet"),
                     "starts with the Mac: " + (Login.isOn ? "ON" : (Login.wanted ? "waiting for approval" : "OFF"))]
        state.stringValue = (ax ? "READY" : "NEEDS ACCESS") + "  \u{00B7}  " + words.joined(separator: "  \u{00B7}  ")
        state.textColor = ax ? .systemGreen : .systemOrange
    }
    @objc func versionClicked() { Updater.checkAtStart(delay: 0, manual: true) }

    func refreshLogin() {
        loginSwitch.state = Login.wanted ? .on : .off
        loginWords.stringValue = Login.words
        loginApprove.isHidden = Login.status != .requiresApproval
        refreshState()
    }

    @objc func readAgain() { dirty = false; reload(); status.stringValue = "Read again: \(rows.count) icons on \(screenName)." }
    @objc func askAX() { Perm.askAccessibility() }
    @objc func askSR() { Perm.askScreenRecording() }
    @objc func loginChanged() { Login.set(loginSwitch.state == .on); refreshLogin() }
    @objc func openLoginItems() { Login.openSettings() }
    @objc func quit() { NSApp.terminate(nil) }

    @objc func apply() {
        guard Perm.accessibility else { status.stringValue = "Needs Accessibility: open System Settings (the button above)."; return }
        let order = rows.filter { $0.movable }.map { $0.windowID }
        applying = true; applyButton.isEnabled = false
        status.stringValue = "Moving the icons one at a time. Please keep your hand off the mouse for a moment."
        DispatchQueue.global(qos: .userInitiated).async {
            _ = Mover.apply(order: order) { line in DispatchQueue.main.async { self.status.stringValue = line } }
            DispatchQueue.main.async {
                self.applying = false; self.dirty = false
                self.reload(); self.refreshPerms()
            }
        }
    }
    @objc func rowClicked() {
        if let e = NSApp.currentEvent, let cv = window.contentView,
           let hit = cv.hitTest(cv.convert(e.locationInWindow, from: nil)),
           hit is NSButton || hit.superview is NSButton { return }
        let r = table.clickedRow
        guard r >= 0, r < rows.count, !applying else { return }
        let it = rows[r]
        if it.mine { status.stringValue = "That is this app."; return }
        guard Perm.accessibility else { status.stringValue = "Needs Accessibility to open \(it.app)'s menu."; return }
        status.stringValue = "Opening \(it.app)\(it.detail.isEmpty ? "" : " · " + it.detail)."
        DispatchQueue.global(qos: .userInitiated).async { Mover.activate(it) }
    }

    @objc func arrowUp(_ b: NSButton) { step(b.tag, up: true) }
    @objc func arrowDown(_ b: NSButton) { step(b.tag, up: false) }

    func step(_ r: Int, up: Bool) {
        let first = rows.firstIndex { $0.movable } ?? rows.count
        let to = up ? r - 1 : r + 1
        guard !applying, r < rows.count, rows[r].movable, to >= first, to < rows.count else { return }
        guard Perm.accessibility else { status.stringValue = "Needs Accessibility: open System Settings (the button above)."; return }
        let it = rows[r], other = rows[to]
        rows.swapAt(r, to)
        applying = true; refreshPerms()
        table.reloadData()
        status.stringValue = "Moving \(it.app) one place \(up ? "up" : "down")…"
        DispatchQueue.global(qos: .userInitiated).async {
            let why = Mover.moveOne(it.windowID, next: other.windowID, rightOf: up)
            DispatchQueue.main.async {
                self.applying = false
                self.results[it.windowID] = (why == nil, why == nil ? "moved" : "failed: " + why!, Date().addingTimeInterval(8))
                self.status.stringValue = why == nil ? "\(it.app) moved one place \(up ? "up" : "down") in the menu bar."
                                                     : "\(it.app) did not move: \(why!). The list shows the bar as it is."
                self.dirty = false
                self.reload(); self.refreshPerms()
            }
        }
    }

    func windowWillClose(_ n: Notification) { timer?.invalidate(); timer = nil }
    func windowDidResize(_ n: Notification) { table.sizeLastColumnToFit() }

    func numberOfRows(in t: NSTableView) -> Int { rows.count }
    func tableView(_ t: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { HoverRowView() }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        let it = rows[row]
        let n = NSTextField(labelWithString: "\(row + 1)")
        n.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular); n.textColor = .secondaryLabelColor
        n.alignment = .right
        n.widthAnchor.constraint(equalToConstant: 24).isActive = true
        let pic = NSImageView()
        pic.image = pictures[it.windowID]
        pic.imageScaling = .scaleProportionallyDown
        pic.widthAnchor.constraint(equalToConstant: 70).isActive = true
        pic.heightAnchor.constraint(equalToConstant: 24).isActive = true
        let name = NSTextField(labelWithString: it.app)
        name.font = .systemFont(ofSize: 13, weight: .medium); name.lineBreakMode = .byTruncatingTail
        let what = NSTextField(labelWithString: it.detail.isEmpty ? " " : it.detail)
        what.font = .systemFont(ofSize: 11); what.textColor = .secondaryLabelColor; what.lineBreakMode = .byTruncatingTail
        let words = NSStackView(views: [name, what]); words.orientation = .vertical; words.alignment = .leading; words.spacing = 0
        words.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        var tagText = it.pinned ? "macOS keeps it here" : (it.mine ? "this app · always right-most" : "drag or arrows")
        var tagColor: NSColor = it.movable ? .tertiaryLabelColor : .secondaryLabelColor
        if let r = results[it.windowID], Date() < r.until {
            tagText = r.words; tagColor = r.ok ? .systemGreen : .systemOrange
        }
        let tag = NSTextField(labelWithString: tagText)
        tag.font = .systemFont(ofSize: 11); tag.textColor = tagColor
        tag.setContentCompressionResistancePriority(.required, for: .horizontal)
        let x = NSTextField(labelWithString: String(format: "x %.0f", it.frame.minX))
        x.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular); x.textColor = .tertiaryLabelColor
        x.setContentCompressionResistancePriority(.required, for: .horizontal)
        let first = rows.firstIndex { $0.movable } ?? rows.count
        let up = HoverButton("\u{25B2}", target: self, action: #selector(arrowUp(_:)))
        let down = HoverButton("\u{25BC}", target: self, action: #selector(arrowDown(_:)))
        for (b, ok, word) in [(up, it.movable && row > first, "up"), (down, it.movable && row < rows.count - 1, "down")] {
            b.tag = row
            b.isEnabled = ok && !applying
            b.isHidden = !it.movable
            b.setAccessibilityLabel("Move \(it.app) one place \(word)")
            b.widthAnchor.constraint(equalToConstant: 34).isActive = true
            b.heightAnchor.constraint(equalToConstant: 28).isActive = true
        }
        let s = NSStackView(views: [n, pic, words, NSView(), tag, x, up, down])
        s.orientation = .horizontal; s.alignment = .centerY; s.spacing = 10
        s.setCustomSpacing(4, after: up)
        s.edgeInsets = NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 10)
        return s
    }
    func tableView(_ t: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard rows[row].movable, !applying else { return nil }
        let p = NSPasteboardItem(); p.setString(String(row), forType: dragType); return p
    }
    func tableView(_ t: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
        let first = rows.firstIndex { $0.movable } ?? rows.count
        if row < first { t.setDropRow(first, dropOperation: .above) }
        else if op == .on { t.setDropRow(row, dropOperation: .above) }
        return .move
    }
    func tableView(_ t: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation op: NSTableView.DropOperation) -> Bool {
        guard let s = info.draggingPasteboard.pasteboardItems?.first?.string(forType: dragType), let from = Int(s),
              from < rows.count else { return false }
        let first = rows.firstIndex { $0.movable } ?? rows.count
        let to = max(first, from < row ? row - 1 : row)
        let it = rows.remove(at: from)
        rows.insert(it, at: min(to, rows.count))
        dirty = true
        t.reloadData()
        status.stringValue = "Moved \(it.app) in the list. APPLY makes the menu bar match."
        return true
    }
}

final class HoverButton: NSButton {
    private var area: NSTrackingArea?
    private var hot = false { didSet { look() } }
    private var down = false { didSet { look() } }
    var strong = false { didSet { look() } }

    convenience init(_ title: String, target: AnyObject?, action: Selector) {
        self.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        font = .systemFont(ofSize: 12, weight: .semibold)
        setAccessibilityLabel(title)
        look()
    }
    override var intrinsicContentSize: NSSize {
        let s = super.intrinsicContentSize
        return NSSize(width: s.width + 24, height: max(s.height + 10, 28))
    }
    override var isEnabled: Bool { didSet { if !isEnabled { hot = false }; look(); window?.invalidateCursorRects(for: self) } }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a); area = a
    }
    override func mouseEntered(with e: NSEvent) { if isEnabled { hot = true } }
    override func mouseExited(with e: NSEvent) { hot = false }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }
    override func highlight(_ flag: Bool) { down = flag && isEnabled }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); look() }

    private func look() {
        guard let layer else { return }
        let fill: CGFloat = !isEnabled ? 0.03 : (down ? 0.22 : (hot ? 0.12 : (strong ? 0.07 : 0.04)))
        let edge: CGFloat = !isEnabled ? 0.10 : (hot || down ? 0.55 : 0.22)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer.backgroundColor = NSColor.labelColor.withAlphaComponent(fill).cgColor
            layer.borderColor = NSColor.labelColor.withAlphaComponent(edge).cgColor
        }
        contentTintColor = isEnabled ? .labelColor : .tertiaryLabelColor
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: font ?? NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: isEnabled ? NSColor.labelColor : NSColor.tertiaryLabelColor])
    }
}

final class HoverRowView: NSTableRowView {
    private var area: NSTrackingArea?
    private var hot = false { didSet { needsDisplay = true } }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a); area = a
    }
    override func mouseEntered(with e: NSEvent) { hot = true }
    override func mouseExited(with e: NSEvent) { hot = false }
    override func drawBackground(in r: NSRect) {
        super.drawBackground(in: r)
        guard hot else { return }
        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 1), xRadius: 5, yRadius: 5).fill()
        NSColor.labelColor.withAlphaComponent(0.55).setStroke()
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 2.5, dy: 1.5), xRadius: 5, yRadius: 5); p.lineWidth = 1; p.stroke()
    }
}
