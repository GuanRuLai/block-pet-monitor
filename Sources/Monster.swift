import AppKit
import SceneKit

/// The moving parts of one monster. Every design is original; the three stages share a silhouette and gain armour, glow and size.
final class Beast {
    /// `node` stands at the fighter's feet; `body` leans, jumps and falls inside it.
    let node = SCNNode(), body = SCNNode(), head = SCNNode()
    private(set) var arms: [SCNNode] = [], legs: [SCNNode] = [], flames: [SCNNode] = []
    private var cape: SCNNode?
    let mats = Materials(), foe: Foe, tier: Int
    /// The top of the head, for health bars and floating numbers.
    private(set) var height: CGFloat = 1
    private var t: CGFloat = .random(in: 0...6), step: CGFloat = 0, red = false, light: UInt32 = 0xFFFFFF

    init(_ foe: Foe, tier: Int) {
        self.foe = foe; self.tier = tier
        switch foe { case .shroom: shroom(); case .golem: golem(); case .wisp: wisp(); case .boss: boss() }
        let k: CGFloat = foe == .boss ? 1.12 : [0.82, 0.98, 1.16][tier]
        body.scale = SCNVector3(k, k, k); height *= k
        node.addChildNode(body)
    }

    // MARK: Pieces

    private func block(_ w: Int, _ h: Int, _ d: Int, _ c: UInt32, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ p: SCNNode, noise: Double = 0.1) -> SCNNode { mats.block(w, h, d, c, at: x, y, z, in: p, noise: noise) }
    /// Shines at night as brightly as by day.
    @discardableResult
    private func glow(_ w: Int, _ h: Int, _ d: Int, _ a: UInt32, _ b: UInt32, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ p: SCNNode) -> SCNNode {
        let n = SCNNode(geometry: SCNBox(width: CGFloat(w) * px, height: CGFloat(h) * px, length: CGFloat(d) * px, chamferRadius: 0))
        n.geometry!.materials = [mats.make(pixels(max(1, w), max(1, h)) { x, y in (x + y * 2) % 3 == 0 ? b : a }, tint: false)]
        n.position = SCNVector3(x * px, y * px, z * px); p.addChildNode(n)
        return n
    }
    private func limb(_ list: ReferenceWritableKeyPath<Beast, [SCNNode]>, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> SCNNode {
        let n = SCNNode(); n.position = SCNVector3(x * px, y * px, z * px); body.addChildNode(n); self[keyPath: list].append(n); return n
    }

    private func shroom() {
        let t = tier, cap: UInt32 = [0xC2496B, 0x6F9A35, 0x53387A][t], spot: UInt32 = [0xFFF3E0, 0xE9FF96, 0xA6FF6E][t], stem: UInt32 = [0xF0E2CA, 0xD9D0A2, 0x9A9378][t], ink: UInt32 = 0x2A1A22
        let w = 6 + t, h = 6 + t
        for k in [-1.0, 1.0] { let l = limb(\.legs, k * 2, 2, 0); _ = block(2, 2, 3, shade(stem, 0.8), 0, -1, 0.3, l) }
        let trunk = mats.box(w, h, w, seed: 51, noise: 0.06) { f, x, y in
            guard f == 0 else { return y == h - 1 ? shade(stem, 0.85) : stem }
            let m = min(x, w - 1 - x)
            if y == 1, m == 1 { return ink }                       // a frown
            if (y == 2 || y == 3) && m == (t == 0 ? 1 : 1) { return t == 2 ? 0xA6FF6E : ink }
            if y == 5, m >= 2 { return ink }
            return stem
        }
        trunk.position.y = (2 + CGFloat(h) / 2) * px; body.addChildNode(trunk)
        let top = CGFloat(2 + h), cw = 12 + 2 * t, ch = 3 + t
        head.position.y = top * px; body.addChildNode(head)
        let paint: (Int, Int, Int) -> UInt32 = { f, x, y in f == 5 ? shade(stem, 0.7) : [0, 1, 11, 12].contains((x + f * 3) % 9 + (y % 5) * 10) ? spot : cap }
        let a = mats.box(cw, ch, cw, seed: 52, noise: 0.08, paint), b = mats.box(cw - 4, 2 + t / 2, cw - 4, seed: 53, noise: 0.08, paint)
        a.position.y = (CGFloat(ch) / 2 - 0.5) * px; b.position.y = (CGFloat(ch) + 0.4) * px; head.addChildNode(a); head.addChildNode(b)
        height = (top + CGFloat(ch) + 2) * px
        guard t > 0 else { return }
        for k in [-1.0, 1.0] { let r = limb(\.arms, k * (CGFloat(w) / 2 + 1), top - 2, 0.5); _ = block(2, 5, 2, stem, 0, -2, 0, r)
            if k < 0 { _ = block(2, 7, 2, 0x6B4521, 0, -5, 3, r).eulerAngles.x = 1.2; _ = block(4, 4, 4, t == 2 ? 0x3B2A4E : 0x8A5C2E, 0, -4, 6.4, r) } }
        guard t == 2 else { return }
        for (x, z) in [(-5.0, 3.0), (4, 4), (0, -5), (5, -3)] { _ = block(1, 4, 1, 0x3F6B2A, x * 1.35, -2, z * 1.3, head) }   // swamp weed
        for (x, z, s) in [(-3.5, 1.0, 1.0), (3.2, -1, 0.0), (0, 3.2, 2)] { _ = block(1, 2, 1, stem, x, 8, z, head); glow(3, 2, 3, 0xA6FF6E, 0x6BD13A, x, 9.4 + s * 0.4, z, head) }
        height += 3 * px
    }

    private func golem() {
        let t = tier, rock: UInt32 = [0x92918B, 0x7C8276, 0x3C3437][t], crack: UInt32 = [0x6B6A66, 0x4F7A34, 0xFF7A1E][t], w = 9 + t * 2, h = 8 + t
        let paint: (Int, Int, Int) -> UInt32 = { f, x, y in (x * 5 + y * 3 + f * 7) % 11 == 0 || (x + y * 2 + f) % 13 == 0 ? crack : rock }
        for k in [-1.0, 1.0] { let l = limb(\.legs, k * (2.4 + CGFloat(t) * 0.5), 4, 0); let m = mats.box(4, 4, 4, seed: 54, noise: 0.12, paint); m.position.y = -2 * px; l.addChildNode(m) }
        let torso = mats.box(w, h, 6 + t, seed: 55, noise: 0.12, paint)
        torso.position.y = (4 + CGFloat(h) / 2) * px; body.addChildNode(torso)
        let top = CGFloat(4 + h)
        head.position = SCNVector3(0, (top + 1) * px, 1.5 * px); body.addChildNode(head)
        let skull = mats.box(6, 5, 5, seed: 56, noise: 0.1) { f, x, y in f == 0 && y == 1 ? shade(rock, 0.55) : f == 0 && y == 4 && x > 0 && x < 5 ? shade(rock, 0.45) : rock }
        skull.position.y = 1.5 * px; head.addChildNode(skull)
        let eye: UInt32 = [0xFFC23D, 0xC8FF5A, 0xFFE08A][t]
        for k in [-1.0, 1.0] { glow(1, 1, 1, eye, eye, k * 1.5, 1.6, 2.3, head) }
        for k in [-1.0, 1.0] {
            let a = limb(\.arms, k * (CGFloat(w) / 2 + 2), top - 1, 0)
            let m = mats.box(3 + t / 2, 8, 3 + t / 2, seed: 57, noise: 0.12, paint), f = mats.box(5, 4, 5, seed: 58, noise: 0.12, paint)
            m.position.y = -3.5 * px; f.position.y = -8.5 * px; a.addChildNode(m); a.addChildNode(f)
            if t == 1 { _ = block(5, 2, 5, 0x5F8F3A, 0, 1, 0, a, noise: 0.2) }
            if t == 2 { block(2, 5, 2, 0x2A2427, k * 0.8, 3, 0, a).eulerAngles.z = -k * 0.4; glow(3, 1, 1, 0xFF9A2E, 0xFFD35A, 0, -8, 2.6, a) }
        }
        if t == 2 { glow(3, 3, 1, 0xFF8A22, 0xFFE27A, 0, top - 4, CGFloat(6 + t) / 2, body); for x in [-3.0, 0, 3] { _ = block(2, 4, 2, 0x2A2427, x, top + 1, -2.6, body) } }
        height = (top + 6) * px
    }

    private func wisp() {
        let t = tier, (out, inn): (UInt32, UInt32) = [(0x3FA2FF, 0xD5F2FF), (0x2FD0B0, 0xE6FFF2), (0x9747FF, 0xF1D6FF)][t]
        let base = CGFloat(7 + t * 2)
        head.position.y = base * px; body.addChildNode(head)
        let core = SCNNode(geometry: SCNBox(width: 6 * px, height: 6 * px, length: 6 * px, chamferRadius: 0))
        let face = mats.make(pixels(6, 6) { x, y in (y == 2 || y == 3) && (x == 1 || x == 4) ? 0x10203A : y == 5 && (x == 2 || x == 3) ? 0x10203A : (x == 0 || x == 5) && y < 2 ? out : inn }, tint: false)
        let side = mats.make(pixels(6, 6) { x, y in y + (x % 2) < 3 ? out : inn }, tint: false)
        core.geometry!.materials = [face, side, side, side, side, side]; head.addChildNode(core)
        for (w, y, x, z) in [(4, 4.2, 0.0, 0.0), (2, 6.4, 0.4, 0), (2, 3.6, -2.6, 0.6), (2, 3.4, 2.6, -0.6)] { flames.append(glow(w, 3, w, out, shade(out, 1.25), x, y, z, head)) }
        height = (base + 9) * px
        if t == 1 {
            let iron: UInt32 = 0x3A3F48
            for x in [-4.0, 4] { for z in [-4.0, 4] { _ = block(1, 10, 1, iron, x, 1, z, head) } }
            _ = block(9, 1, 9, iron, 0, -4.4, 0, head); _ = block(9, 1, 9, iron, 0, 6.2, 0, head); _ = block(4, 2, 1, iron, 0, 7.8, 0, head)
        }
        if t == 2 {
            let cloth: UInt32 = 0x1F1832
            _ = block(8, 5, 6, cloth, 0, -5, 0, head); for (x, l) in [(-3.0, 4), (-1, 2), (1, 5), (3, 3)] { _ = block(2, l, 4, shade(cloth, 1.2), x, -7.4 - CGFloat(l) / 2, 0, head) }
            let mask = mats.box(8, 7, 1, seed: 59, noise: 0.04) { _, x, y in let m = min(x, 7 - x); return (y == 2 || y == 3) && (m == 1 || m == 2) ? 0xB86BFF : y == 6 && m % 2 == 0 ? 0x1F1832 : 0xEDE6D2 }
            mask.position = SCNVector3(0, 0.3 * px, 3.6 * px); head.addChildNode(mask)
            for k in [-1.0, 1.0] { block(1, 5, 1, 0xD8CDB2, k * 4, 5, 3, head).eulerAngles.z = -k * 0.5 }
        }
        if t > 0 { for k in [-1.0, 1.0] { let a = limb(\.arms, k * (t == 2 ? 8 : 6.5), base - 2, 2); if t == 2 { _ = block(3, 3, 2, 0xEDE6D2, 0, 0, 0, a); for x in [-1.0, 0, 1] { _ = block(1, 2, 1, 0xEDE6D2, x, -2.2, 0.5, a) } } else { glow(2, 2, 2, out, inn, 0, 0, 0, a) } } }
    }

    private func boss() {
        let skin: UInt32 = 0x35224F, plate: UInt32 = 0x1B1626, hot: UInt32 = 0xFF3D7F, pale: UInt32 = 0xFFC2D6, bone: UInt32 = 0xD9CDAF
        for k in [-1.0, 1.0] { let l = limb(\.legs, k * 3.4, 9, 0); _ = block(5, 6, 5, skin, 0, -3, 0, l); _ = block(6, 4, 7, plate, 0, -7, 0.6, l); for x in [-1.8, 0, 1.8] { _ = block(1, 1, 2, bone, x, -8.4, 4.6, l) } }
        let torso = mats.box(14, 12, 8, seed: 61, noise: 0.1) { f, x, y in
            let m = min(x, 13 - x)
            if f == 0, y > 6, y % 2 == 1, m >= 3 { return 0x24183A }
            return y < 4 || (f == 0 && m < 2) ? plate : skin
        }
        torso.position.y = 15 * px; body.addChildNode(torso)
        glow(4, 4, 1, hot, pale, 0, 16.5, 4.2, body); glow(2, 6, 1, hot, 0xB81E52, 0, 16.5, 4.1, body)
        for k in [-1.0, 1.0] {
            let a = limb(\.arms, k * 9.4, 20, 0)
            _ = block(7, 5, 8, plate, 0, 0.5, 0, a); block(2, 6, 2, bone, k * 2, 5, 0, a).eulerAngles.z = -k * 0.4; block(2, 4, 2, bone, k * 3.6, 2.6, -1, a).eulerAngles.z = -k * 0.9
            _ = block(4, 9, 4, skin, 0, -5.5, 0, a); _ = block(5, 5, 5, plate, 0, -11, 0.4, a)
            for x in [-1.6, 0, 1.6] { block(1, 4, 1, bone, x, -14.6, 2.4, a).eulerAngles.x = -0.4 }
        }
        head.position = SCNVector3(0, 21.5 * px, 2 * px); body.addChildNode(head)
        let skull = mats.box(9, 8, 8, seed: 62, noise: 0.08) { f, x, y in let m = min(x, 8 - x); return f == 0 && y == 2 && m < 4 ? plate : f == 4 || y == 0 ? plate : skin }
        skull.position.y = 3.5 * px; head.addChildNode(skull)
        for k in [-1.0, 1.0] {
            glow(2, 1, 1, pale, hot, k * 2.2, 4.4, 3.9, head); glow(1, 1, 1, hot, hot, k * 3.4, 5.2, 3.8, head)
            block(2, 4, 2, bone, k * 5.4, 6.4, 1, head).eulerAngles.z = -k * 1.1   // horns in three bends
            _ = block(2, 5, 2, bone, k * 7.6, 9, 1, head); block(1, 4, 1, bone, k * 7, 13, 1, head).eulerAngles.z = k * 0.4
        }
        for x in [-3.0, -1.5, 0, 1.5, 3] { glow(1, 1, 1, hot, hot, x, abs(x) == 1.5 ? 0.6 : 1.3, 3.8, head) }
        for x in [-2.5, 0, 2.5] { _ = block(1, x == 0 ? 4 : 3, 1, plate, x, 8.6, 1.5, head) }
        let c = SCNNode(); c.position = SCNVector3(0, 21 * px, -4.6 * px); body.addChildNode(c); cape = c
        for (x, l) in [(-5.0, 17), (-2.5, 19), (0, 18), (2.5, 20), (5, 16)] { _ = block(3, l, 1, 0x6A1236, x, -CGFloat(l) / 2, 0, c, noise: 0.14) }
        height = 35 * px
    }

    // MARK: Movement

    func setLight(_ c: UInt32) { light = c; if !red { mats.setTint(c) } }
    func pose(_ f: Fighter, _ dt: CGFloat) {
        t += dt
        if f.moving { step += dt * (foe == .boss ? 6 : 10) * max(0.5, f.speed) * (f.slow > 0 ? 0.5 : 1) }
        let hurt = f.sinceHurt < 0.13
        if hurt != red { red = hurt; mats.setTint(hurt ? 0xFF6A5E : light) }
        let blow = f.sinceAct < 0.42 ? sin(.pi * f.sinceAct / 0.42) : 0, dazed = f.stun > 0, s = f.moving ? sin(step) : 0
        let bob = foe == .wisp ? 0.12 + 0.07 * sin(t * 2.6) : abs(s) * (foe == .shroom ? 0.14 : 0.04)
        body.position = SCNVector3(f.sinceHurt < 0.2 ? 0.05 * sin(t * 70) : 0, bob + (foe == .shroom ? blow * 0.25 : 0), blow * (foe == .boss ? 0.3 : 0.34))
        body.eulerAngles = SCNVector3(blow * 0.28 - (dazed ? 0.1 : 0), 0, dazed ? 0.14 * sin(t * 6) : s * 0.05)
        for (i, l) in legs.enumerated() { l.eulerAngles.x = s * (i == 0 ? 0.6 : -0.6) }
        for (i, a) in arms.enumerated() {
            let k: CGFloat = i == 0 ? 1 : -1
            a.eulerAngles.x = -blow * (i == 0 || foe == .boss || foe == .golem ? 2.2 : 0.6) + s * -0.4 * k + 0.05 * sin(t * 1.9 + CGFloat(i))
            if foe == .wisp { a.position.y += 0.002 * sin(t * 3 + CGFloat(i) * 2) }
        }
        head.eulerAngles = SCNVector3(dazed ? 0.25 : 0, 0.1 * sin(t * 1.3), 0)
        for (i, l) in flames.enumerated() { let k = 1 + 0.22 * sin(t * (9 + CGFloat(i) * 2.3) + CGFloat(i)); l.scale = SCNVector3(1 / k, k, 1 / k) }
        cape?.eulerAngles.x = 0.1 + (f.moving ? 0.25 : 0) + 0.05 * sin(t * 2)
        node.position = SCNVector3(f.at.x, 0, f.at.y); node.eulerAngles.y = f.yaw
    }
    /// Topples over and fades; true when there is nothing left to see.
    func fall(_ age: CGFloat) -> Bool {
        if !red { red = true; mats.setTint(0xFF6A5E) }
        let u = min(1, age / 0.4)
        body.eulerAngles = SCNVector3(0, 0, u * u * 1.45); node.opacity = min(1, max(0, (0.9 - age) / 0.35))
        return age > 0.9
    }
}
