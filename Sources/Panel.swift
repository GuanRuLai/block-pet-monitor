import AppKit
import SceneKit

/// Clicks on the pet pat it; clicks on the grass call it over, or walk the player there. Dragging moves the window.
final class PetSceneView: SCNView {
    var pet: Pet!, onGround: ((SCNVector3) -> Void)?
    /// Asked first, with the point clicked; true if there was a monster there.
    var onMonster: ((CGPoint) -> Bool)?, den: SCNNode!, onDen: (() -> Void)?
    private var press: NSEvent?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { press = e }
    override func mouseDragged(with e: NSEvent) {
        guard let p = press, hypot(e.locationInWindow.x - p.locationInWindow.x, e.locationInWindow.y - p.locationInWindow.y) > 4 else { return }
        press = nil; window?.performDrag(with: p)
    }
    override func mouseUp(with e: NSEvent) {
        guard press != nil else { return }
        press = nil
        let p = convert(e.locationInWindow, from: nil)
        if onMonster?(p) == true { return }
        let hits = hitTest(p, options: [.searchMode: SCNHitTestSearchMode.all.rawValue])
        if hits.contains(where: { h in var n: SCNNode? = h.node; while let c = n { if c === pet.root { return true }; n = c.parent }; return false }) { pet.pat(); return }
        if let f = hits.first(where: { !$0.node.isHidden }), sequence(first: f.node, next: \.parent).contains(where: { $0 === den }) { onDen?(); return }
        if let g = hits.first(where: { $0.worldNormal.y > 0.5 && abs($0.worldCoordinates.y) < 0.05 }) { onGround?(g.worldCoordinates) }
    }
    override func rightMouseDown(with e: NSEvent) { superview?.rightMouseDown(with: e) }
}

struct Toast { var title: String, text: String, icon: CGImage }

/// Speech bubble and the memory list, drawn over the scene. Never takes clicks.
final class OverlayView: NSView {
    var bubble: String? { didSet { if bubble != oldValue { needsDisplay = true } } }
    var anchor = CGPoint.zero { didSet { if bubble != nil, hypot(anchor.x - oldValue.x, anchor.y - oldValue.y) > 0.5 { needsDisplay = true } } }
    var apps: [AppUsage]? { didSet { needsDisplay = true } }
    var toast: Toast? { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func draw(_ r: NSRect) {
        if let apps {
            fill(0, 0, bounds.width, bounds.height, 0x10121C, 0.82)
            PixelText.draw("誰在吃記憶體？", x: 12, midY: 18, size: 14, color: 0xFFD83D, shadow: 0x3F350F, bold: true)
            let top = Double(apps.first?.bytes ?? 1)
            for (i, a) in apps.enumerated() {
                let y = 46 + CGFloat(i) * 26
                fill(12, y + 9, bounds.width - 24, 3, 0xFFFFFF, 0.12)
                fill(12, y + 9, ((bounds.width - 24) * Double(a.bytes) / top).rounded(), 3, i == 0 ? 0xF0703C : 0x7CCB4B)
                PixelText.draw(PixelText.fit(a.name, 190), x: 12, midY: y, color: 0xFFFFFF, shadow: 0x2A2A2A)
                PixelText.draw(gb(a.bytes), x: bounds.width - 12, midY: y, align: .right, color: 0xFFFFFF, shadow: 0x2A2A2A)
            }
        } else if let bubble {
            let w = PixelText.image(bubble).size.width + 20, h: CGFloat = 26
            let x = min(bounds.width - w - 6, max(6, anchor.x - w / 2)).rounded(), y = max(6, anchor.y - h - 10).rounded()
            let tx = min(x + w - 14, max(x + 8, anchor.x)).rounded()
            fill(x + 2, y, w - 4, h, 0x2A211C); fill(x, y + 2, w, h - 4, 0x2A211C)
            fill(tx - 4, y + h, 8, 2, 0x2A211C); fill(tx - 2, y + h + 2, 4, 2, 0x2A211C)
            fill(x + 2, y + 2, w - 4, h - 4, 0xFFFDF4); fill(tx - 2, y + h - 2, 4, 3, 0xFFFDF4)
            PixelText.draw(bubble, x: x + w / 2, midY: y + h / 2, align: .center)
        }
        if let toast {
            let r = NSRect(x: bounds.width - 256, y: 6, width: 224, height: 42)
            fill(r.minX, r.minY, r.width, r.height, 0x000000)
            bevel(r.insetBy(dx: 1, dy: 1), face: 0x212121, light: 0x5A5A5A, dark: 0x3A3A3A)
            blit(toast.icon, x: r.minX + 20 - CGFloat(toast.icon.width), y: r.midY - CGFloat(toast.icon.height), scale: 2)
            PixelText.draw(toast.title, x: r.minX + 38, midY: r.minY + 13, color: 0xFFD83D, bold: true)
            PixelText.draw(PixelText.fit(toast.text, 178, size: 12), x: r.minX + 38, midY: r.minY + 29, size: 12, color: 0xFFFFFF)
        }
    }
}

final class SlotButton: NSView {
    var icon: CGImage { didSet { needsDisplay = true } }
    var title: String { didSet { needsDisplay = true; setAccessibilityLabel(title); if mini { toolTip = title } } }
    var active = false { didSet { needsDisplay = true } }
    /// How much of the wait before it can be used again is left, 0...1.
    var cooling: CGFloat = 0 { didSet { cooling = (cooling * 24).rounded(.up) / 24; if cooling != oldValue { needsDisplay = true } } }
    /// A number in the corner; 0 shows none.
    var badge = 0 { didSet { if badge != oldValue { needsDisplay = true; setAccessibilityLabel(badge > 0 ? "\(title)，\(badge) 個" : title) } } }
    var alarm = false { didSet { if alarm != oldValue { needsDisplay = true } } }
    private let action: () -> Void, mini: Bool
    private var over = false { didSet { needsDisplay = true } }
    private var down = false { didSet { needsDisplay = true } }
    init(_ icon: CGImage, _ title: String, mini: Bool = false, _ action: @escaping () -> Void) {
        self.icon = icon; self.title = title; self.action = action; self.mini = mini
        super.init(frame: .zero)
        if mini { toolTip = title; wantsLayer = true }
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(title)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func accessibilityPerformPress() -> Bool { action(); return true }
    override func mouseEntered(with e: NSEvent) { over = true }
    override func mouseExited(with e: NSEvent) { over = false }
    override func mouseDown(with e: NSEvent) { down = true }
    override func mouseUp(with e: NSEvent) {
        down = false
        if bounds.contains(convert(e.locationInWindow, from: nil)) { Sound.shared.play("click", 0.5); action() }
    }
    override func draw(_ r: NSRect) {
        if mini {
            bevel(bounds, face: alarm ? 0xC23B2E : active ? 0x5E8F48 : over ? 0x8C96AB : 0x5F6168, light: down ? 0x2E2E2E : 0xB4B8C0, dark: down ? 0xB4B8C0 : 0x2E2E2E, t: 1.5)
            blit(icon, x: (bounds.midX - CGFloat(icon.width) * 0.75) , y: bounds.midY - CGFloat(icon.height) * 0.75, scale: 1.5)
            return
        }
        bevel(bounds, face: alarm ? 0xC23B2E : over ? 0xA9B4C9 : 0x8B8B8B, light: 0x373737, dark: 0xFFFFFF)
        let s: CGFloat = 2.5, d: CGFloat = down ? 2 : 0
        blit(icon, x: ((bounds.width - CGFloat(icon.width) * s) / 2).rounded(), y: 20 - CGFloat(icon.height) * s / 2 + d, scale: s)
        PixelText.draw(title, x: bounds.midX, midY: bounds.height - 12 + d, align: .center, size: title.count > 2 ? 11 : 12, color: 0xFFFFFF, shadow: 0x3F3F3F)
        if badge > 0 {
            let t = badge > 99 ? "99+" : "\(badge)", w = CGFloat(t.count) * 6 + 6
            fill(bounds.width - w - 2, 2, w, 13, 0x5A120C); fill(bounds.width - w - 1, 3, w - 2, 11, 0xE0403A)
            PixelText.draw(t, x: bounds.width - 2 - w / 2, midY: 8.5, align: .center, size: 9, color: 0xFFFFFF, bold: true)
        }
        if cooling > 0 { let h = (bounds.height - 4) * cooling; fill(2, bounds.height - 2 - h, bounds.width - 4, h, 0x101010, 0.55) }
        if active { color(0xFFFFFF).setStroke(); let p = NSBezierPath(rect: bounds.insetBy(dx: 1.5, dy: 1.5)); p.lineWidth = 3; p.stroke() }
    }
}

final class PanelView: NSView {
    static let size = NSSize(width: 320, height: 414), compactSize = NSSize(width: 300, height: 184)
    let world = World(), pet: Pet, player = Player(), sceneView: PetSceneView, overlay = OverlayView(), hud = HudView(), bag: BagView
    private(set) var raid: Raid!
    let den = Den(), trash: Trash
    private(set) var slots: [SlotButton] = [], minis: [SlotButton] = []
    private var stats = Stats(), apps: [AppUsage] = []
    private(set) var battery: BatteryHealth?, hog: Hog?
    private var bubbleUntil = 0.0, last = 0.0, timer: Timer?, warned = ""
    var menuProvider: (() -> NSMenu)?, onChat: (() -> Void)?, onThird: ((Bool) -> Void)?, onCompact: (() -> Void)?, onHide: (() -> Void)?, onPet: (() -> Void)?
    var chatSlot: SlotButton { slots[0] }
    private var sleepSlot: SlotButton { slots[3] }
    private var listSlot: SlotButton { slots[4] }
    var bagSlot: SlotButton { slots[5] }
    private var trashSlot: SlotButton { slots[6] }
    var sceneRect: NSRect { compact ? NSRect(x: 4, y: 4, width: 292, height: 176) : NSRect(x: 14, y: 42, width: 292, height: 176) }
    /// Only the scene, with its buttons appearing under the cursor.
    private(set) var compact = false
    private(set) var third = false, front = false
    private var inside = false { didSet { showMinis() } }
    private(set) var clock: Clock
    private var shown: Double

    init(save: PetSave, notes: Notifier, trash: Trash) {
        self.trash = trash; remindAt = max(Date().timeIntervalSince1970 + 60, save.d.double(forKey: "trashRemind"))
        clock = Clock(rawValue: save.d.string(forKey: "clock") ?? "") ?? .real
        shown = clock.hour
        pet = Pet(world: world, save: save); bag = BagView(save)
        sceneView = PetSceneView(frame: .zero, options: [SCNView.Option.preferLowPowerDevice.rawValue: true])
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        wantsLayer = true
        sceneView.scene = world.scene; sceneView.pointOfView = world.camera; sceneView.pet = pet
        sceneView.antialiasingMode = .multisampling2X; sceneView.preferredFramesPerSecond = 30
        overlay.wantsLayer = true
        addSubview(sceneView); addSubview(hud); addSubview(overlay); addSubview(bag)
        slots = [
            SlotButton(Sprite.chat, "對話") { [weak self] in self?.onChat?() },
            SlotButton(Sprite.foods[save.species.index], "餵食") { [weak self] in guard let self else { return }; self.closeList(); if self.raid.phase == .fight { self.raid.treat() } else { self.pet.feed() } },
            SlotButton(Sprite.ball, "玩球") { [weak self] in guard let self else { return }; self.closeList(); if self.raid.phase == .fight { self.raid.ball() } else { self.pet.throwBall() } },
            SlotButton(Sprite.moon, "睡覺") { [weak self] in self?.closeList(); self?.pet.toggleSleep() },
            SlotButton(Sprite.lens, "偵查") { [weak self] in self?.toggleList() },
            SlotButton(Sprite.bag, "背包") { [weak self] in self?.toggleBag() },
            SlotButton(Sprite.bin, "垃圾桶") { [weak self] in self?.pressTrash() },
        ]
        for (i, s) in slots.enumerated() { s.frame = NSRect(x: 14 + CGFloat(i) * 42, y: 346, width: 40, height: 54); addSubview(s) }
        minis = [
            SlotButton(Sprite.person, "看冒險家（第三人稱）", mini: true) { [weak self] in self?.nextView() },
            SlotButton(clock.icon, "", mini: true) { [weak self] in guard let self else { return }; self.setClock(self.clock.next) },
            SlotButton(Sprite.note, "", mini: true) { [weak self] in Sound.shared.cycle(); self?.refreshSound(); self?.say(["靜音了", "只開音效", "音樂和音效都開"][Sound.shared.stage]) },
            SlotButton(Sprite.shrink, "", mini: true) { [weak self] in self?.onCompact?() },
            SlotButton(Sprite.cross, "隱藏（從選單列叫回來）", mini: true) { [weak self] in self?.onHide?() },
            SlotButton(Sprite.chat, "對話", mini: true) { [weak self] in self?.onChat?() },
            SlotButton(Sprite.bin, "清空垃圾桶", mini: true) { [weak self] in self?.pressTrash() },
        ]
        minis.forEach(addSubview)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        world.scene.rootNode.addChildNode(player.node); world.scene.rootNode.addChildNode(den.node)
        den.show(save.species, save.level, animated: false)
        player.dress(save.wearing)
        world.onTint = { [weak self] c in self?.pet.body.mats.setTint(c); self?.player.setTint(c); self?.den.setLight(c) }
        world.setHour(shown)
        sceneView.onGround = { [weak self] p in
            guard let self else { return }
            if self.third { self.player.goal = CGPoint(x: min(World.field.x.upperBound, max(World.field.x.lowerBound, p.x)), y: min(World.field.z.upperBound, max(World.field.z.lowerBound, p.z))) }
            else { self.pet.walk(to: p) }
        }
        raid = Raid(self, save.d, notes)
        hud.project = { [weak self] p in guard let v = self?.sceneView.projectPoint(p), v.z < 1 else { return nil }; return CGPoint(x: v.x, y: v.y) }
        sceneView.onMonster = { [weak self] p in guard let self, let f = self.raid.arena?.pick(p) else { return false }; self.raid.attack(f); return true }
        sceneView.den = den.node
        sceneView.onDen = { [weak self] in guard let self else { return }; if self.third { self.say("\(self.den.species!.denWord)：\(Den.name(self.den.level))") } else { self.pet.toggleSleep() } }
        pet.bed = { [weak self] in guard let self, !self.third else { return nil }; return (self.den.bed, Den.turned + 0.1) }
        world.camera.addChildNode(player.hand)
        pet.onHand = { [weak self] a in guard let self, self.third || a != .pat else { return }; self.player.act(a, food: Sprite.foods[self.pet.kind.index], firstPerson: !self.third) }
        pet.hand = { [weak self] in self?.player.palm ?? SCNVector3Zero }
        pet.owner = { [weak self] in self.flatMap { $0.third ? $0.player.at : nil } }
        pet.say = { [weak self] s in self?.say(s) }
        pet.changed = { [weak self] in self?.refreshPet() }
        pet.gaze = { [weak self] in self?.gaze() ?? .zero }
        pet.onGear = { [weak self] g in self?.announce(g) }
        pet.onReborn = { [weak self] in self?.onPet?() }
        pet.onEvolved = { [weak self] f in self?.showToast(Toast(title: "進化了！", text: "變成\(f)", icon: Sprite.star)); self?.onPet?() }
        trash.onStep = { [weak self] in self?.showTrash(); self?.onTrashStep?() }
        trash.onNews = { [weak self] n in self?.hear(n) }
        bag.onClose = { [weak self] in self?.toggleBag() }
        bag.onGear = { [weak self] g in
            guard let self else { return }
            save.toggle(g); Sound.shared.play("equip", 0.6)
            if g.forPet { if !self.pet.isEvolving { self.pet.rebuild() } } else { self.player.dress(save.wearing) }
            self.bag.refreshModel(show: g.forPet)
        }
        bag.onPet = { [weak self] s in self?.choose(s) }
        layoutScene(); refreshSound(); refreshClock()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { window?.performDrag(with: e) }
    override func rightMouseDown(with e: NSEvent) { if let m = menuProvider?() { NSMenu.popUpContextMenu(m, with: e, for: self) } }

    override func mouseEntered(with e: NSEvent) { inside = true }
    override func mouseExited(with e: NSEvent) { inside = false }

    // MARK: Views and modes

    private func layoutScene() {
        let r = sceneRect
        sceneView.frame = r; overlay.frame = r; bag.frame = r; hud.frame = r; hud.needsLayout = true
        for s in slots { s.isHidden = compact }
        for (i, b) in minis.enumerated() { b.frame = NSRect(x: r.maxX - 24, y: r.minY + 4 + CGFloat(i) * 23, width: 20, height: 20) }
        minis[3].icon = compact ? Sprite.grow : Sprite.shrink; minis[3].title = compact ? "展開面板" : "只留寵物畫面"
        showMinis(); needsDisplay = true
    }
    private func showMinis() {
        let on = (!compact || inside) && bag.isHidden && overlay.apps == nil
        for (i, b) in minis.enumerated() { b.isHidden = !on || (i >= 5 && !compact) }
    }
    func setCompact(_ on: Bool) { closeList(); compact = on; layoutScene() }
    func setThird(_ on: Bool) {
        guard on != third else { return }
        closeList()
        third = on; front = false; minis[0].active = on; minis[0].title = on ? "看正面" : "看冒險家（第三人稱）"
        player.reset(); player.node.isHidden = !on
        if on { pet.roaming = true; showToast(Toast(title: "冒險開始！", text: "WASD 走・空白鍵跳・F 看正面", icon: Sprite.person)) } else { pet.comeHome() }
        onThird?(on)
    }
    /// Pet, then the adventurer from behind, then from the front, then back to the pet.
    func nextView() { if !third { setThird(true) } else if !front { setFront(true) } else { setThird(false) } }
    func setFront(_ on: Bool) {
        setThird(true)
        guard on != front else { return }
        front = on; minis[0].title = on ? "回到寵物視角" : "看正面"
    }
    func setClock(_ c: Clock) { clock = c; pet.save.d.set(c.rawValue, forKey: "clock"); refreshClock(); say(c == .game ? "20 分鐘過完一天！" : c == .real ? "跟著現在的時間" : "變成\(c.title)囉") }
    private func refreshClock() { minis[1].icon = clock.icon; minis[1].title = "時間：" + clock.title }
    func refreshSound() { let i = Sound.shared.stage; minis[2].icon = [Sprite.mute, Sprite.soft, Sprite.note][i]; minis[2].title = "聲音：" + ["靜音", "只有音效", "音樂和音效"][i] }
    func choose(_ s: Species) {
        guard s != pet.kind else { return }
        if pet.change(to: s) { slots[1].icon = Sprite.foods[s.index]; onPet?(); refreshPet(); if !bag.isHidden { toggleBag() } }
        else { if !bag.isHidden { toggleBag() }; say(pet.job != nil ? "等我忙完再換！" : pet.inBattle ? "打完再換！" : "等我一下再換！") }
    }
    func announce(_ g: [Gear]) {
        player.dress(pet.save.wearing)
        for x in g { showToast(Toast(title: "獲得裝備！", text: x.name + (x.forPet ? "（寵物）" : "（冒險家）"), icon: x.icon)) }
        bag.needsDisplay = true
    }
    func toggleBag() {
        let open = bag.isHidden
        closeList()
        if open { bag.open() }
        bagSlot.active = open; showMinis()
    }

    // MARK: Updates

    func setRunning(_ on: Bool) {
        timer?.invalidate(); timer = nil
        raid.watched = on
        guard on else { trash.cancel(); return }
        last = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.frameTick() }
        t.tolerance = 0.008
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    private var skip = 0
    private func frameTick() {
        skip += 1
        if pet.resting, !third, bag.isHidden, raid.phase == .quiet, skip % 3 != 0 { return }   // a sleeping pet needs far fewer frames
        let now = CACurrentMediaTime(), dt = CGFloat(min(0.12, now - last)); last = now
        SCNTransaction.begin(); SCNTransaction.disableActions = true
        var d = (clock.hour - shown).truncatingRemainder(dividingBy: 24)
        if d > 12 { d -= 24 } else if d < -12 { d += 24 }
        shown = (shown + max(-5 * dt, min(5 * dt, d)) + 24).truncatingRemainder(dividingBy: 24)   // the sun travels, rather than jumping
        world.setHour(shown); Sound.shared.hour = shown
        player.moveHands(dt)
        if third {
            player.tick(dt)
            // The pet's spot: ahead and to the right, or standing beside the player for the front view.
            let f = player.forward, ahead: CGFloat = front ? 0 : 2.3, right: CGFloat = front ? -1.45 : 1.1
            let o = CGPoint(x: player.at.x + f.x * ahead - f.y * right, y: player.at.y + f.y * ahead + f.x * right)
            pet.beside = front
            pet.follow(CGPoint(x: min(7, max(-4.6, o.x)), y: min(9.5, max(-0.6, o.y))), player.yaw + (front ? 0 : .pi))
        }
        raid.frame(dt); pet.tick(dt); raid.draw(dt); den.tick(dt)
        world.drift(dt); world.aim(dt, third ? player : nil, front: front, lift: pet.altitude, wide: raid.wide, pan: raid.pan)
        if !bag.isHidden { bag.tick(dt) }
        SCNTransaction.commit()
        if overlay.bubble != nil {
            if now > bubbleUntil { overlay.bubble = nil } else { overlay.anchor = headPoint() }
        }
    }
    /// The top of the pet's head in the overlay's flipped coordinates.
    private func headPoint() -> CGPoint {
        let p = pet.root.position, v = sceneView.projectPoint(pet.stage.convertPosition(SCNVector3(p.x, p.y + (pet.mode == .sleep ? 1.0 : 1.2) * pet.size, p.z), to: nil))
        return v.z > 1 ? CGPoint(x: sceneRect.width / 2, y: 46) : CGPoint(x: v.x, y: max(42, sceneRect.height - v.y))
    }
    private func gaze() -> CGPoint {
        guard let w = window else { return .zero }
        let h = headPoint(), m = NSEvent.mouseLocation
        let s = w.convertPoint(toScreen: convert(CGPoint(x: sceneRect.minX + h.x, y: sceneRect.minY + h.y + 25), to: nil))
        return CGPoint(x: m.x - s.x, y: m.y - s.y)
    }
    func say(_ s: String, for d: Double = 3) { overlay.bubble = s; overlay.anchor = headPoint(); bubbleUntil = CACurrentMediaTime() + d }
    func refreshPet() {
        if den.show(pet.save.species, pet.save.level, animated: timer != nil) {
            showToast(Toast(title: "\(pet.kind.denWord)升級！", text: "變成\(Den.name(den.level))", icon: Sprite.house)); Sound.shared.play("tap", 0.5)
        }
        let a = pet.mode == .sleep
        bag.needsDisplay = true
        sleepSlot.title = a ? "起床" : "睡覺"; sleepSlot.icon = a ? Sprite.sun : Sprite.moon
        let f = raid.phase == .fight
        if (slots[1].title == "補血") != f { slots[1].title = f ? "補血" : "餵食"; slots[2].title = f ? "砸球" : "玩球"; if !f { setCooling(heal: 0, ball: 0) } }
        needsDisplay = true
    }
    func setCooling(heal: CGFloat, ball: CGFloat) { slots[1].cooling = heal; slots[2].cooling = ball }
    func toggleList() {
        let open = overlay.apps == nil
        closeList()
        if open { overlay.apps = apps; listSlot.active = true; showMinis() }
    }
    /// Closes whatever covers the scene.
    func closeList() { overlay.apps = nil; listSlot.active = false; bag.close(); bagSlot.active = false; showMinis() }
    private var toasts: [Toast] = [], toastTurn = 0
    /// One after another, except that news from a battle does not wait.
    func showToast(_ t: Toast, now: Bool = false) {
        if now { toasts = [t] + toasts.dropFirst().filter { $0.title == "獲得裝備！" }; nextToast() }
        else { toasts.append(t); if toasts.count == 1 { nextToast() } }
    }
    private func nextToast() {
        toastTurn += 1; let turn = toastTurn
        overlay.toast = toasts.first
        guard let t = toasts.first else { return }
        if t.title == "獲得裝備！" { Sound.shared.play("equip", 0.6) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.6) { [weak self] in guard let self, self.toastTurn == turn else { return }; self.toasts.removeFirst(); self.nextToast() }
    }

    func update(_ s: Stats) {
        stats = s; pet.stats = s
        let heat = hog.map { "好熱…\($0.name)最吃效能，不用的話關掉吧" } ?? "好熱…關掉一些吃效能的程式吧"
        let (k, w) = s.pressure >= 4 ? ("mem", "記憶體快爆了！關些程式吧") : s.thermal >= 1 ? ("hot", heat) : s.disk > 0.93 ? ("disk", "硬碟快滿了，該整理囉") : pet.save.fullness < 20 ? ("food", "肚子咕嚕咕嚕叫…") : ("", "")
        if raid.phase == .quiet { if !k.isEmpty, k != warned, pet.mode != .sleep { say(w, for: k == "hot" ? 7 : 3) }; warned = k }
        mindTrash()
        needsDisplay = true
    }

    // MARK: The Trash

    /// When to look at the Trash again, and when the pet may next bring it up.
    var lookAt = 0.0, remindAt: Double
    private func pressTrash() {
        closeList()
        if trash.step == .idle, raid.phase == .fight { say("打完再清！") } else { trash.press() }
    }
    private func showTrash() {
        let n = trash.items
        trashSlot.badge = trash.step == .idle ? n : 0
        switch trash.step {
        case .idle: trashSlot.title = "垃圾桶"
        case .asking: trashSlot.title = "看一下"
        case .counting(let k): trashSlot.title = "取消 \(k)"; Sound.shared.play("tap", 0.5)
        case .sweeping: trashSlot.title = "清理中"
        }
        trashSlot.alarm = trash.isCounting
        trashSlot.icon = trashSlot.alarm ? Sprite.crossWhite : n > 0 ? Sprite.binFull : Sprite.bin
        minis[6].icon = trashSlot.icon; minis[6].alarm = trashSlot.alarm; minis[6].title = trashSlot.alarm ? "取消，不要清空" : n > 0 ? "清空垃圾桶（\(n) 個）" : "垃圾桶是空的"
    }
    private func hear(_ n: Trash.News) {
        switch n {
        case .empty: say("垃圾桶是空的，好乾淨！")
        case .refused:
            showToast(Toast(title: "需要你的允許", text: "打開「Finder」的開關再按一次", icon: Sprite.bin), now: true); onTrashRefused?()
        case .failed: showToast(Toast(title: "沒有清成功", text: "可能有檔案正在使用，等等再試", icon: Sprite.binFull), now: true)
        case .soon(let k): showToast(Toast(title: "\(Trash.grace) 秒後清空垃圾桶", text: "永久刪除 \(k) 個・再按一次取消", icon: Sprite.binFull), now: true)
        case .kept: showToast(Toast(title: "取消了", text: "垃圾桶裡的東西都還在", icon: Sprite.binFull), now: true)
        case .done(let items, let bytes):
            let s = pet.save, up = min(s.trashLevels(items: items, bytes: bytes), PetSave.topLevel - s.level)
            if up > 0 { s.markTrash() }
            showToast(Toast(title: "清掉 \(items) 個垃圾！", text: (up > 0 ? "\(s.name)升 \(up) 級" : "＋20 經驗") + (bytes >= 100_000_000 ? "・多出 \(gb(UInt64(bytes)))" : ""), icon: Sprite.star), now: true)
            Sound.shared.play("pop", 0.7); pet.thank(levels: up)
        }
    }
    var onTrashRefused: (() -> Void)?, onTrashStep: (() -> Void)?
    /// Keeps the number on the button right and, about once an hour, has the pet mention it.
    private func mindTrash() {
        let now = Date().timeIntervalSince1970
        guard now >= lookAt else { return }
        lookAt = now + 10
        if trash.step == .idle { showTrash() }
        let n = trash.items
        guard n > 0, now >= remindAt, trash.step == .idle, raid.phase == .quiet, pet.free, pet.job == nil, overlay.bubble == nil, overlay.toast == nil, overlay.apps == nil, bag.isHidden else { return }
        say(pet.save.trashBonusWaits ? "垃圾桶有 \(n) 個東西，清掉我會升級！" : "垃圾桶有 \(n) 個東西，該清囉", for: 7)
        remindAt = now + .random(in: 2700...5400); pet.save.d.set(remindAt, forKey: "trashRemind")
    }
    func update(_ h: Hog?) { hog = h; if stats.thermal >= 1 { needsDisplay = true } }
    /// A fresh battery reading, and at the turn of each week the reward for keeping it healthy.
    func update(_ b: BatteryHealth?) {
        battery = b; needsDisplay = true
        guard let b else { return }
        let s = pet.save
        switch s.check(b) {
        case .same: break
        case .first: say("我會幫你看電池！健康度一週沒掉，我就升級", for: 7)
        case .kept(let up):
            showToast(Toast(title: "電池健康度維持 \(b.health)%！", text: up > 0 ? "\(s.name)升 \(up) 級" : "＋20 經驗", icon: Sprite.battery), now: true)
            Sound.shared.play("pop", 0.7); pet.thank(levels: up, bits: Sprite.battery)
        case .dropped(let a, let z): say("電池健康度從 \(a)% 掉到 \(z)%，這週沒有獎勵", for: 7)
        }
    }
    func update(_ a: [AppUsage]) { apps = a; if overlay.apps != nil { overlay.apps = a }; needsDisplay = true }

    // MARK: Drawing

    override func draw(_ dirty: NSRect) {
        let b = bounds
        fill(2, 0, b.width - 4, b.height, 0x000000); fill(0, 2, b.width, b.height - 4, 0x000000)
        bevel(b.insetBy(dx: 2, dy: 2), face: 0xC6C6C6, light: 0xFFFFFF, dark: 0x555555, t: 3)

        if compact { return }
        let w = PixelText.draw(PixelText.fit(pet.save.name, 110, size: 15), x: 15, midY: 20, size: 15, bold: true), lv = pet.save.level
        // Experience toward the next level.
        let from = PetSave.xp(forLevel: lv), part = lv >= PetSave.topLevel ? 1 : Double(pet.save.xp - from) / Double(PetSave.xp(forLevel: lv + 1) - from)
        fill(14, 33, 292, 5, 0x2B3A22); fill(14, 33, (292 * part).rounded(), 5, 0x80E040); fill(14, 33, (292 * part).rounded(), 2, 0xB6FF7A)
        PixelText.draw("Lv.\(lv)", x: 15 + w + 8, midY: 20, size: 13, color: 0x2F7D1F, bold: true)
        let full = Int((pet.save.fullness / 20).rounded(.up))
        for i in 0..<5 { blit(i < full ? Sprite.boneFull : Sprite.boneEmpty, x: 208 + CGFloat(i) * 20, y: 10, scale: 2) }

        let o = sceneRect.insetBy(dx: -2, dy: -2)
        bevel(o, face: 0x373737, light: 0x373737, dark: 0xFFFFFF)

        let freeGB = Double(stats.diskFree) / 1e9
        row(3, battery.map { $0.health < 80 ? Sprite.batteryLow : Sprite.battery } ?? Sprite.battery, "電池", Double(battery?.health ?? 0) / 100,
            battery.map { "\($0.health)%・\($0.cycles) 次" } ?? "沒有電池", battery.map { $0.health < 80 ? 2 : $0.health < 85 ? 1 : 0 } ?? 0)
        row(0, Sprite.bolt, "CPU", stats.cpu, "\(Int((stats.cpu * 100).rounded()))%", stats.cpu > 0.85 ? 2 : stats.cpu > 0.6 ? 1 : 0)
        row(1, Sprite.ram, "記憶體", stats.mem, "\(gb(stats.memUsed).dropLast(3))/\(Int(stats.memTotal >> 30)) GB", stats.pressure >= 4 ? 2 : stats.pressure >= 2 ? 1 : 0)
        row(2, Sprite.chest, "硬碟", stats.disk, "剩 \(Int(freeGB)) GB", stats.disk > 0.93 ? 2 : stats.disk > 0.85 ? 1 : 0)

        fill(14, 314, 292, 24, 0x6B4F2C); fill(16, 316, 288, 20, 0xB08A55)
        for x in stride(from: 16.0, to: 300, by: 36) { fill(x, 325, 22, 1, 0x9A7646) }
        if stats.thermal >= 1, let h = hog {
            PixelText.draw(PixelText.fit("\(stats.thermal >= 2 ? "很燙" : "偏熱")！最吃效能：\(h.name)", 220), x: 22, midY: 326, color: 0x8A1A10)
            PixelText.draw("\(max(1, Int((h.cpu * 100 / Double(ProcessInfo.processInfo.activeProcessorCount)).rounded())))%", x: 298, midY: 326, align: .right, color: 0x8A1A10, bold: true)
        } else if let a = apps.first {
            PixelText.draw(PixelText.fit("最吃記憶體：\(a.name)", 206), x: 22, midY: 326, color: 0x2E1F0E)
            PixelText.draw(gb(a.bytes), x: 298, midY: 326, align: .right, color: 0x2E1F0E, bold: true)
        }
    }
    private func row(_ i: Int, _ icon: CGImage, _ label: String, _ v: Double, _ text: String, _ level: Int) {
        let mid = 233 + CGFloat(i) * 22
        blit(icon, x: 14, y: (mid - CGFloat(icon.height)).rounded(), scale: 2)
        PixelText.draw(label, x: 44, midY: mid)
        let r = NSRect(x: 92, y: mid - 8, width: 124, height: 16)
        bevel(r, face: 0x4A4A4A, light: 0x373737, dark: 0xFFFFFF)
        let c: UInt32 = [0x5DBB3A, 0xF2B52C, 0xE0483A][level], lit = min(10, max(v > 0.005 ? 1 : 0, Int((v * 10).rounded())))
        for k in 0..<lit {
            let x = r.minX + 2 + CGFloat(k) * 12
            fill(x, r.minY + 2, 11, 12, c); fill(x, r.minY + 2, 11, 3, shade(c, 1.3)); fill(x, r.maxY - 5, 11, 3, shade(c, 0.72))
        }
        PixelText.draw(text, x: 306, midY: mid, align: .right, color: level == 2 ? 0xA82418 : 0x3A3A3A)
    }
}
