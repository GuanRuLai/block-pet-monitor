import AppKit
import SceneKit

/// Equipment, pets and what they can do, shown over the scene.
final class BagView: NSView {
    let save: PetSave
    var tab = 0 { didSet { model?.isHidden = tab != 0; needsDisplay = true } }
    var onGear: ((Gear) -> Void)?, onPet: ((Species) -> Void)?, onClose: (() -> Void)?
    /// The turning figure, which exists only while the bag is open.
    private(set) var model: ModelView?
    private(set) var showsPet = false
    let modelRect = NSRect(x: 8, y: 32, width: 74, height: 110)
    private var grab: NSPoint?, dragged = false
    private var hover: Int? { didSet { if hover != oldValue { needsDisplay = true } } }
    init(_ save: PetSave) {
        self.save = save
        super.init(frame: NSRect(x: 0, y: 0, width: 292, height: 176))
        wantsLayer = true; isHidden = true
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    static let tabs = ["裝備", "寵物", "技能"]
    func tabRect(_ i: Int) -> NSRect { NSRect(x: 13 + CGFloat(i) * 62, y: 5, width: 58, height: 22) }
    let closeRect = NSRect(x: 257, y: 5, width: 22, height: 22)
    func cell(_ i: Int) -> NSRect {
        switch tab {
        case 0: return NSRect(x: 88 + CGFloat(i % 5) * 40, y: 32 + CGFloat(i / 5) * 57, width: 38, height: 53)
        case 1: return NSRect(x: 13 + CGFloat(i) * 67, y: 32, width: 65, height: 110)
        default: return NSRect(x: 13 + CGFloat(i % 2) * 134, y: 32 + CGFloat(i / 2) * 38, width: 132, height: 36)
        }
    }
    func open() {
        isHidden = false; needsDisplay = true
        let m = ModelView(modelRect.insetBy(dx: 2, dy: 2)); model = m
        addSubview(m); m.isHidden = tab != 0; m.show(save, pet: showsPet)
    }
    func close() { isHidden = true; model?.removeFromSuperview(); model = nil; grab = nil }
    func refreshModel(show pet: Bool) { showsPet = pet; model?.show(save, pet: pet); needsDisplay = true }
    func tick(_ dt: CGFloat) { if tab == 0 { model?.tick(dt) } }
    private var count: Int { [Gear.all.count, Species.allCases.count, save.species.skills.count][tab] }
    private func index(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return (0..<count).first { cell($0).contains(p) } }
    override func mouseMoved(with e: NSEvent) { hover = index(e) }
    override func mouseExited(with e: NSEvent) { hover = nil }
    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if closeRect.contains(p) { onClose?(); return }
        for i in Self.tabs.indices where tabRect(i).contains(p) { tab = i; hover = nil; Sound.shared.play("click", 0.5); return }
        if tab == 0, modelRect.contains(p) { grab = p; dragged = false; return }
        guard let i = index(e) else { return }
        hover = i
        if tab == 0 { if Gear.all[i].level <= save.best { onGear?(Gear.all[i]) } else { Sound.shared.play("no", 0.4) } } else if tab == 1 { onPet?(Species.allCases[i]) }
        needsDisplay = true
    }
    /// Dragging turns the figure; a plain click swaps between the adventurer and the pet.
    override func mouseDragged(with e: NSEvent) {
        guard let g = grab else { return }
        let p = convert(e.locationInWindow, from: nil)
        if dragged || abs(p.x - g.x) > 3 { dragged = true; model?.turn((p.x - g.x) * 0.03); grab = p }
    }
    override func mouseUp(with e: NSEvent) {
        guard grab != nil else { return }
        grab = nil
        if !dragged { Sound.shared.play("click", 0.5); refreshModel(show: !showsPet) }
    }
    override func rightMouseDown(with e: NSEvent) { superview?.rightMouseDown(with: e) }

    override func draw(_ d: NSRect) {
        fill(0, 0, bounds.width, bounds.height, 0xC6C6C6)
        for (i, t) in Self.tabs.enumerated() {
            let r = tabRect(i), on = tab == i
            bevel(r, face: on ? 0xC6C6C6 : 0x9A9A9A, light: on ? 0x555555 : 0xFFFFFF, dark: on ? 0xFFFFFF : 0x555555)
            PixelText.draw(t, x: r.midX, midY: r.midY, align: .center, color: on ? 0x2F7D1F : 0x3A3A3A, bold: true)
        }
        bevel(closeRect, face: 0x9A9A9A, light: 0xFFFFFF, dark: 0x555555)
        blit(Sprite.cross, x: closeRect.midX - 6, y: closeRect.midY - 6.75, scale: 1.5)
        [drawGear, drawPets, drawSkills][tab]()
    }
    /// Two more ways to fight at every stage; what is still to come shows its level.
    private func drawSkills() {
        let s = save.species, lv = save.level
        for (i, k) in s.skills.enumerated() {
            let r = cell(i), open = k.level <= lv
            bevel(r, face: hover == i ? 0xA9B4C9 : open ? 0x8B8B8B : 0x747474, light: 0x373737, dark: 0xFFFFFF)
            PixelText.draw(k.name, x: r.minX + 8, midY: r.minY + 12, color: open ? 0xFFFFFF : 0xB8B8B8, shadow: 0x3F3F3F, bold: true)
            PixelText.draw(open ? k.passive ? "一直有效" : k.level == 1 ? "普通攻擊" : "每 \(Int(k.cooldown)) 秒" : "Lv.\(k.level) 學會", x: r.minX + 8, midY: r.minY + 26, size: 11, color: open ? 0xC8FFA8 : 0xFFD83D, shadow: 0x2C3A20)
        }
        let n = hover.map { s.skills[$0] } ?? s.skills.first { $0.level > lv }
        PixelText.draw(PixelText.fit(hover != nil ? "\(n!.name)：\(n!.text)" : n.map { "\(save.name)下一招：Lv.\($0.level) \($0.name)" } ?? "\(save.name)學會所有招式了！", 268, size: 12), x: 13, midY: 159, size: 12)
    }
    private func frame(_ r: NSRect, _ on: Bool, _ i: Int) {
        bevel(r, face: hover == i ? 0xA9B4C9 : 0x8B8B8B, light: 0x373737, dark: 0xFFFFFF)
        if on { color(0xFFD83D).setStroke(); let p = NSBezierPath(rect: r.insetBy(dx: 1.5, dy: 1.5)); p.lineWidth = 3; p.stroke() }
    }
    private func drawGear() {
        let best = save.best, worn = save.wearing
        bevel(modelRect, face: 0x2B2D36, light: 0x373737, dark: 0xFFFFFF)
        PixelText.draw(PixelText.fit(showsPet ? save.name : "冒險家", 70, size: 12), x: modelRect.midX, midY: 159, align: .center, size: 12, color: 0x2F7D1F, bold: true)
        for (i, g) in Gear.all.enumerated() {
            let r = cell(i), open = g.level <= best
            frame(r, worn.contains(g.id), i)
            let s: CGFloat = 2.5, x = (r.midX - CGFloat(g.icon.width) * s / 2).rounded(), y = (r.midY - CGFloat(g.icon.height) * s / 2).rounded()
            if open { blit(g.icon, x: x, y: y, scale: s) }
            else {
                blit(g.icon, x: x, y: y - 5, scale: s, alpha: 0.28)
                PixelText.draw("Lv.\(g.level)", x: r.midX, midY: r.maxY - 11, align: .center, size: 12, color: 0xFFFFFF, shadow: 0x3F3F3F, bold: true)
            }
        }
        var info = "點裝備可穿上或脫下"
        if let h = hover {
            let g = Gear.all[h], who = g.forPet ? "寵物" : "冒險家"
            info = g.level > best ? "\(g.name)（\(who)）・Lv.\(g.level) 解鎖" : "\(g.name)（\(who)）・\(g.perk)"
        } else if let n = Gear.all.first(where: { $0.level > best }) { info = "下一件：Lv.\(n.level) \(n.name)" }
        PixelText.draw(PixelText.fit(info, 198, size: 12), x: 88, midY: 159, size: 12)
    }
    private func drawPets() {
        for (i, s) in Species.allCases.enumerated() {
            let r = cell(i), lv = save.level(s)
            frame(r, s == save.species, i)
            blit(s.portrait, x: (r.midX - 22).rounded(), y: r.minY + 8, scale: 4)
            PixelText.draw(PixelText.fit(save.name(s), 56), x: r.midX, midY: r.minY + 64, align: .center, color: 0xFFFFFF, shadow: 0x3F3F3F, bold: true)
            PixelText.draw("Lv.\(lv)", x: r.midX, midY: r.minY + 81, align: .center, size: 12, color: 0xC8FFA8, shadow: 0x2C4A20)
            PixelText.draw(s.forms[Species.form(level: lv)], x: r.midX, midY: r.minY + 97, align: .center, size: 11, color: 0xFFFFFF, shadow: 0x3F3F3F)
        }
        guard let h = hover else {
            let l = save.level
            PixelText.draw(PixelText.fit("\(save.name)的\(save.species.denWord)：\(Den.name(l))" + (l < PetSave.topLevel ? "・Lv.\(l + 1) 變\(Den.name(l + 1))" : ""), 268, size: 12), x: 13, midY: 159, size: 12)
            return
        }
        let s = Species.allCases[h], f = Species.form(level: save.level(s))
        PixelText.draw(f == 2 ? "\(save.name(s))已經是完全體「\(s.forms[2])」" + (s.flies ? "，會飛！" : "") : "\(save.name(s)) Lv.\(Species.formLevels[f + 1]) 會進化成「\(s.forms[f + 1])」", x: 13, midY: 159, size: 12)
    }
}

/// The adventurer or the pet on a slow turntable, dressed in what is being worn.
final class ModelView: SCNView {
    private let table = SCNNode(), eye = SCNNode()
    private var player: Player?, body: Body?, angle: CGFloat = 0.5, still: CGFloat = 0
    init(_ r: NSRect) {
        super.init(frame: r, options: [SCNView.Option.preferLowPowerDevice.rawValue: true])
        scene = SCNScene(); scene!.background.contents = color(0x2B2D36)
        let c = SCNCamera(); c.usesOrthographicProjection = true; c.zNear = 0.1; c.zFar = 30; eye.camera = c
        scene!.rootNode.addChildNode(eye); scene!.rootNode.addChildNode(table)
        pointOfView = eye; antialiasingMode = .multisampling2X; preferredFramesPerSecond = 30
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }   // the bag handles the mouse

    func show(_ save: PetSave, pet: Bool) {
        table.childNodes.forEach { $0.removeFromParentNode() }
        player = nil; body = nil
        let holder = SCNNode()
        if pet {
            let b = Body(save.species, form: save.form, wearing: save.wearing)
            for (i, w) in b.wings.enumerated() { let k: CGFloat = i == 0 ? -1 : 1; w.eulerAngles = SCNVector3(0, k * 0.45, k * 0.25) }
            body = b; holder.addChildNode(b.torso)
        } else {
            let p = Player(); p.dress(save.wearing); p.node.isHidden = false; p.tick(0.001)
            player = p; holder.addChildNode(p.node)
            holder.eulerAngles.y = .pi   // it starts out facing away, off centre
            holder.position = SCNVector3(0, 0, p.at.y)
        }
        table.addChildNode(holder)
        // Fit whatever it is, horns and wings included, at every angle.
        var lo = SCNVector3(9, 9, 9), hi = SCNVector3(-9, -9, -9), points: [SCNVector3] = []
        table.eulerAngles.y = 0
        table.enumerateHierarchy { n, _ in
            guard n.geometry != nil else { return }
            let (a, b) = n.boundingBox
            for x in [a.x, b.x] { for y in [a.y, b.y] { for z in [a.z, b.z] {
                let q = n.convertPosition(SCNVector3(x, y, z), to: table)
                points.append(q)
                lo = SCNVector3(min(lo.x, q.x), min(lo.y, q.y), min(lo.z, q.z)); hi = SCNVector3(max(hi.x, q.x), max(hi.y, q.y), max(hi.z, q.z))
            } } }
        }
        let off = pet ? (lo.z + hi.z) / 2 : 0   // a long animal turns about its middle
        holder.position.z -= off
        let wide = points.map { hypot($0.x, $0.z - off) }.max()! * (pet ? 1 : 0.75),   // a sword tip may leave the frame
             tall = (hi.y - lo.y) / 2
        eye.camera!.orthographicScale = Double(max(tall, wide * bounds.height / bounds.width)) * 1.04
        let mid = (hi.y + lo.y) / 2
        eye.position = SCNVector3(0, mid + 1.3, 8); eye.eulerAngles.x = -atan2(1.3, 8)
        table.eulerAngles.y = angle
    }
    func turn(_ by: CGFloat) { angle += by; still = 2.5; table.eulerAngles.y = angle }
    func tick(_ dt: CGFloat) {
        still = max(0, still - dt)
        if still == 0 { angle += 0.8 * dt }
        table.eulerAngles.y = angle
        player?.tick(dt)
    }
    var facing: CGFloat { angle }
}
