import AppKit

/// Takes the keyboard without bringing the whole app forward.
final class ChatWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    // This app has no menu bar of its own, so the usual editing shortcuts are routed here.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.modifierFlags.intersection([.command, .option, .control]) == .command {
            let shift = e.modifierFlags.contains(.shift)
            let keys = ["c": #selector(NSText.copy(_:)), "v": #selector(NSText.paste(_:)), "x": #selector(NSText.cut(_:)), "a": #selector(NSText.selectAll(_:)),
                                "z": shift ? Selector(("redo:")) : Selector(("undo:"))]
            // With a Chinese keyboard the C key says ㄏ here; only together with Command does it say c.
            if let a = [e.charactersIgnoringModifiers, e.characters].compactMap({ $0.flatMap { keys[$0.lowercased()] } }).first, NSApp.sendAction(a, to: firstResponder, from: self) { return true }
        }
        return super.performKeyEquivalent(with: e)
    }
}

/// A text view whose glyphs are drawn without smoothing, to match the panel.
final class PixelTextView: NSTextView {
    var placeholder = "" { didSet { needsDisplay = true } }
    var onReturn: (() -> Void)?, onChange: (() -> Void)?
    /// Gets editing keys first; true means it has dealt with one.
    var onKey: ((Selector) -> Bool)?
    override func doCommand(by s: Selector) { if onKey?(s) != true { super.doCommand(by: s) } }
    static func make(_ frame: NSRect, editable: Bool) -> (NSScrollView, PixelTextView) {
        let store = NSTextStorage(), lm = NSLayoutManager(), c = NSTextContainer(size: NSSize(width: frame.width, height: .greatestFiniteMagnitude))
        store.addLayoutManager(lm); lm.addTextContainer(c); c.widthTracksTextView = true
        let v = PixelTextView(frame: NSRect(origin: .zero, size: frame.size), textContainer: c)
        v.kept = store
        v.isEditable = editable; v.isSelectable = true; v.isRichText = false; v.drawsBackground = false; v.allowsUndo = editable
        v.isVerticallyResizable = true; v.autoresizingMask = [.width]; v.textContainerInset = NSSize(width: 4, height: 5)
        v.minSize = NSSize(width: 0, height: frame.height); v.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        v.isAutomaticQuoteSubstitutionEnabled = false; v.isAutomaticDashSubstitutionEnabled = false; v.isAutomaticTextReplacementEnabled = false
        v.insertionPointColor = color(0xFFD83D)
        v.selectedTextAttributes = [.backgroundColor: color(0x4A6FB5)]
        let s = NSScrollView(frame: frame)
        s.drawsBackground = false; s.hasVerticalScroller = true; s.scrollerStyle = .overlay; s.scrollerKnobStyle = .light; s.autohidesScrollers = true
        s.documentView = v
        return (s, v)
    }
    private var kept: NSTextStorage?
    /// Another one is used by the self-test, which must leave the user's clipboard alone.
    static var board = NSPasteboard.general
    /// Copies the words only, without the little pictures in front of the steps.
    override func copy(_ sender: Any?) {
        let t = selectedRanges.map { (string as NSString).substring(with: $0.rangeValue) }.joined(separator: "\n").replacingOccurrences(of: "\u{FFFC} ", with: "").replacingOccurrences(of: "\u{FFFC}", with: "")
        guard !t.isEmpty else { return }
        Self.board.clearContents(); Self.board.setString(t, forType: .string)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ r: NSRect) {
        NSGraphicsContext.current?.shouldAntialias = (window?.backingScaleFactor ?? 2) < 2
        super.draw(r)
        if string.isEmpty, !hasMarkedText(), !placeholder.isEmpty {
            (placeholder as NSString).draw(at: NSPoint(x: textContainerInset.width + 5, y: textContainerInset.height), withAttributes: [.font: ChatView.font(13), .foregroundColor: color(0x8C8C8C)])
        }
    }
    /// Whatever lies over the text decides about the cursor there.
    private func covered(_ e: NSEvent) -> Bool {
        guard let c = window?.contentView, let v = c.hitTest(c.superview?.convert(e.locationInWindow, from: nil) ?? e.locationInWindow) else { return false }
        return !(v === self || v.isDescendant(of: self))
    }
    override func mouseMoved(with e: NSEvent) { if !covered(e) { super.mouseMoved(with: e) } }
    override func cursorUpdate(with e: NSEvent) { if !covered(e) { super.cursorUpdate(with: e) } }
    override func didChangeText() { super.didChangeText(); needsDisplay = true; onChange?() }
    // Reached only when the input method is not composing, so Return still confirms Chinese candidates.
    override func insertNewline(_ s: Any?) {
        if let f = onReturn, NSApp.currentEvent?.modifierFlags.contains(.shift) != true { f() } else { super.insertNewline(s) }
    }
}

final class BlockButton: NSView {
    var title: String { didSet { needsDisplay = true; setAccessibilityLabel(title) } }
    var face: UInt32 { didSet { needsDisplay = true } }
    let action: () -> Void
    private var over = false { didSet { needsDisplay = true } }
    private var down = false { didSet { needsDisplay = true } }
    init(_ title: String, _ face: UInt32, _ frame: NSRect, _ action: @escaping () -> Void) {
        self.title = title; self.face = face; self.action = action
        super.init(frame: frame)
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(title)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func accessibilityPerformPress() -> Bool { action(); return true }
    override func mouseEntered(with e: NSEvent) { over = true; NSCursor.pointingHand.set() }
    override func mouseExited(with e: NSEvent) { over = false; NSCursor.arrow.set() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil, over { over = false; NSCursor.arrow.set() } }
    override func mouseDown(with e: NSEvent) { down = true }
    override func mouseUp(with e: NSEvent) { down = false; if bounds.contains(convert(e.locationInWindow, from: nil)) { action() } }
    override func draw(_ r: NSRect) {
        let c = over ? shade(face, 1.15) : face
        fill(0, 0, bounds.width, bounds.height, 0x000000)
        bevel(bounds.insetBy(dx: 1, dy: 1), face: c, light: down ? shade(c, 0.6) : shade(c, 1.4), dark: down ? shade(c, 1.4) : shade(c, 0.6))
        PixelText.draw(title, x: bounds.midX, midY: bounds.midY + (down ? 1 : 0), align: .center, color: 0xFFFFFF, shadow: shade(face, 0.35))
    }
}

/// The notice board: shows exactly what would run, and waits.
final class AskCard: NSView {
    var onVerdict: ((Verdict) -> Void)?
    private let who: String, ask: Ask, shownAt = CACurrentMediaTime()
    private(set) var buttons: [BlockButton] = []
    init(_ ask: Ask, who: String, frame: NSRect) {
        self.ask = ask; self.who = who
        super.init(frame: frame)
        let w = frame.width, h = frame.height, hasGrant = !ask.grants.isEmpty
        let top: CGFloat = ask.summary.isEmpty ? 36 : 36 + CGFloat(summaryLines.count) * 18 + 2, bottom: CGFloat = hasGrant ? 88 : 46
        let (s, t) = PixelTextView.make(NSRect(x: 12, y: top, width: w - 24, height: h - top - bottom), editable: false)
        t.font = NSFont(name: "Menlo", size: 11.5); t.textColor = color(0xF2F2F2); t.string = ask.detail
        // The scope of a standing yes must be readable in full, not only as far as it fits beside the button.
        if hasGrant, PixelText.fit(ask.grantText, w - 160, size: 11) != ask.grantText { t.string += "\n\n【按「這次對話都同意」後不再詢問】\n" + ask.grantText }
        s.drawsBackground = true; s.backgroundColor = color(0x1A1410)
        addSubview(s)
        func go(_ v: Verdict) {
            // A click already on its way when the board appears must not approve something unread.
            if v != .no, CACurrentMediaTime() - shownAt < 0.7 { return }
            onVerdict?(v)
        }
        let half = (w - 24 - 8) / 2
        buttons = [BlockButton("拒絕", 0xB5443A, NSRect(x: 12, y: h - 40, width: half, height: 28)) { go(.no) },
                   BlockButton("同意這一次", 0x4C9A34, NSRect(x: 20 + half, y: h - 40, width: half, height: 28)) { go(.once) }]
        if hasGrant { buttons.append(BlockButton("這次對話都同意", 0x77776F, NSRect(x: w - 12 - 124, y: h - 78, width: 124, height: 28)) { go(.conversation) }) }
        buttons.forEach(addSubview)
        if hasGrant { toolTip = "「這次對話都同意」的範圍：\(ask.grantText)" }
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("\(who)\(ask.title)")
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func mouseDown(with e: NSEvent) {}
    var summaryForTest: String { ask.title + " | " + ask.detail + " | grant: " + ask.grantText }
    private lazy var summaryLines: [String] = {
        var lines = [""]
        for ch in ask.summary.replacingOccurrences(of: "\n", with: " ") {
            if PixelText.image(lines.last! + String(ch)).size.width > frame.width - 26 { lines.append("") }
            lines[lines.count - 1].append(ch)
        }
        return lines.count > 3 ? Array(lines.prefix(2)) + [lines[2] + "…"] : lines
    }()
    override func draw(_ r: NSRect) {
        fill(0, 0, bounds.width, bounds.height, 0x2B1B0C)
        bevel(bounds.insetBy(dx: 2, dy: 2), face: 0xB08A55, light: 0xD0AA70, dark: 0x7A5A30, t: 3)
        for y in stride(from: 24.0, to: bounds.height - 8, by: 26) { fill(6, y, bounds.width - 12, 1, 0x98743F) }
        blit(Sprite.bang, x: 12, y: 10, scale: 2)
        PixelText.draw("\(PixelText.fit(who, 90, size: 15))\(ask.title)", x: 28, midY: 20, size: 15, color: 0x2E1F0E, bold: true)
        if !ask.summary.isEmpty { for (i, l) in summaryLines.enumerated() { PixelText.draw(l, x: 13, midY: 44 + CGFloat(i) * 18, color: 0x2E1F0E) } }
        if !ask.grants.isEmpty {
            PixelText.draw("不再詢問的範圍：", x: 13, midY: bounds.height - 71, size: 11, color: 0x3C2A14)
            PixelText.draw(PixelText.fit(ask.grantText, bounds.width - 24 - 136, size: 11), x: 13, midY: bounds.height - 56, size: 11, color: 0x3C2A14)
        }
    }
}

/// One conversation: its own connection to Claude, what has been said, and what it is waiting for.
final class Talk {
    let brain = Brain(), text = NSTextStorage()
    var waiting: [Ask] = [], task = "", speaking = false, job: Job?
    /// It ended while another conversation was on screen.
    var unread = false
    var state: String? { !waiting.isEmpty ? "等你同意" : brain.busy ? "進行中" : unread ? "做完了" : nil }
}

final class ChatView: NSView {
    static let size = NSSize(width: 340, height: 414)
    let save: PetSave
    /// The conversation on screen, and those that go on, or have ended unseen, behind it.
    private(set) var talk = Talk(), parked: [Talk] = []
    var brain: Brain { talk.brain }
    private var running: Int { ([talk] + parked).filter { $0.brain.busy }.count }
    var busy: Bool { running > 0 }
    /// Each one at work is a process of its own, and memory is short.
    static let most = 3
    /// The conversation that last worked on this app, to come back to after a change of version.
    private(set) var upkept: String?
    var onJob: ((Job?) -> Void)?
    var onClose: (() -> Void)?, onNeedsUser: (() -> Void)?, onFinished: ((Bool, String) -> Void)?
    private(set) var log: PixelTextView!, input: PixelTextView!, sendButton: BlockButton!, card: AskCard?
    private var logScroll: NSScrollView!, closeButton: BlockButton!, newButton: BlockButton!
    private(set) var historyButton: BlockButton!, history = HistoryList(), historyScroll = NSScrollView(), slash = SlashMenu(), slashScroll = NSScrollView()
    /// Shown until a new conversation has a role; a note that comes up meanwhile takes the place of the question above it.
    let picker = RolePicker()
    private(set) var choosing = true
    private var hint: (text: String, color: UInt32)?
    private let logRect = NSRect(x: 14, y: 42, width: 312, height: 276), inputRect = NSRect(x: 14, y: 326, width: 248, height: 52)

    static func font(_ s: CGFloat, bold: Bool = false) -> NSFont { NSFont(name: bold ? "PingFangTC-Semibold" : "PingFangTC-Medium", size: s) ?? .systemFont(ofSize: s) }

    init(save: PetSave) {
        self.save = save
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        (logScroll, log) = PixelTextView.make(logRect.insetBy(dx: 2, dy: 2), editable: false)
        let (s, i) = PixelTextView.make(inputRect.insetBy(dx: 2, dy: 2), editable: true)
        input = i
        input.font = Self.font(13); input.textColor = .white; input.typingAttributes = [.font: Self.font(13), .foregroundColor: NSColor.white]
        input.setAccessibilityLabel("輸入給寵物的任務"); log.setAccessibilityLabel("對話內容")
        input.onReturn = { [weak self] in self?.submit() }
        addSubview(logScroll); addSubview(s)
        sendButton = BlockButton("送出", 0x4C9A34, NSRect(x: 268, y: 326, width: 58, height: 52)) { [weak self] in
            guard let self else { return }
            if self.brain.busy { self.talk.brain.interrupt(); self.sendButton.title = "停止中" } else { self.submit() }
        }
        newButton = BlockButton("新對話", 0x77776F, NSRect(x: 234, y: 12, width: 60, height: 24)) { [weak self] in self?.startOver() }
        closeButton = BlockButton("×", 0x77776F, NSRect(x: 300, y: 12, width: 26, height: 24)) { [weak self] in self?.onClose?() }
        historyButton = BlockButton("紀錄", 0x77776F, NSRect(x: 176, y: 12, width: 52, height: 24)) { [weak self] in self?.toggleHistory() }
        [sendButton, newButton, historyButton, closeButton].forEach(addSubview)
        historyScroll.frame = logRect.insetBy(dx: 2, dy: 2); historyScroll.hasVerticalScroller = true; historyScroll.drawsBackground = false
        historyScroll.documentView = history; historyScroll.isHidden = true; history.onPick = { [weak self] p in self?.open(p) }
        history.setAccessibilityLabel("以前的對話"); addSubview(historyScroll)
        history.onDelete = { [weak self] p in self?.delete(p) }
        history.state = { [weak self] p in self?.talk(p.id)?.state }
        history.roleTag = { [weak self] p in self?.save.role(of: p.id).tag }
        picker.frame = NSRect(x: logRect.minX + 2, y: logRect.maxY - 3 - RolePicker.row * CGFloat(Role.allCases.count), width: logRect.width - 4, height: RolePicker.row * CGFloat(Role.allCases.count))
        picker.onPick = { [weak self] r in self?.choose(r) }; picker.setAccessibilityLabel("選擇角色"); addSubview(picker)
        slashScroll.hasVerticalScroller = true; slashScroll.scrollerStyle = .overlay; slashScroll.drawsBackground = false; slashScroll.documentView = slash
        slashScroll.isHidden = true; slash.onPick = { [weak self] c in self?.pick(c) }; slash.setAccessibilityLabel("指令"); addSubview(slashScroll)
        input.onChange = { [weak self] in self?.refreshSlash() }
        input.onKey = { [weak self] k in self.map { $0.slashKey(k) || $0.roleKey(k) } ?? false }
        wire(talk); show()
        fresh()
    }
    /// What a conversation reports goes into that conversation, whether or not it is the one on screen.
    private func wire(_ t: Talk) {
        let b = t.brain
        b.onJob = { [weak self, weak t] j in t?.job = j; self?.tellJob() }
        b.onTextStart = { [weak self, weak t] in if let t { self?.beginSpeech(t) } }
        b.onText = { [weak self, weak t] s in if let t { self?.speak(s, t) } }
        b.onStep = { [weak self, weak t] s, j in if let t { self?.step(s, j, in: t) } }
        b.onAsk = { [weak self, weak t] a in if let t { self?.asked(a, t) } }
        b.onAskGone = { [weak self, weak t] id in if let t { self?.drop(id, t) } }
        b.onSession = { [weak self, weak t] id in if let t { self?.save.setRole(t.brain.role, of: id) } }
        b.onDone = { [weak self, weak t] ok, problem in if let t { self?.done(ok, problem, t) } }
    }
    /// The pet acts out the conversation on screen, otherwise one behind it.
    private func tellJob() { onJob?(talk.job ?? parked.compactMap(\.job).first) }
    func shutDown() { for t in [talk] + parked { t.brain.shutDown() } }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { (window?.parent ?? window)?.performDrag(with: e) }

    func view(titled t: String) -> BlockButton { subviews.compactMap { $0 as? BlockButton }.first { $0.title == t }! }
    func refresh() { input.placeholder = choosing ? "選一個角色，或直接打字" : "想請\(save.name)做什麼？打 / 看指令"; needsDisplay = true }
    private func startOver() { fresh(); closeHistory() }
    /// An empty conversation, waiting for a role. One that is at work goes on behind it.
    private func fresh() {
        if brain.busy { park() } else { brain.newConversation(); empty() }
        brain.role = .other
        choosing = true; hint = nil; picker.reset()
        arrange()
    }
    private func empty() { takeDown(); talk.waiting = []; talk.speaking = false; talk.text.setAttributedString(NSAttributedString()) }
    private func takeDown() { card?.removeFromSuperview(); card = nil }
    private func talk(_ id: String) -> Talk? { ([talk] + parked).first { $0.brain.conversation == id } }
    /// Leaves the conversation on screen to go on by itself and puts an empty one in its place.
    private func park() { let t = Talk(); wire(t); swap(to: t) }
    private func swap(to t: Talk) {
        takeDown()
        if brain.busy { parked.append(talk) } else { brain.shutDown() }
        parked.removeAll { $0 === t }
        talk = t; t.unread = false
        show(); flag(); tellJob()
    }
    private func show() {
        log.setSelectedRange(NSRange(location: 0, length: 0))
        log.layoutManager!.replaceTextStorage(talk.text)
        showSend()
    }
    private func showSend() { sendButton.title = brain.busy ? "停止" : "送出"; sendButton.face = brain.busy ? 0xB5443A : 0x4C9A34 }
    /// The button to the records lights up while something behind the screen needs a look.
    private func flag() {
        historyButton.face = parked.contains { $0.unread || !$0.waiting.isEmpty } ? 0xC77A1E : 0x77776F
        history.needsDisplay = true
    }
    private func short(_ t: Talk) -> String { let s = t.task.replacingOccurrences(of: "\n", with: " "); return "「" + (s.count > 6 ? s.prefix(6) + "…" : s) + "」" }
    /// Shows whichever of the three belongs in the middle: past conversations, the roles, or the chat.
    private func arrange() {
        let past = !historyScroll.isHidden
        logScroll.isHidden = past || choosing; picker.isHidden = past || !choosing
        if picker.isHidden { picker.leave() }
        historyButton.title = past ? "返回" : "紀錄"
        refresh()
    }
    /// Starts the conversation in a role. Whatever is already typed stays.
    func choose(_ r: Role, greeting: Bool = true) {
        guard choosing else { return }
        brain.role = r; choosing = false; hint = nil; picker.reset()
        log.textStorage!.setAttributedString(NSAttributedString())
        arrange()
        if greeting { line(save.name, 0x8BE36B, "\(save.species.voice)！\(r.hello)"); window?.makeFirstResponder(input) }
    }
    /// With nothing typed, up and down move through the roles and Return takes one.
    private func roleKey(_ k: Selector) -> Bool {
        guard !picker.isHidden, input.string.isEmpty else { return false }
        switch k {
        case #selector(NSResponder.moveUp(_:)): picker.step(-1)
        case #selector(NSResponder.moveDown(_:)): picker.step(1)
        case #selector(NSResponder.insertNewline(_:)): if let r = picker.chosen { choose(r) }
        default: return false
        }
        return true
    }

    // MARK: Past conversations

    func toggleHistory() {
        if !historyScroll.isHidden { closeHistory(); return }
        let items = records()
        guard !items.isEmpty else { note("還沒有以前的對話", 0xA9B4C9); return }
        history.items = items
        history.frame = NSRect(x: 0, y: 0, width: historyScroll.contentSize.width, height: max(historyScroll.contentSize.height, CGFloat(items.count) * HistoryList.row))
        history.scroll(.zero)
        takeDown()
        historyScroll.isHidden = false; arrange()
    }
    /// The saved conversations, with those still going on at the top, even when their record is not written yet.
    private func records() -> [Past] {
        var all = History.list()
        let live = ([talk] + parked).filter { $0.state != nil }
        for t in live { if let id = t.brain.conversation, !all.contains(where: { $0.id == id }) { all.insert(Past(id: id, date: Date(), title: t.task.replacingOccurrences(of: "\n", with: " ")), at: 0) } }
        let ids = Set(live.compactMap(\.brain.conversation))
        return all.filter { ids.contains($0.id) } + all.filter { !ids.contains($0.id) }
    }
    private func closeHistory() { history.leave(); historyScroll.isHidden = true; arrange(); showNext(ring: false) }
    /// Moves a saved conversation to the Trash; one that is open here is left behind for a fresh start.
    private func delete(_ p: Past) {
        if talk(p.id)?.brain.busy == true { closeHistory(); note("這段對話還在進行，停止後才能刪", 0xFF9C8A); return }
        guard History.remove(p.id) else { note("沒有刪成功，可能檔案正在使用", 0xFF9C8A); return }
        save.setRole(.other, of: p.id)
        if brain.conversation == p.id { fresh() }
        parked.removeAll { $0.brain.conversation == p.id }; flag()
        history.items.removeAll { $0.id == p.id }
        history.frame.size.height = max(historyScroll.contentSize.height, CGFloat(history.items.count) * HistoryList.row)
        if history.items.isEmpty { closeHistory(); note("紀錄都刪掉了，檔案在垃圾桶裡", 0xA9B4C9) }
    }

    // MARK: Slash commands

    /// The commands worth offering here, in Chinese; anything else typed after / is passed on as it is.
    static var commands: [SlashMenu.Command] { Skills.available.map { .init(name: $0.name, info: $0.info, arg: true) } + builtIn }
    private static let builtIn: [SlashMenu.Command] = [
        .init(name: "deep-research", info: "深入研究一個題目，後面寫題目", arg: true),
        .init(name: "dataviz", info: "把資料畫成圖表，後面寫要畫什麼", arg: true),
        .init(name: "usage", info: "看 Claude 額度用了多少", arg: false),
        .init(name: "context", info: "看這段對話佔了多少空間", arg: false),
        .init(name: "compact", info: "把長對話濃縮成重點，省額度", arg: false),
        .init(name: "recap", info: "總結這段對話", arg: false),
        .init(name: "model", info: "換模型，例如 /model sonnet", arg: true),
        .init(name: "effort", info: "思考程度：low 快、high 仔細", arg: true),
        .init(name: "insights", info: "分析使用習慣（較花額度）", arg: false),
        .init(name: "clear", info: "開始新對話", arg: false),
    ]
    private func refreshSlash() {
        let t = input.string.lowercased()
        let show = t.hasPrefix("/") && !t.contains(" ") && !t.contains("\n") && historyScroll.isHidden && card == nil
        let found = show ? Self.commands.filter { ("/" + $0.name).hasPrefix(t) } : []
        slash.items = found
        // Ten and a half rows at most: the half one shows that there are more.
        let all = CGFloat(found.count) * SlashMenu.row, h = min(all, SlashMenu.row * 10.5)
        slashScroll.frame = NSRect(x: logRect.minX + 2, y: inputRect.minY - 4 - h, width: logRect.width - 4, height: h)
        slash.frame = NSRect(x: 0, y: 0, width: slashScroll.contentSize.width, height: all)
        if slash.selected == 0 { slash.scroll(.zero) }
        if found.isEmpty { slash.leave() }
        slashScroll.isHidden = found.isEmpty
    }
    /// While the commands are showing: up and down choose, Return or Tab picks, Esc puts them away.
    private func slashKey(_ k: Selector) -> Bool {
        guard !slashScroll.isHidden else { return false }
        switch k {
        case #selector(NSResponder.moveUp(_:)): slash.step(-1)
        case #selector(NSResponder.moveDown(_:)): slash.step(1)
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)): slash.pickSelected()
        case #selector(NSResponder.cancelOperation(_:)), #selector(NSStandardKeyBindingResponding.complete(_:)): slash.leave(); slashScroll.isHidden = true
        default: return false
        }
        return true
    }
    func pick(_ c: SlashMenu.Command) {
        input.string = "/" + c.name + (c.arg ? " " : ""); input.needsDisplay = true
        window?.makeFirstResponder(input); input.setSelectedRange(NSRange(location: (input.string as NSString).length, length: 0))
        refreshSlash()
        if !c.arg { submit() }
    }
    /// Shows a saved conversation and lets the next message carry it on.
    func open(_ p: Past) {
        if let t = talk(p.id), t !== talk || t.brain.busy {   // still here: nothing to read back
            if t !== talk { swap(to: t) }
            choosing = false; hint = nil; picker.reset(); closeHistory()
            log.scrollToEndOfDocument(nil); return
        }
        if brain.busy { park() }
        brain.resume(p.id); brain.role = save.role(of: p.id)
        empty(); showSend()
        choosing = false; hint = nil; picker.reset(); closeHistory()
        note("── \(History.when(p.date)) 的對話 ──", 0xA9B4C9)
        for t in History.turns(p.id) {
            switch t.kind {
            case .you: line("你", 0xFFD83D, t.text)
            case .pet: line(save.name, 0x8BE36B, t.text)
            case .step: step(t.text, .think)
            }
        }
        note("可以直接打字，接著這段對話聊下去", 0x8BE36B)
        log.scrollToEndOfDocument(nil)
    }

    // MARK: Sending

    func submit() {
        let t = input.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !input.hasMarkedText() else { return }
        guard !brain.busy else { NSSound.beep(); return }
        let command = t.lowercased().split(separator: " ").first.map(String.init) ?? ""
        guard running < Self.most || command == "/clear" || command == "/new" else { note("已有 \(Self.most) 段對話在進行，等一段做完", 0xFF9C8A); return }
        input.string = ""; input.needsDisplay = true; refreshSlash()
        if command == "/clear" || command == "/new" { startOver(); return }
        // These change Claude itself for every app that uses it, not just this chat.
        if ["/config", "/login", "/logout", "/heapdump", "/doctor"].contains(command) { note("\(command) 會改到 Claude 本身，在這裡不開放", 0xFF9C8A); return }
        // Typed without picking: the role marked with the arrow keys, otherwise none.
        if choosing { choose(picker.chosen ?? .other, greeting: false) }
        talk.task = t
        line("你", 0xFFD83D, t)
        brain.petName = save.name
        brain.petKind = "a blocky \(save.species.english)" + (save.form > 0 ? ", now grown into \(save.species.forms[save.form])" : "")
        brain.send(t)
        showSend()
    }

    // MARK: Log

    private func append(_ s: NSAttributedString, _ t: Talk) {
        let atEnd = t === talk && log.visibleRect.maxY >= log.bounds.maxY - 30
        t.text.append(s)
        if atEnd { log.scrollToEndOfDocument(nil) }
    }
    private static let para: NSParagraphStyle = { let p = NSMutableParagraphStyle(); p.paragraphSpacing = 5; p.lineSpacing = 1; return p }()
    private func styled(_ s: String, _ c: UInt32, size: CGFloat = 13, bold: Bool = false) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: Self.font(size, bold: bold), .foregroundColor: color(c), .paragraphStyle: Self.para])
    }
    private func newline(_ t: Talk) { if t.text.length > 0, !t.text.string.hasSuffix("\n") { append(styled("\n", 0xFFFFFF), t) } }
    private func line(_ who: String, _ c: UInt32, _ text: String) {
        newline(talk)
        append(styled("<\(who)> ", c, bold: true), talk); append(styled(text + "\n", 0xF4F4F4), talk)
    }
    /// The pet that was asked speaks, even if another one has taken its place since.
    private func beginSpeech(_ t: Talk) { newline(t); t.speaking = true; append(styled("<\(t.brain.petName)> ", 0x8BE36B, bold: true), t) }
    private func speak(_ s: String, _ t: Talk) { if !t.speaking { beginSpeech(t) }; append(styled(s.replacingOccurrences(of: "**", with: ""), 0xF4F4F4), t) }
    private func step(_ t: String, _ j: Job, in owner: Talk? = nil) {
        let into = owner ?? talk
        newline(into); into.speaking = false
        let a = NSTextAttachment(), i = Sprite.forJob(j), sz = NSSize(width: i.width, height: i.height)
        a.image = NSImage(size: sz, flipped: false) { r in NSGraphicsContext.current?.imageInterpolation = .none; NSImage(cgImage: i, size: sz).draw(in: r); return true }
        a.bounds = NSRect(x: 0, y: -2, width: sz.width, height: sz.height)
        let s = NSMutableAttributedString(attributedString: NSAttributedString(attachment: a))
        s.append(styled(" " + Brain.visible(t).replacingOccurrences(of: "\n", with: " ") + "\n", 0xA9B4C9, size: 12))
        append(s, into)
    }
    func tell(_ t: String, good: Bool) { note(t, good ? 0x8BE36B : 0xFF9C8A); log.scrollToEndOfDocument(nil) }
    private func note(_ t: String, _ c: UInt32, in owner: Talk? = nil) {
        let into = owner ?? talk
        newline(into); append(styled(t + "\n", c, size: 12), into); into.speaking = false
        if into === talk, choosing { hint = (t, c); needsDisplay = true }
    }

    private func done(_ ok: Bool, _ problem: String?, _ t: Talk) {
        newline(t); t.speaking = false; t.waiting = []
        if let p = problem { note(p, 0xFF9C8A, in: t) }
        if t.brain.role == .upkeep, let id = t.brain.conversation { upkept = id }
        if t === talk { takeDown(); showSend() }
        else if t.brain.conversation == nil {   // it never began, so there is no record to open
            parked.removeAll { $0 === t }; flag(); note("\(short(t))沒有開始：\(problem ?? "")", 0xFF9C8A)
        } else {
            t.unread = true; flag(); note("\(short(t))\(ok ? "做完了" : "停下來了")，按「紀錄」看", ok ? 0x8BE36B : 0xFF9C8A)
            // Nobody is looking: give the memory back now. The next message picks it up again.
            DispatchQueue.main.async { [weak t] in if let t, !t.brain.busy { t.brain.shutDown() } }
        }
        onFinished?(ok, t.task)
    }

    // MARK: Approval

    private func asked(_ a: Ask, _ t: Talk) {
        t.waiting.append(a)
        if t !== talk { flag(); note("\(short(t))等你同意，按「紀錄」打開", 0xFFD83D); onNeedsUser?() }
        else if historyScroll.isHidden { showNext() } else { closeHistory(); onNeedsUser?() }
    }
    /// Only the conversation on screen puts up its board, so it is always clear which one is asking.
    private func showNext(ring: Bool = true) {
        let t = talk
        guard card == nil, historyScroll.isHidden, let a = t.waiting.first else { return }
        let c = AskCard(a, who: save.name, frame: NSRect(x: 14, y: 92, width: 312, height: 228))
        c.onVerdict = { [weak self] v in
            guard let self else { return }
            t.waiting.removeFirst(); self.takeDown()
            self.note(v == .no ? "✕ 你拒絕了" : v == .once ? "✓ 你同意了這一次" : "✓ 這次對話都同意：\(a.grantText)", v == .no ? 0xFF9C8A : 0x8BE36B)
            t.brain.answer(a, v)
            self.showNext()
        }
        card = c
        addSubview(c)
        if ring { onNeedsUser?() }
    }
    private func drop(_ id: String, _ t: Talk) {
        if t === talk, t.waiting.first?.id == id { takeDown() }
        t.waiting.removeAll { $0.id == id }
        flag(); showNext()
    }

    override func draw(_ d: NSRect) {
        let b = bounds
        fill(2, 0, b.width - 4, b.height, 0x000000); fill(0, 2, b.width, b.height - 4, 0x000000)
        bevel(b.insetBy(dx: 2, dy: 2), face: 0xC6C6C6, light: 0xFFFFFF, dark: 0x555555, t: 3)
        let tag = brain.role.tag
        PixelText.draw(tag.map { PixelText.fit(save.name, 146 - PixelText.image("・" + $0, size: 15, bold: true).size.width, size: 15) + "・" + $0 } ?? PixelText.fit("和\(save.name)對話", 154, size: 15), x: 15, midY: 24, size: 15, bold: true)
        bevel(logRect, face: 0x1B1C22, light: 0x373737, dark: 0xFFFFFF)
        if !picker.isHidden {
            let h = hint ?? ("這次想請\(save.name)當誰？", 0xFFD83D)
            PixelText.draw(PixelText.fit(h.text, logRect.width - 20, size: 14), x: logRect.minX + 10, midY: logRect.minY + 20, size: 14, color: h.color, bold: true)
        }
        bevel(inputRect, face: 0x000000, light: 0x373737, dark: 0xFFFFFF)
        PixelText.draw("由 Claude 驅動・可能會出錯，同意前請先看過內容", x: b.midX, midY: 393, align: .center, size: 11, color: 0x555555)
    }
}
