import AppKit
import SceneKit
import UniformTypeIdentifiers

/// Takes the keyboard only while the user is walking the adventurer around.
final class PetWindow: NSPanel {
    var playing = false, onKey: ((String, Bool) -> Void)?
    private static let names: [UInt16: String] = [13: "w", 0: "a", 1: "s", 2: "d", 126: "up", 123: "left", 125: "down", 124: "right", 49: " ", 53: "esc", 3: "f", 96: "f", 14: "e"]
    override var canBecomeKey: Bool { playing }
    override func keyDown(with e: NSEvent) { if playing, !e.modifierFlags.contains(.command), let n = Self.names[e.keyCode] { if !e.isARepeat { onKey?(n, true) } } else { super.keyDown(with: e) } }
    override func keyUp(with e: NSEvent) { if let n = Self.names[e.keyCode] { onKey?(n, false) } else { super.keyUp(with: e) } }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let testDir = CommandLine.arguments.firstIndex(of: "--selftest").map { CommandLine.arguments[$0 + 1] }
    lazy var defaults: UserDefaults = testDir == nil ? .standard : UserDefaults(suiteName: "local.blockpet.selftest")!
    lazy var save = PetSave(defaults)
    var window: PetWindow!, panel: PanelView!, status: NSStatusItem!
    let monitor = SystemMonitor()
    var brain: Brain { chat.brain }
    lazy var notes = Notifier(live: testDir == nil, defaults)
    var chat: ChatView!, chatWindow: ChatWindow!
    /// Where the panel sits among other windows: out of the way as soon as another one is used, always above, or on the desktop.
    enum Layer: String, CaseIterable { case auto, top, desk; var title: String { ["用別的視窗時自動退到後面", "浮在所有視窗上面", "貼在桌面上"][Self.allCases.firstIndex(of: self)!] } }
    var layer: Layer {
        get { Layer(rawValue: defaults.string(forKey: "layer") ?? "") ?? (defaults.object(forKey: "onTop") as? Bool == false ? .desk : .auto) }
        set { defaults.set(newValue.rawValue, forKey: "layer"); applyLevel(); comeForward() }
    }
    /// The user has turned to another window since last using this one.
    private(set) var back = false

    func applicationDidFinishLaunching(_ n: Notification) {
        if testDir != nil { defaults.removePersistentDomain(forName: "local.blockpet.selftest") }
        Sound.shared.setUp(defaults, silent: testDir != nil)
        let earned = save.unlock()   // for levels reached before there was any gear
        panel = PanelView(save: save, notes: notes, trash: Trash(live: testDir == nil))
        let small = defaults.bool(forKey: "compact")
        panel.setCompact(small)
        let vis = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800), s = small ? PanelView.compactSize : PanelView.size
        window = PetWindow(contentRect: NSRect(x: vis.maxX - s.width - 24, y: vis.minY + 24, width: s.width, height: s.height),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = true
        window.hidesOnDeactivate = false; window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary]
        window.contentView = panel; window.title = "方塊寵物監控"; window.allowsToolTipsWhenApplicationIsInactive = true
        setUpPlay()
        if testDir == nil {
            if let o = defaults.string(forKey: "origin").map(NSPointFromString),
               NSScreen.screens.contains(where: { $0.visibleFrame.intersects(NSRect(origin: o, size: s).insetBy(dx: 40, dy: 40)) }) { window.setFrameOrigin(o) }
            NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main) { [unowned self] _ in
                defaults.set(NSStringFromPoint(window.frame.origin), forKey: "origin"); placeChat()
            }
        }
        else { window.ignoresMouseEvents = true }   // the test sends its own clicks; the real cursor must not interfere
        setUpChat()
        applyLevel()
        panel.menuProvider = { [unowned self] in menu() }
        monitor.onStats = { [unowned self] in panel.update($0) }
        monitor.onApps = { [unowned self] in panel.update($0) }
        monitor.onHog = { [unowned self] in panel.update($0) }
        monitor.onBattery = { [unowned self] in panel.update($0) }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        panel.onPet = { [unowned self] in
            status.button?.image = NSImage(cgImage: save.species.portrait, size: NSSize(width: 18, height: 18))
            chat.refresh()
        }
        panel.onPet!()
        panel.onTrashRefused = { [unowned self] in if testDir == nil { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) } }
        panel.onTrashStep = { [unowned self] in applyLevel() }
        if testDir == nil { watchOthers() }
        setUpRaids()
        status.button?.setAccessibilityLabel("方塊寵物監控")
        let m = NSMenu(); m.delegate = self; status.menu = m
        // Covered or hidden: stop drawing and sampling altogether.
        NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [unowned self] _ in
            if testDir == nil { run(window.occlusionState.contains(.visible)) }
        }
        // Playing audio keeps a Mac awake, so the music rests with the screen.
        for (n, on) in [(NSWorkspace.screensDidSleepNotification, false), (NSWorkspace.screensDidWakeNotification, true), (NSWorkspace.sessionDidResignActiveNotification, false), (NSWorkspace.sessionDidBecomeActiveNotification, true)] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { [unowned self] _ in Sound.shared.setAwake(on && window.isVisible); panel.raid.awake = on }
        }
        window.orderFrontRegardless()
        Sound.shared.hour = panel.world.hour
        let lit = testDir != nil || CGDisplayIsAsleep(CGMainDisplayID()) == 0   // started with the lid closed: wait for the screen
        run(true); Sound.shared.setAwake(lit); panel.raid.awake = lit
        if testDir == nil {
            Upkeep.started { [unowned self] in changed($0) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [unowned self] in changeVersion() }   // one left waiting when the app was last closed
        }
        if let d = testDir { SelfTest(self, d).start() }
        else { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.panel.say("我是\(self.save.name)，有事按「對話」找我！") }
            if !earned.isEmpty { DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { self.panel.announce(earned) } } }
    }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows v: Bool) -> Bool { if !window.isVisible { toggleVisible() } else { comeForward() }; return false }

    // MARK: Playing, shrinking, hiding

    private func setUpPlay() {
        window.onKey = { [unowned self] k, down in
            if k == "e" { if down { panel.raid.attackNearest() } } else if k == "esc" { if down { panel.setThird(false) } } else if k == "f" { if down { panel.setFront(!panel.front) } } else if down { panel.player.keys.insert(k) } else { panel.player.keys.remove(k) }
        }
        panel.onThird = { [unowned self] on in
            window.playing = on
            if on { window.makeKeyAndOrderFront(nil); window.makeFirstResponder(nil) }
            else if window.isKeyWindow {   // hand the keyboard back to whatever was being used before
                if chatWindow.isVisible { chatWindow.makeKey() } else { window.orderOut(nil); window.orderFrontRegardless() }
            }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [unowned self] _ in panel.player.keys = [] }
        panel.onCompact = { [unowned self] in toggleCompact() }
        panel.onHide = { [unowned self] in toggleVisible() }
    }
    /// The scene stays exactly where it is on screen; only what surrounds it comes and goes.
    @objc func toggleCompact() {
        let on = !panel.compact, f = window.frame, s = on ? PanelView.compactSize : PanelView.size
        var o = NSPoint(x: f.minX + (on ? 10 : -10), y: f.maxY + (on ? -38 : 38) - s.height)
        if !on, let v = window.screen?.visibleFrame { o.x = min(v.maxX - s.width, max(v.minX, o.x)); o.y = min(v.maxY - s.height, max(v.minY, o.y)) }
        panel.setCompact(on)
        window.setFrame(NSRect(origin: o, size: s), display: true)
        window.invalidateShadow()
        defaults.set(on, forKey: "compact"); defaults.set(NSStringFromPoint(o), forKey: "origin")
        if chatWindow.isVisible { placeChat() }
    }
    // MARK: Raids

    private func setUpRaids() {
        panel.raid.onChange = { [unowned self] in
            let r = panel.raid!, t: String
            switch r.phase { case .warning: t = " \(max(0, Int(r.left.rounded(.up)))) 秒"; case .fight: t = " 戰鬥中"; default: t = "" }
            guard status.button?.title != t else { return }
            status.length = t.isEmpty ? NSStatusItem.squareLength : NSStatusItem.variableLength
            status.button?.imagePosition = t.isEmpty ? .imageOnly : .imageLeft; status.button?.title = t
        }
        notes.onOpen = { [unowned self] in if !window.isVisible { toggleVisible() } else { comeForward() } }
        notes.onFallback = { [unowned self] t, b in pointAtIcon("\(t)\n\(b)", for: 8) }
        notes.setUp()
        if testDir == nil { panel.raid.start() }
    }
    @objc func raidNow() { if !window.isVisible { toggleVisible() }; panel.raid.hurry() }
    @objc func pickPace(_ i: NSMenuItem) { panel.raid.pace = Raid.Pace(rawValue: i.representedObject as! String)! }
    @objc func toggleNotices() { notes.on.toggle() }
    @objc func openNotices() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=local.blockpet")!) }

    private let hint = NSPopover()
    private func showHint() {
        guard testDir == nil, defaults.integer(forKey: "hints") < 3 else { return }
        defaults.set(defaults.integer(forKey: "hints") + 1, forKey: "hints")
        pointAtIcon("\(save.name)躲在這裡，點一下選「顯示面板」就會回來", for: 5)
    }
    private func pointAtIcon(_ text: String, for s: Double) {
        guard testDir == nil, let b = status.button else { return }
        hint.close()
        let l = NSTextField(labelWithString: text)
        l.frame = NSRect(x: 12, y: 10, width: l.fittingSize.width, height: l.fittingSize.height)
        let v = NSView(frame: NSRect(x: 0, y: 0, width: l.frame.width + 24, height: l.frame.height + 20)); v.addSubview(l)
        let c = NSViewController(); c.view = v
        hint.contentViewController = c; hint.contentSize = v.frame.size; hint.behavior = .applicationDefined
        hint.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in self?.hint.close() }
    }
    private var running = false
    func run(_ on: Bool) {
        guard on != running else { return }
        running = on; panel.setRunning(on); on ? monitor.start() : monitor.stop()
    }
    // MARK: Chat

    private func setUpChat() {
        chat = ChatView(save: save)
        chatWindow = ChatWindow(contentRect: NSRect(origin: .zero, size: ChatView.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        chatWindow.isOpaque = false; chatWindow.backgroundColor = .clear; chatWindow.hasShadow = true
        chatWindow.hidesOnDeactivate = false; chatWindow.isReleasedWhenClosed = false
        chatWindow.collectionBehavior = window.collectionBehavior
        chatWindow.contentView = chat; chatWindow.title = "和寵物對話"
        panel.onChat = { [unowned self] in chatWindow.isVisible ? closeChat() : openChat(focus: true) }
        chat.onClose = { [unowned self] in closeChat() }
        chat.onJob = { [unowned self] in panel.pet.setJob($0) }
        chat.onNeedsUser = { [unowned self] in
            if !window.isVisible { toggleVisible() } else { comeForward() }
            Sound.shared.play("ask", 0.7)
            openChat(focus: false); panel.closeList(); panel.say(chat.card != nil ? "可以嗎？請看告示板" : "另一段對話在等你同意")
        }
        chat.onFinished = { [unowned self] ok, task in
            if ok { panel.showToast(Toast(title: "任務完成！", text: task, icon: Sprite.star)); Sound.shared.play("done", 0.7); panel.pet.celebrate() }
            if !chatWindow.isVisible { panel.say(ok ? "做完了！按「對話」看結果" : "遇到問題了，按「對話」看看") }
            changeVersion()
        }
    }
    /// A new version of this app is waiting: put it in place as soon as nothing would be interrupted.
    private var changing = false
    private func changeVersion() {
        guard testDir == nil, !changing, let n = Upkeep.ready else { return }
        guard !chat.busy else { chat.tell("新版 \(n.version) 準備好了，等其他對話做完就換上", good: true); return }
        changing = true
        chat.tell("新版 \(n.version) 準備好了，馬上自動重開換上…", good: true)
        func go() {
            if chat.busy { changing = false; return }   // a new request came first; its end brings us back here
            if panel.pet.inBattle || panel.trash.isCounting { DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: go); return }
            if Upkeep.change(to: n, conversation: chat.upkept ?? brain.conversation) { NSApp.terminate(nil) } else { changing = false; chat.tell("沒辦法開始換版，現在的版本照常使用", good: false) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: go)
    }
    /// Back after a change of version, in the conversation that asked for it.
    func changed(_ o: Upkeep.Outcome) {
        if let p = History.list().first(where: { $0.id == o.conversation }) { chat.open(p) }
        openChat(focus: false)
        chat.tell(o.ok ? "✓ 已經換上 \(o.version)，進度都還在" : "✕ \(o.version) 沒換成，現在用的是原本的 \(Upkeep.version)。\(o.why)", good: o.ok)
        brain.news = o.ok ? "version \(o.version) of this app is now installed and running." : "changing to version \(o.version) failed (\(o.why)); version \(Upkeep.version) is running again. Details are in Update/log.txt in the project folder."
    }
    /// Beside the panel: on its left if there is room, otherwise on its right.
    private func placeChat() {
        let f = window.frame, vis = (window.screen ?? NSScreen.main)?.visibleFrame ?? f, left = f.minX - ChatView.size.width - 4
        chatWindow.setFrameOrigin(NSPoint(x: left >= vis.minX ? left : f.maxX + 4, y: max(vis.minY, min(vis.maxY - ChatView.size.height, f.minY))))
    }
    func openChat(focus: Bool) {
        chat.refresh(); placeChat()
        if !chatWindow.isVisible { window.addChildWindow(chatWindow, ordered: .above); chatWindow.level = window.level }
        panel.chatSlot.active = true
        if focus { chatWindow.makeKeyAndOrderFront(nil); chatWindow.makeFirstResponder(chat.input) } else { chatWindow.orderFrontRegardless() }
    }
    func closeChat() { window.removeChildWindow(chatWindow); chatWindow.orderOut(nil); panel.chatSlot.active = false }
    func applicationWillTerminate(_ n: Notification) { chat.shutDown() }

    func applyLevel() {
        // While the Trash is about to be emptied the button that stops it stays in reach.
        // Out of the way means resting on the desktop: under every window, yet still there when the desktop is shown.
        let desk = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        let l: NSWindow.Level = layer == .desk ? desk : layer == .top || panel.trash.isCounting ? .floating : back ? desk : .normal
        guard l != window.level else { return }
        window.level = l; chatWindow.level = l
    }

    private func watchOthers() {
        let c = NSWorkspace.shared.notificationCenter
        c.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [unowned self] n in
            if (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier != getpid() { stepBack() }
        }
        c.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [unowned self] _ in stepBack() }
        // Global monitors only see clicks meant for other apps, local ones only our own.
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [unowned self] _ in stepBack() }
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [unowned self] e in if e.window === window || e.window === chatWindow { comeForward() }; return e }
    }
    func stepBack() {
        guard layer == .auto, window.isVisible, !panel.trash.isCounting, !back else { back = true; return }
        back = true; applyLevel()
    }
    @objc func comeForward() {
        back = false; applyLevel()
        guard window.isVisible else { return }
        window.orderFrontRegardless()
        if chatWindow.isVisible { chatWindow.orderFrontRegardless() }
    }

    func menu() -> NSMenu { let m = NSMenu(); fillMenu(m); return m }
    func fillMenu(_ m: NSMenu) {
        m.removeAllItems()
        func add(_ t: String, _ a: Selector, _ on: Bool = false) { let i = m.addItem(withTitle: t, action: a, keyEquivalent: ""); i.target = self; i.state = on ? .on : .off }
        func sub(_ t: String, _ fill: (NSMenu) -> Void) { let i = m.addItem(withTitle: t, action: nil, keyEquivalent: ""), s = NSMenu(); fill(s); i.submenu = s }
        func item(_ s: NSMenu, _ t: String, _ a: Selector, _ on: Bool = false, _ o: String? = nil, tag: Int = 0) {
            let i = s.addItem(withTitle: t, action: a, keyEquivalent: ""); i.target = self; i.state = on ? .on : .off; i.representedObject = o; i.tag = tag
        }
        if window.isVisible, back, layer == .auto { add("叫到最前面", #selector(comeForward)) }
        add(window.isVisible ? "隱藏面板" : "顯示面板", #selector(toggleVisible))
        add("只留寵物畫面", #selector(toggleCompact), panel.compact)
        m.addItem(.separator())
        sub("視角") { s in for (i, t) in ["寵物", "冒險家背面（第三人稱）", "冒險家正面"].enumerated() { item(s, t, #selector(pickView), i == (panel.third ? panel.front ? 2 : 1 : 0), tag: i) } }
        sub("時間") { s in for c in Clock.allCases { item(s, c.title, #selector(pickClock), c == panel.clock, c.rawValue) } }
        sub("換寵物") { s in for p in Species.allCases { item(s, "\(save.name(p))（\(p.forms[Species.form(level: save.level(p))]) Lv.\(save.level(p))）", #selector(pickPet), p == save.species, p.rawValue) } }
        sub("怪物侵襲") { s in
            let r = panel.raid!, n = r.next
            func line(_ t: String) { let i = s.addItem(withTitle: t, action: nil, keyEquivalent: ""); i.isEnabled = false }
            line(r.phase == .fight ? "正在打第 \(r.battle?.wave.number ?? n.number)/\(Wave.last) 波" : "下一波：第 \(n.number)/\(Wave.last) 波・" + (n.isBoss ? "魔王" : "怪物") + " Lv.\(n.level)")
            line("戰績：打贏 \(r.won) 次・倒下 \(r.lost) 次")
            s.addItem(.separator())
            if r.phase == .quiet || r.phase == .warning { item(s, r.phase == .quiet ? "現在就迎戰" : "不等了，馬上開打", #selector(raidNow)); s.addItem(.separator()) }
            for p in Raid.Pace.allCases { item(s, p.title, #selector(pickPace), p == r.pace, p.rawValue) }
            s.addItem(.separator())
            item(s, "侵襲時通知我", #selector(toggleNotices), notes.on)
            if notes.on { notes.refresh(); if notes.allowed != true { item(s, "允許系統通知…", #selector(openNotices)) } }
        }
        sub("聲音") { s in
            item(s, "背景音樂", #selector(toggleMusic), Sound.shared.music); item(s, "音效", #selector(toggleEffects), Sound.shared.effects)
            s.addItem(.separator())
            for (t, v) in [("音量：小", 25), ("音量：中", 50), ("音量：大", 100)] { item(s, t, #selector(pickVolume), Int(Sound.shared.volume * 100) == v, tag: v) }
            s.addItem(.separator())
            item(s, "用自己的音樂…", #selector(ownMusic), Sound.shared.hasOwn)
            if Sound.shared.hasOwn { item(s, "換回內建音樂", #selector(builtInMusic)) }
        }
        m.addItem(.separator())
        sub("視窗位置") { s in for l in Layer.allCases { item(s, l.title, #selector(pickLayer), l == layer, l.rawValue) } }
        m.addItem(.separator())
        add("幫寵物改名…", #selector(rename))
        m.addItem(.separator())
        add("結束", #selector(quit))
    }
    @objc func toggleVisible() {
        if window.isVisible { closeChat(); panel.setThird(false); window.orderOut(nil); run(false); Sound.shared.setAwake(false); showHint() }
        else { hint.close(); back = false; applyLevel(); window.orderFrontRegardless(); run(true); Sound.shared.setAwake(true) }
    }
    @objc func pickView(_ i: NSMenuItem) { if !window.isVisible { toggleVisible() }; if i.tag == 0 { panel.setThird(false) } else { panel.setFront(i.tag == 2) } }
    @objc func pickClock(_ i: NSMenuItem) { panel.setClock(Clock(rawValue: i.representedObject as! String)!) }
    @objc func pickPet(_ i: NSMenuItem) { panel.choose(Species(rawValue: i.representedObject as! String)!) }
    @objc func toggleMusic() { Sound.shared.music.toggle(); panel.refreshSound() }
    @objc func toggleEffects() { Sound.shared.effects.toggle(); panel.refreshSound() }
    @objc func pickVolume(_ i: NSMenuItem) { Sound.shared.volume = Float(i.tag) / 100; Sound.shared.play("pop", 0.6) }
    @objc func ownMusic() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.audio]; p.allowsMultipleSelection = true; p.message = "選擇要當背景音樂的檔案（會複製一份）"; p.prompt = "使用"
        NSApp.activate(ignoringOtherApps: true)
        if p.runModal() == .OK { let n = Sound.shared.useOwn(p.urls); panel.refreshSound(); panel.say(n > 0 ? "換成你的 \(n) 首音樂了" : "這些檔案播不出來") }
    }
    @objc func builtInMusic() { Sound.shared.useBuiltIn(); panel.say("換回內建音樂了") }
    @objc func pickLayer(_ i: NSMenuItem) { layer = Layer(rawValue: i.representedObject as! String)! }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func rename() {
        let a = NSAlert(); a.messageText = "幫寵物取個新名字"; a.addButton(withTitle: "好"); a.addButton(withTitle: "取消")
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24)); f.stringValue = save.name
        a.accessoryView = f; a.window.initialFirstResponder = f
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let n = f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { save.name = String(n.prefix(12)); panel.needsDisplay = true; chat.refresh(); panel.say("我叫\(save.name)！") }
    }
}
extension AppDelegate: NSMenuDelegate { func menuNeedsUpdate(_ m: NSMenu) { fillMenu(m) } }

if let i = CommandLine.arguments.firstIndex(of: "--icon") {
    // Draws the app icon for build.sh.
    let n = 1024, ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .none
    var r = RNG(5)
    ctx.draw(pixels(16, 16) { x, y in shade(y < 11 ? 0x7DBBFF : y < 13 ? 0x6DB547 : 0x84603F, 0.94 + 0.12 * r.unit()) }, in: CGRect(x: 96, y: 96, width: 832, height: 832))
    ctx.draw(Sprite.face, in: CGRect(x: 226, y: 200, width: 572, height: 572))
    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    exit(0)
}
if let i = CommandLine.arguments.firstIndex(of: "--audio") { Bake.all(CommandLine.arguments[i + 1]); exit(0) }   // renders the sounds for build.sh
signal(SIGPIPE, SIG_IGN)   // a helper that has exited must not take the app down with it
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
