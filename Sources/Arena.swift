import AppKit
import SceneKit

/// Health bars, floating numbers and the raid strip, as layers that only have to be moved. Never takes clicks.
final class HudView: NSView {
    private final class Bar { let root = CALayer(), fill = CALayer(), label = CALayer(); var text = "", wide: CGFloat = 34 }
    private var bars: [Int: Bar] = [:], floats: [(layer: CALayer, at: SCNVector3, age: CGFloat, big: Bool)] = []
    private let strip = CALayer(), stripText = CALayer(), stripNote = CALayer(), stripBack = CALayer(), stripFill = CALayer(), red = CALayer()
    private var stripKey = "", redT: CGFloat = 0
    var project: ((SCNVector3) -> CGPoint?)?
    init() {
        super.init(frame: .zero)
        wantsLayer = true; layer!.masksToBounds = true; isHidden = true
        for l in [red, strip] { layer!.addSublayer(l) }
        for l in [stripBack, stripFill, stripText, stripNote] { strip.addSublayer(l) }
        red.backgroundColor = color(0xD01818).cgColor; red.opacity = 0
        stripBack.backgroundColor = color(0x3A1010).cgColor; strip.isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); red.frame = bounds; strip.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 22) }

    private static var cache: [String: CGImage] = [:]
    /// Outlined, so it can be read over anything.
    static func text(_ s: String, _ size: CGFloat, _ c: UInt32) -> CGImage {
        let key = "\(s)|\(size)|\(c)"
        if let i = cache[key] { return i }
        if cache.count > 200 { cache.removeAll() }
        func cg(_ c: UInt32) -> CGImage { var r = CGRect.zero; return PixelText.image(s, size: size, color: c, bold: true).cgImage(forProposedRect: &r, context: nil, hints: nil)! }
        let a = cg(c), b = cg(0x1A1210), w = a.width + 4, h = a.height + 4
        let x = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for dx in [0, 2, 4] { for dy in [0, 2, 4] where dx != 2 || dy != 2 { x.draw(b, in: CGRect(x: dx, y: dy, width: a.width, height: a.height)) } }
        x.draw(a, in: CGRect(x: 2, y: 2, width: a.width, height: a.height))
        let i = x.makeImage()!
        cache[key] = i
        return i
    }
    private func put(_ l: CALayer, _ i: CGImage, _ p: CGPoint, _ scale: CGFloat = 1) {
        l.contents = i; l.contentsScale = 2
        l.bounds = CGRect(x: 0, y: 0, width: CGFloat(i.width) / 2 * scale, height: CGFloat(i.height) / 2 * scale); l.position = p
    }

    /// A bar over a monster's head; the boss gets a wide one along the top.
    func bar(_ id: Int, _ at: SCNVector3, _ part: CGFloat, _ label: String, wide: Bool) {
        let b = bars[id] ?? {
            let b = Bar()
            b.wide = wide ? 170 : 34
            b.root.backgroundColor = color(0x1A1210).cgColor; b.root.bounds = CGRect(x: 0, y: 0, width: b.wide + 2, height: wide ? 9 : 6)
            b.fill.anchorPoint = .zero; b.fill.position = CGPoint(x: 1, y: 1); b.fill.backgroundColor = color(wide ? 0xC2246A : 0xE0483A).cgColor
            put(b.label, Self.text(label, wide ? 12 : 10, wide ? 0xFFC2D6 : 0xFFFFFF), CGPoint(x: b.wide / 2 + 1, y: wide ? 17 : 12))
            b.root.addSublayer(b.fill); b.root.addSublayer(b.label); layer!.addSublayer(b.root); bars[id] = b
            return b
        }()
        b.fill.bounds = CGRect(x: 0, y: 0, width: max(0, b.wide * part), height: wide ? 7 : 4)
        if wide { b.root.position = CGPoint(x: bounds.midX - 12, y: bounds.maxY - 28); return }
        guard let p = project?(at) else { b.root.isHidden = true; return }
        b.root.isHidden = false; b.root.position = CGPoint(x: p.x.rounded(), y: min(bounds.maxY - 18, p.y).rounded())
    }
    func drop(_ id: Int) { bars[id]?.root.removeFromSuperlayer(); bars[id] = nil }

    func pop(_ s: String, _ at: SCNVector3, _ c: UInt32, size: CGFloat = 13, big: Bool = false) {
        if floats.count > 18 { floats.removeFirst().layer.removeFromSuperlayer() }
        let l = CALayer(); put(l, Self.text(s, size, c), .zero); l.opacity = 0
        layer!.addSublayer(l)
        floats.append((l, SCNVector3(at.x + .random(in: -0.12...0.12), at.y, at.z), 0, big))
    }
    /// The adventurer was hit.
    func ouch() { redT = 1 }

    /// What is coming, or how the pet is doing, along the bottom. `part` draws a bar behind the text.
    func setStrip(_ s: String?, note: String = "", part: CGFloat? = nil, tint: UInt32 = 0x58B83A) {
        guard let s else { strip.isHidden = true; stripKey = ""; return }
        strip.isHidden = false
        strip.backgroundColor = color(0x140C10, 0.78).cgColor
        let k = s + "|" + note
        if k != stripKey {
            stripKey = k
            let a = Self.text(s, 12, 0xFFFFFF), b = Self.text(note, 12, 0xFFD83D)
            put(stripText, a, CGPoint(x: 8 + CGFloat(a.width) / 4, y: 11)); put(stripNote, b, CGPoint(x: bounds.width - 8 - CGFloat(b.width) / 4, y: 11))
        }
        stripBack.isHidden = part == nil; stripFill.isHidden = part == nil
        if let part { stripBack.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 3); stripFill.frame = CGRect(x: 0, y: 0, width: bounds.width * max(0, min(1, part)), height: 3); stripFill.backgroundColor = color(tint).cgColor }
    }

    func tick(_ dt: CGFloat) {
        redT = max(0, redT - dt * 3); red.opacity = Float(0.42 * redT)
        for i in floats.indices.reversed() {
            floats[i].age += dt
            let f = floats[i]
            guard f.age < (f.big ? 1.3 : 0.85), let p = project?(SCNVector3(f.at.x, f.at.y + f.age * 0.55, f.at.z)) else { f.layer.removeFromSuperlayer(); floats.remove(at: i); continue }
            let half = f.layer.bounds.width / 2
            f.layer.position = CGPoint(x: min(bounds.maxX - half - 2, max(half + 2, p.x)), y: min(bounds.maxY - (bars.values.contains { $0.wide > 100 } ? 42 : 10), p.y))   // below the boss's bar
            let k: CGFloat = f.age < 0.1 ? 0.6 + 6 * f.age : max(1, 1.2 - (f.age - 0.1)); f.layer.transform = CATransform3DMakeScale(k, k, 1)
            f.layer.opacity = Float(min(1, ((f.big ? 1.3 : 0.85) - f.age) * 4))
        }
    }
    func clear() {
        for id in Array(bars.keys) { drop(id) }
        floats.forEach { $0.layer.removeFromSuperlayer() }; floats = []; redT = 0; red.opacity = 0; setStrip(nil)
    }
    var barCount: Int { bars.count }
}

/// Shows a battle: the monsters, what every attack looks like, and the numbers.
final class Arena {
    private final class Unit {
        let f: Fighter, beast: Beast?, twin: Body?, node: SCNNode, guardBox = SCNNode(); var dying: CGFloat = -1
        init(_ f: Fighter, _ b: Beast?, _ t: Body?) { self.f = f; beast = b; twin = t; node = b?.node ?? SCNNode(); if let t { node.addChildNode(t.torso) } }
    }
    let battle: Battle
    private let world: World, pet: Pet, hud: HudView, stage: SCNNode, root = SCNNode()
    private var units: [Int: Unit] = [:], bits: [(n: SCNNode, v: SCNVector3, life: CGFloat, fall: CGFloat)] = [], petGuard = SCNNode()
    private struct Timed { let n: SCNNode; var age: CGFloat; let life: CGFloat; let move: (SCNNode, CGFloat) -> Void }
    private var timed: [Timed] = [], later: [(CGFloat, () -> Void)] = []
    private var cubes: [UInt32: SCNGeometry] = [:], light: UInt32 = 0, t: CGFloat = 0
    var onPlayerHit: ((Fighter) -> Void)?

    init(_ b: Battle, world: World, pet: Pet, hud: HudView) {
        battle = b; self.world = world; self.pet = pet; self.hud = hud; stage = pet.stage
        stage.addChildNode(root)
        for n in [petGuard] { shell(n, 1.25); root.addChildNode(n) }
        for f in b.fighters where f !== b.pet { add(f) }   // joining a fight that is already going on
        hud.isHidden = false
    }
    func close() { root.removeFromParentNode(); for (id, _) in units { hud.drop(id) }; hud.clear(); hud.isHidden = true }

    private func shell(_ n: SCNNode, _ s: CGFloat) {
        let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = color(0x9FE8FF); m.transparency = 0.3; m.writesToDepthBuffer = false
        n.geometry = SCNBox(width: s, height: s, length: s, chamferRadius: 0); n.geometry!.materials = [m]; n.isHidden = true
    }
    private func add(_ f: Fighter) {
        guard units[f.id] == nil else { return }
        let u: Unit
        if let k = f.foe { u = Unit(f, Beast(k, tier: f.tier), nil) }
        else { let b = Body(f.species!, form: f.tier, wearing: []); b.mats.setTint(0x6A4AA0); u = Unit(f, nil, b); let s = pet.size * 0.92; u.node.scale = SCNVector3(s, s, s); u.node.opacity = 0.55 }
        u.beast?.setLight(world.light)
        shell(u.guardBox, f.foe == .boss ? 2.6 : 1.3); root.addChildNode(u.guardBox)
        root.addChildNode(u.node); units[f.id] = u
    }
    private func top(_ f: Fighter) -> CGFloat { f === battle.pet ? pet.root.position.y + 1.15 * pet.size : units[f.id]?.beast?.height ?? 1 }
    private func high(_ f: Fighter, _ k: CGFloat = 0.5) -> SCNVector3 { SCNVector3(f.at.x, f === battle.pet ? pet.altitude + 1.1 * pet.size * k : top(f) * k, f.at.y) }
    private func wide(_ p: SCNVector3) -> SCNVector3 { stage.convertPosition(p, to: nil) }

    /// The monster under a point in the scene view, with some room for error.
    func pick(_ p: CGPoint) -> Fighter? {
        var best: (Fighter, CGFloat)?
        for u in units.values where u.dying < 0 && u.beast != nil {
            guard let a = hud.project?(wide(SCNVector3(u.f.at.x, 0, u.f.at.y))), let b = hud.project?(wide(SCNVector3(u.f.at.x, top(u.f), u.f.at.y))) else { continue }
            let r = max(16, (b.y - a.y) * 0.62), d = hypot(p.x - (a.x + b.x) / 2, p.y - (a.y + b.y) / 2) / r
            if d < 1, d < best?.1 ?? 9 { best = (u.f, d) }
        }
        return best?.0
    }
    /// Where to aim something thrown at a fighter, in the stage's coordinates.
    func target(_ f: Fighter) -> SCNVector3 { high(f) }

    // MARK: Ingredients

    private func cube(_ c: UInt32) -> SCNGeometry {
        if let g = cubes[c] { return g }
        let g = SCNBox(width: 0.1, height: 0.1, length: 0.1, chamferRadius: 0), m = SCNMaterial()
        m.lightingModel = .constant; m.diffuse.contents = color(c); g.materials = [m]; cubes[c] = g
        return g
    }
    private func bit(_ c: UInt32, _ p: SCNVector3, _ v: SCNVector3, life: CGFloat, size: CGFloat = 1, fall: CGFloat = 5) {
        guard bits.count < 90 else { return }
        let n = SCNNode(geometry: cube(c)); n.position = p; n.scale = SCNVector3(size, size, size); root.addChildNode(n)
        bits.append((n, v, life, fall))
    }
    private func burst(_ p: SCNVector3, _ c: [UInt32], _ n: Int, speed: CGFloat = 1.6, up: CGFloat = 1.4, size: CGFloat = 1, life: CGFloat = 0.55, fall: CGFloat = 5) {
        for i in 0..<n { let a = CGFloat.random(in: 0...(2 * .pi)), s = speed * .random(in: 0.4...1)
            bit(c[i % c.count], p, SCNVector3(cos(a) * s, up * .random(in: 0.3...1.2), sin(a) * s), life: life * .random(in: 0.7...1.2), size: size * .random(in: 0.6...1.2), fall: fall) }
    }
    private func show(_ n: SCNNode, _ life: CGFloat, _ move: @escaping (SCNNode, CGFloat) -> Void) { root.addChildNode(n); move(n, 0); timed.append(Timed(n: n, age: 0, life: life, move: move)) }
    private func flat(_ img: CGImage, _ s: CGFloat) -> SCNNode {
        let n = SCNNode(geometry: SCNPlane(width: s, height: s)), m = SCNMaterial()
        m.lightingModel = .constant; m.diffuse.contents = img; m.diffuse.magnificationFilter = .nearest; m.diffuse.minificationFilter = .nearest
        m.isDoubleSided = true; m.writesToDepthBuffer = false; m.readsFromDepthBuffer = false
        n.geometry!.materials = [m]
        return n
    }
    /// A pixel ring spreading over the ground.
    private func ring(_ at: CGPoint, _ radius: CGFloat, _ c: UInt32, _ life: CGFloat = 0.5) {
        let n = flat(pixels(24, 24) { x, y in let d = hypot(Double(x) - 11.5, Double(y) - 11.5); return d > 9.4 && d < 11.9 ? c : d > 8 && d < 11.9 && (x + y) % 3 == 0 ? shade(c, 0.8) : nil }, 2)
        n.geometry!.materials[0].readsFromDepthBuffer = true
        n.eulerAngles.x = -.pi / 2; n.position = SCNVector3(at.x, 0.03, at.y)
        show(n, life) { n, u in let s = radius * (0.2 + 0.8 * u.squareRoot()); n.scale = SCNVector3(s, s, s); n.opacity = 1 - u * u }
    }
    /// Marks of teeth or claws, facing the viewer.
    private func mark(_ p: SCNVector3, _ img: CGImage, _ s: CGFloat) {
        let n = flat(img, s); n.constraints = [SCNBillboardConstraint()]; n.position = p; n.renderingOrder = 5
        show(n, 0.26) { n, u in let k = 0.7 + 0.5 * u; n.scale = SCNVector3(k, k, k); n.opacity = u < 0.5 ? 1 : 2 - 2 * u }
    }
    /// Spikes, roots or rocks pushing out of the ground around a spot.
    private func grow(_ at: CGPoint, _ radius: CGFloat, _ c: [UInt32], _ n: Int, tall: CGFloat) {
        for i in 0..<n {
            let a = CGFloat(i) * 2.4, r = radius * (CGFloat(i + 1) / CGFloat(n)).squareRoot(), h = tall * .random(in: 0.6...1.1), node = SCNNode(geometry: cube(c[i % c.count]))
            let lean = CGFloat.random(in: -0.3...0.3), x = at.x + cos(a) * r, z = at.y + sin(a) * r, wait = CGFloat(i) / CGFloat(n) * 0.25
            node.eulerAngles = SCNVector3(lean, a, lean)
            show(node, 0.95) { n, u in let k = max(0.01, min(1, (u - wait) * 7) * min(1, (1 - u) * 5)); n.scale = SCNVector3(1.5, h * 10 * k, 1.5); n.position = SCNVector3(x, h * k / 2, z) }
        }
    }
    private func column(_ p: SCNVector3, _ c: [UInt32], _ n: Int) { for i in 0..<n { bit(c[i % c.count], SCNVector3(p.x + .random(in: -0.4...0.4), p.y + .random(in: 0...0.4), p.z + .random(in: -0.3...0.3)), SCNVector3(0, .random(in: 0.7...1.5), 0), life: .random(in: 0.5...0.9), fall: 0) } }
    private func stream(_ a: SCNVector3, _ b: SCNVector3, _ c: [UInt32], _ n: Int) {
        for i in 0..<n { later.append((CGFloat(i) * 0.016, { [weak self] in
            let k: CGFloat = 1 / 0.34, w: CGFloat = 0.35
            self?.bit(c.randomElement()!, a, SCNVector3((b.x - a.x) * k + .random(in: -w...w) * 2, (b.y - a.y) * k + .random(in: -w...w), (b.z - a.z) * k + .random(in: -w...w) * 2), life: 0.38, size: .random(in: 1...2.2), fall: 0) })) }
    }
    private static func palette(_ f: Fx) -> [UInt32] {
        switch f {
        case .bite, .claw: return [0xFFFFFF, 0xFFE9C0]
        case .roar: return [0xFFF0A8, 0xFFD83D]
        case .vine: return [0x4F9A3A, 0x7CCB4B, 0x6B4521]
        case .shield: return [0x9FE8FF, 0xFFFFFF]
        case .heal: return [0x8CFF7A, 0xD6FFB0]
        case .fire, .meteor: return [0xFFE27A, 0xFF9A2E, 0xE8431E]
        case .wind: return [0xFFFFFF, 0xD8F0FF]
        case .ice: return [0xE4F8FF, 0x9ADCFF, 0x5FB8F0]
        case .quake, .rock: return [0x9B7653, 0x7E7E7E, 0x5A4632]
        case .shadow: return [0x2E2148, 0x7A4FB0, 0xB45CFF]
        case .poison: return [0xA6FF6E, 0x6F9A35, 0xC27BE0]
        case .soul: return [0xD5F2FF, 0x3FA2FF, 0x9747FF]
        case .dark: return [0xFF3D7F, 0x6A1236, 0x1B1626]
        }
    }
    private static let clawMark = Sprite.make(["W..W..W...", "WW.WW.WW..", ".W..W..W..", ".WW.WW.WW.", "..W..W..W.", "..WW.WW.WW", "...W..W..W"], outline: 0xE0403A)
    private static let biteMark = Sprite.make(["W.W.W.W.W", "WWWWWWWWW", ".W.W.W.W.", ".........", ".W.W.W.W.", "WWWWWWWWW", "W.W.W.W.W"], outline: 0xE0403A)

    // MARK: Events

    private func used(_ f: Fighter, _ s: Skill, _ to: CGPoint) {
        let c = Self.palette(s.fx), here = high(f, 0.6), there = SCNVector3(to.x, 0.5, to.y), isPet = f === battle.pet, basic = f.skills.first?.id == s.id
        if !basic, isPet || f.foe == .boss { hud.pop(s.name + "！", wide(SCNVector3(f.at.x, top(f) + 0.4, f.at.y)), isPet ? 0xFFE27A : 0xFF9ABF, size: 14, big: true) }
        let loud: Float = isPet ? 0.55 : 0.4
        switch s.fx {
        case .bite: later.append((0.14, { [weak self] in self?.mark(there, Self.biteMark, 0.55) })); Sound.shared.play("swing", loud * 0.6)
        case .claw: later.append((0.14, { [weak self] in self?.mark(there, Self.clawMark, isPet && self?.pet.kind == .bear ? 0.8 : 0.6) })); Sound.shared.play("swing", loud * 0.6)
            if s.drain > 0 { later.append((0.2, { [weak self] in self?.stream(there, here, [0xFF5A7A, 0xC2246A], 10) })) }
        case .roar: for i in 0..<3 { later.append((CGFloat(i) * 0.12, { [weak self] in self?.ring(f.at, s.area, c[0]) })) }
            if isPet { pet.voice(0.9) } else { Sound.shared.play("boss", 0.8); world.shake = 1 }
        case .vine: grow(to, max(0.5, s.area * 0.9), c, s.level == 10 ? 26 : 12, tall: s.level == 10 ? 1.3 : 0.8); Sound.shared.play("vine", loud)
            if s.level == 10 { world.shake = 0.8; burst(here, c, 20, speed: 3, up: 2.4) }
        case .shield: column(SCNVector3(f.at.x, 0.1, f.at.y), c, 10); Sound.shared.play("shield", loud)
        case .heal: column(SCNVector3(f.at.x, 0.1, f.at.y), c, 16); Sound.shared.play("mend", loud)
        case .fire:
            if s.burn > 0 { stream(here, there, c, 34); Sound.shared.play("fire", loud) }
            else if s.dash { later.append((0.14, { [weak self] in self?.burst(there, c, 18, speed: 2.6, up: 2); self?.ring(to, 0.9, c[1]) })); Sound.shared.play("fire", loud) }
            else { Sound.shared.play("fire", loud * 0.6) }
        case .wind:
            if s.push > 0 { for i in 0..<2 { later.append((CGFloat(i) * 0.14, { [weak self] in self?.ring(f.at, s.area, 0xFFFFFF) })) }; burst(SCNVector3(f.at.x, 0.3, f.at.y), c, 18, speed: 4.5, up: 0.5, life: 0.4, fall: 0) }
            else { column(SCNVector3(f.at.x, 0.1, f.at.y), c, 14) }
            Sound.shared.play("flap", 0.7)
        case .meteor:
            for i in 0..<9 { later.append((CGFloat(i) * 0.06, { [weak self] in
                guard let self else { return }
                let x = to.x + .random(in: -1.9...1.9), z = to.y + .random(in: -0.8...0.9), n = SCNNode(geometry: self.cube(c[i % 2 + 1])), r = CGFloat.random(in: 2.2...3.6)
                self.show(n, 0.34) { n, u in n.scale = SCNVector3(r, r, r); n.position = SCNVector3(x + (1 - u) * 1.2, 0.1 + (1 - u) * 3.6, z); n.eulerAngles = SCNVector3(u * 5, u * 4, 0) }
                self.later.append((0.32, { [weak self] in self?.burst(SCNVector3(x, 0.15, z), c, 7, speed: 2, up: 1.8); self?.ring(CGPoint(x: x, y: z), 0.6, c[1], 0.35); self?.world.shake = 0.7 }))
            })) }
            Sound.shared.play("fire", loud); later.append((0.35, { Sound.shared.play("boom", 0.6) }))
        case .ice:
            if s.reflect > 0 { column(SCNVector3(f.at.x, 0.1, f.at.y), c, 12); Sound.shared.play("shield", loud) }
            else if s.range > 0 { stream(here, there, c, 30); later.append((0.3, { [weak self] in self?.grow(to, 0.8, c, 7, tall: 0.5) })); Sound.shared.play("ice", loud) }
            else { grow(to, 2.4, c, 24, tall: 1); for _ in 0..<40 { bit(c.randomElement()!, SCNVector3(.random(in: -2.6...2.6), .random(in: 1.4...2.8), .random(in: -1.4...1.2)), SCNVector3(-1.6, -1.8, 0.3), life: .random(in: 0.6...1.2), size: 0.7, fall: 0) }; Sound.shared.play("ice", loud); world.shake = 0.6 }
        case .quake: later.append((0.1, { [weak self] in self?.ring(f.at, s.area, 0xC9A77A); self?.burst(SCNVector3(f.at.x, 0.1, f.at.y), c, 18, speed: 2.4, up: 2.2); self?.world.shake = 0.8 })); Sound.shared.play("boom", loud)
        case .shadow: burst(here, c, 14, speed: 1.2, up: 0.8, size: 1.4, fall: 0); if s.dash { later.append((0.1, { [weak self] in self?.mark(there, Self.clawMark, 0.85); self?.burst(there, c, 10, speed: 1.4, up: 0.8, size: 1.4, fall: 0) })) }; Sound.shared.play("dark", loud)
        case .poison: stream(here, there, c, s.range > 0 ? 14 : 0); later.append((0.18, { [weak self] in self?.burst(SCNVector3(to.x, 0.4, to.y), c, 16, speed: 1.6, up: 0.7, size: 1.7, life: 0.9, fall: 0) })); Sound.shared.play("poison", loud)
        case .rock: later.append((0.15, { [weak self] in self?.burst(there, c, 7) })); Sound.shared.play("swing", loud * 0.7)
        case .soul: if s.drain > 0 { stream(there, here, c, 16) }; Sound.shared.play("soul", loud)
        case .dark:
            if s.summon > 0 { column(SCNVector3(f.at.x, 0.1, f.at.y), c, 16); Sound.shared.play("boss", 0.6) }
            else if isPet { for i in 0..<4 { later.append((0.16 + CGFloat(i) * 0.16, { [weak self] in guard let self else { return }; for e in self.battle.foes { self.mark(self.high(e), Self.clawMark, 0.9) }; self.burst(here, c + Self.palette(.shadow), 8, speed: 3.4, up: 1.2, fall: 0); Sound.shared.play("swing", 0.5) })) }; Sound.shared.play("dark", loud) }
            else if s.area > 1 { grow(to, s.area, c, 16, tall: 1.1); ring(to, s.area, c[0]); world.shake = 0.8; Sound.shared.play("boom", 0.5); Sound.shared.play("dark", loud) }
            else { later.append((0.14, { [weak self] in self?.mark(there, Self.clawMark, 1.1) })); Sound.shared.play("swing", 0.5) }
        }
        if !isPet, let k = f.foe, k != .boss, !basic { Sound.shared.play(k.rawValue, 0.45) }
    }
    /// Something thrown or spat, arriving after `time`.
    func shoot(_ a: SCNVector3, _ b: SCNVector3, _ time: CGFloat, _ c: [UInt32], arc: CGFloat = 0.15, node given: SCNNode? = nil) {
        let n = given ?? SCNNode(geometry: cube(c[0])), size = n.scale.x * (given == nil ? 2 : 1)
        show(n, time) { [weak self] n, u in
            n.position = SCNVector3(a.x + (b.x - a.x) * u, a.y + (b.y - a.y) * u + arc * 4 * u * (1 - u), a.z + (b.z - a.z) * u)
            n.scale = SCNVector3(size, size, size); n.eulerAngles = SCNVector3(u * 9, u * 7, 0)
            if given == nil { self?.bit(c.randomElement()!, n.position, SCNVector3(.random(in: -0.3...0.3), .random(in: -0.1...0.4), 0), life: 0.25, size: 0.9, fall: 0) }
        }
    }
    private func handle(_ e: Battle.Event) {
        switch e {
        case .used(let f, let s, let p): used(f, s, p)
        case .shot(let f, let p, let s, let time):
            let toPlayer = battle.player.map { hypot($0.x - p.x, $0.y - p.y) < 0.1 } ?? false, mouth = high(f, 0.6)
            shoot(mouth, SCNVector3(p.x, toPlayer ? 1.1 : f.mine ? 0.5 : pet.altitude + 0.5, p.y), time, Self.palette(s.fx))
        case .hit(let f, let n, let crit):
            let mine = f === battle.pet
            if !f.isClone { hud.pop("\(n)" + (crit ? "！" : ""), wide(SCNVector3(f.at.x, top(f) * 0.8, f.at.y)), mine ? 0xFF7A6A : crit ? 0xFFD83D : 0xFFFFFF, size: crit ? 17 : 13) }
            burst(high(f), mine ? [0xFF6A5E, 0xFFFFFF] : [0xFFFFFF, 0xFFE27A], crit ? 8 : 4, life: 0.35)
            Sound.shared.play(crit ? "crit" : "hit", mine ? 0.5 : 0.42)
        case .missed(let f): hud.pop("閃開", wide(SCNVector3(f.at.x, top(f) * 0.6, f.at.y)), 0xC9D4E8, size: 12)
        case .blocked(let f): hud.pop("擋下", wide(SCNVector3(f.at.x, top(f) * 0.6, f.at.y)), 0x9FE8FF, size: 12); Sound.shared.play("tap", 0.3)
        case .healed(let f, let n): hud.pop("+\(n)", wide(SCNVector3(f.at.x, top(f) * 0.75, f.at.y)), 0x8CFF7A, size: 14); if f === battle.pet { column(SCNVector3(f.at.x, pet.altitude + 0.1, f.at.y), Self.palette(.heal), 6) }
        case .died(let f):
            if let u = units[f.id] { u.dying = 0; hud.drop(f.id); burst(high(f), f.foe == .boss ? Self.palette(.dark) : f.foe == .wisp ? Self.palette(.soul) : f.foe == .golem ? Self.palette(.quake) : Self.palette(.poison), f.foe == .boss ? 40 : 14, speed: f.foe == .boss ? 4 : 2, up: 2.4, size: 1.3, life: 0.8); Sound.shared.play(f.foe?.rawValue ?? "pop", 0.6); if f.foe == .boss { world.shake = 1.4; Sound.shared.play("boom", 0.8) } }
        case .joined(let f): add(f); if f.isClone || (battle.time > 1 && f.foe != nil) { burst(SCNVector3(max(-2.4, min(2.4, f.at.x)), 0.4, f.at.y), Self.palette(f.isClone ? .shadow : .dark), 12, speed: 1.4, up: 1.2, size: 1.3, fall: 0) }
        case .gone(let f): if let u = units.removeValue(forKey: f.id) { burst(high(f), Self.palette(.shadow), 10, speed: 1, up: 0.8, size: 1.3, fall: 0); u.node.removeFromParentNode(); u.guardBox.removeFromParentNode(); hud.drop(f.id) }
        case .playerHit(let f): onPlayerHit?(f)
        }
    }

    // MARK: Every frame

    func tick(_ dt: CGFloat) {
        t += dt
        let news = battle.events; battle.events = []
        for e in news { handle(e) }
        for i in later.indices { later[i].0 -= dt }
        let due = later.filter { $0.0 <= 0 }; later.removeAll { $0.0 <= 0 }
        for d in due { d.1() }
        if world.light != light { light = world.light; for u in units.values { u.beast?.setLight(light) } }
        for (id, u) in units {
            let f = u.f
            if u.dying >= 0 { u.dying += dt; if u.beast?.fall(u.dying) ?? true { u.node.removeFromParentNode(); u.guardBox.removeFromParentNode(); units[id] = nil }; u.guardBox.isHidden = true; continue }
            if let b = u.beast {
                b.pose(f, dt)
                hud.bar(id, wide(SCNVector3(f.at.x, b.height + 0.16, f.at.y)), f.hp / f.maxHP, f.foe == .boss ? "\(f.name) Lv.\(f.level)" : "Lv.\(f.level)", wide: f.foe == .boss)
            } else if let b = u.twin {
                let blow = f.sinceAct < 0.34 ? sin(.pi * f.sinceAct / 0.34) : 0, s = f.moving ? sin(t * 14) * 0.7 : 0
                u.node.position = SCNVector3(f.at.x + sin(f.yaw) * blow * 0.25, blow * 0.15, f.at.y + cos(f.yaw) * blow * 0.25); u.node.eulerAngles.y = f.yaw
                for (i, l) in b.legs.enumerated() { l.eulerAngles.x = i == 0 || i == 3 ? s : -s }
            }
            if f.stun > 0, Int(t * 6) != Int((t - dt) * 6) { bit(0xFFE27A, SCNVector3(f.at.x + 0.3 * cos(t * 7), top(f) + 0.05, f.at.y + 0.3 * sin(t * 7)), SCNVector3(0, 0.1, 0), life: 0.35, fall: 0) }
            status(f, dt); cover(u.guardBox, f, SCNVector3(f.at.x, top(f) * 0.5, f.at.y))
        }
        status(battle.pet, dt); cover(petGuard, battle.pet, SCNVector3(pet.root.position.x, pet.root.position.y + 0.55 * pet.size, pet.root.position.z)); petGuard.scale = SCNVector3(pet.size, pet.size, pet.size)
        for i in bits.indices.reversed() {
            bits[i].life -= dt; bits[i].v.y -= bits[i].fall * dt
            let b = bits[i]
            b.n.position = SCNVector3(b.n.position.x + b.v.x * dt, max(0.04, b.n.position.y + b.v.y * dt), b.n.position.z + b.v.z * dt)
            b.n.eulerAngles = SCNVector3(b.life * 6, b.life * 8, 0)
            if b.life < 0.2 { let k = max(0.01, b.n.scale.x * 0.82); b.n.scale = SCNVector3(k, k, k) }
            if b.life <= 0 { b.n.removeFromParentNode(); bits.remove(at: i) }
        }
        for i in timed.indices.reversed() {
            timed[i].age += dt
            let x = timed[i]
            if x.age >= x.life { x.n.removeFromParentNode(); timed.remove(at: i) } else { x.move(x.n, x.age / x.life) }
        }
        hud.tick(dt)
    }
    /// Burning, slowed and frozen fighters show it.
    private func status(_ f: Fighter, _ dt: CGFloat) {
        guard f.alive, Int(t * 8) != Int((t - dt) * 8) else { return }
        let p = SCNVector3(f.at.x + .random(in: -0.25...0.25), top(f) * .random(in: 0.2...0.8), f.at.y + .random(in: -0.1...0.3))
        if f.burnT > 0 { bit((f.mine ? [0xA6FF6E, 0x6F9A35] : battle.pet.species == .dog ? [0x4F9A3A, 0x7CCB4B] : battle.pet.species == .bear ? [0xE4F8FF, 0x9ADCFF] : [0xFF9A2E, 0xFFE27A]).randomElement()!, p, SCNVector3(0, 0.6, 0), life: 0.4, fall: 0) }
        if f.slow > 0 { bit(0x9ADCFF, p, SCNVector3(0, -0.2, 0), life: 0.4, size: 0.7, fall: 0) }
    }
    private func cover(_ n: SCNNode, _ f: Fighter, _ p: SCNVector3) {
        let on = f.alive && battle.outcome == nil && (f.shield > 0 || f.reflect > 0)
        n.isHidden = !on
        if on { n.position = p; n.eulerAngles.y = t * 0.8; n.geometry!.materials[0].transparency = 0.22 + 0.08 * sin(t * 6) }
    }
    /// The monsters have won and go their way, in a puff of smoke.
    func scatter() {
        later.append((1.1, { [weak self] in guard let self else { return }
            for (id, u) in self.units where u.dying < 0 { self.burst(self.high(u.f), Self.palette(.dark), 14, speed: 1.6, up: 1.2, size: 1.5, fall: 0); u.node.removeFromParentNode(); u.guardBox.removeFromParentNode(); self.hud.drop(id); self.units[id] = nil } }))
    }
    var showing: Int { units.values.filter { $0.dying < 0 && $0.beast != nil }.count }
}
