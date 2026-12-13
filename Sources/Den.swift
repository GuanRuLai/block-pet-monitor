import AppKit
import SceneKit

/// Where the pet sleeps. It grows with the level of the pet that lives in it, and shrinks again when that pet dies.
final class Den {
    let node = SCNNode()
    private var mats = Materials(), light: UInt32 = 0xFFFFFF
    func setLight(_ c: UInt32) { light = c; mats.setTint(c) }
    private var house = SCNNode(), spinner: SCNNode?, pop: CGFloat = -1, fell = false
    private var bits: [(n: SCNNode, v: SCNVector3, life: CGFloat)] = [], t: CGFloat = 0, front: CGFloat = 6
    private(set) var species: Species?, level = 0
    static let spot = CGPoint(x: 1.5, y: -1.8), turned: CGFloat = -0.22
    static let names = ["破紙箱", "毛毯紙箱", "木板小屋", "插旗木屋", "提燈木屋", "石磚小堡", "塔樓石堡", "晶石堡壘", "黃金城堡", "魔獸宮殿"]
    static func name(_ level: Int) -> String { names[max(1, min(names.count, level)) - 1] }

    init() {
        node.position = SCNVector3(Self.spot.x, 0, Self.spot.y); node.eulerAngles.y = Self.turned
        node.addChildNode(house)
    }
    /// The doorway, where the pet lies half inside, in world coordinates.
    var bed: CGPoint { let d = (front + 3) * px; return CGPoint(x: Self.spot.x + sin(Self.turned) * d, y: Self.spot.y + cos(Self.turned) * d) }
    /// Keeps wandering pets, and monsters, out of the walls.
    static func clear(_ p: CGPoint) -> CGPoint { p.x > 0.35 ? CGPoint(x: p.x, y: max(-0.45, p.y)) : p }

    /// Returns true if the same pet now lives in a better den than before.
    @discardableResult
    func show(_ s: Species, _ l: Int, animated: Bool) -> Bool {
        guard s != species || l != level else { return false }
        let same = s == species, better = same && l > level
        fell = same && l < level; species = s; level = l
        house.removeFromParentNode(); spinner?.removeFromParentNode(); spinner = nil
        mats = Materials(); mats.setTint(light)
        let h = SCNNode(); build(h, s, l)
        house = h.flattenedClone(); node.addChildNode(house)
        if animated {
            pop = 0
            for i in 0..<(fell ? 30 : 16) {
                let c: UInt32 = fell ? [0x8B8B8B, 0xB08A55, 0x6B6B6B][i % 3] : [0xFFFFFF, 0xE8E0D0, 0xFFD83D][i % 3], n = SCNNode(geometry: SCNBox(width: 0.1, height: 0.1, length: 0.1, chamferRadius: 0))
                n.geometry!.materials = [mats.make(pixels(1, 1) { _, _ in c }, tint: false)]
                n.position = SCNVector3(.random(in: -0.7...0.7), .random(in: 0.1...(fell ? 1.4 : 0.6)), .random(in: 0.1...0.6)); node.addChildNode(n)
                bits.append((n, SCNVector3(.random(in: -1...1), .random(in: 0.4...1.8), .random(in: 0...0.8)), .random(in: 0.5...1)))
            }
        }
        return better
    }
    func tick(_ dt: CGFloat) {
        t += dt
        if let s = spinner { s.eulerAngles.y = t * 1.2; s.position.y = (CGFloat(38) + 1.2 * sin(t * 2)) * px }
        if pop >= 0 {
            pop += dt
            let u = min(1, pop / 0.45), k = fell ? 1 : 1 + 0.16 * sin(u * .pi) * (1 - u) * 3
            house.scale = SCNVector3(2 - k, max(0.2, k * min(1, 0.4 + u * 1.5)), 2 - k)
            if u >= 1 { pop = -1; house.scale = SCNVector3(1, 1, 1) }
        }
        for i in bits.indices.reversed() {
            bits[i].life -= dt; bits[i].v.y -= 3.5 * dt
            let b = bits[i]
            b.n.position = SCNVector3(b.n.position.x + b.v.x * dt, max(0.04, b.n.position.y + b.v.y * dt), b.n.position.z + b.v.z * dt)
            b.n.opacity = min(1, b.life * 3)
            if b.life <= 0 { b.n.removeFromParentNode(); bits.remove(at: i) }
        }
    }

    // MARK: Building

    private func build(_ h: SCNNode, _ s: Species, _ l: Int) {
        let theme: UInt32 = [0x5FA03A, 0x8A55C8, 0xC8402C, 0x4F9FDA][s.index], gold: UInt32 = 0xF6C945
        func put(_ w: Int, _ hh: Int, _ d: Int, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, seed: UInt64 = 7, noise: Double = 0.08, _ p: (Int, Int, Int) -> UInt32) {
            let n = mats.box(w, hh, d, seed: seed, noise: noise, p); n.position = SCNVector3(x * px, y * px, z * px); h.addChildNode(n)
        }
        @discardableResult func one(_ w: Int, _ hh: Int, _ d: Int, _ c: UInt32, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> SCNNode { mats.block(w, hh, d, c, at: x, y, z, in: h) }
        func glow(_ w: Int, _ hh: Int, _ d: Int, _ c: UInt32, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) {
            let n = SCNNode(geometry: SCNBox(width: CGFloat(w) * px, height: CGFloat(hh) * px, length: CGFloat(d) * px, chamferRadius: 0))
            n.geometry!.materials = [mats.make(pixels(w, hh) { x, y in shade(c, (x + y) % 3 == 0 ? 1.2 : 1) }, tint: false)]; n.position = SCNVector3(x * px, y * px, z * px); h.addChildNode(n)
        }
        func sign(_ y: CGFloat, _ z: CGFloat, _ size: CGFloat) {
            let n = SCNNode(geometry: SCNPlane(width: size * px, height: size * px)), m = mats.make(Sprite.foods[s.index]); n.geometry!.materials = [m]
            n.position = SCNVector3(0, y * px, z * px); h.addChildNode(n)
        }
        func cushion(_ w: Int, _ d: Int, _ z: CGFloat) { put(w, 1, d, 0, 0.6, z) { f, x, y in f == 4 && (x == 0 || y == 0 || x == w - 1 || y == d - 1) ? 0xFFF0D9 : theme } }

        /// The dark inside, so the doorway reads as a way in.
        func hollow(_ w: Int, _ hh: Int, _ c: UInt32, back: CGFloat, to z: CGFloat) { let d = Int(z - back); put(w, hh, d, 0, 0.8 + CGFloat(hh) / 2, back + CGFloat(d) / 2, noise: 0.05) { _, x, y in shade(c, x == 0 || x == w - 1 || y == 0 ? 0.75 : 1) } }

        if l <= 2 {   // a cardboard box lying on its side
            front = 6; hollow(15, 11, 0x5A3F20, back: -6, to: 1)
            let card: (Int, Int, Int) -> UInt32 = { f, x, y in y == 5 && f < 4 ? 0xDCC79A : (x * 3 + y) % 17 == 0 ? 0xA3773F : 0xBE9159 }
            for k in [-1.0, 1.0] { put(1, 12, 13, k * 8, 6, 0, card) }
            put(17, 12, 1, 0, 6, -6.4, card); put(17, 1, 13, 0, 12.4, 0, card); put(15, 1, 12, 0, 0.3, 0) { _, _, _ in 0x8F6A3C }
            let lid = mats.box(17, 1, 5, seed: 9, card); lid.position = SCNVector3(0, 13.4 * px, 8.4 * px); lid.eulerAngles = SCNVector3(l == 1 ? -0.7 : -0.35, 0, l == 1 ? 0.1 : 0); h.addChildNode(lid)
            for k in [-1.0, 1.0] { let f = mats.box(1, 11, 5, seed: 9, card); f.position = SCNVector3(k * 9.6 * px, 5.8 * px, 8 * px); f.eulerAngles.y = k * 0.6; h.addChildNode(f) }
            if l == 2 {
                cushion(14, 13, 3)
                put(11, 1, 14, -1, 13.2, 0) { _, x, y in (x + y) % 4 < 2 ? theme : shade(theme, 1.3) }; put(11, 5, 1, -1, 11, -7.2) { _, x, y in (x + y) % 4 < 2 ? theme : shade(theme, 1.3) }
                for k in [-1.0, 1.0] { one(1, 5, 14, shade(theme, 0.9), -1 + k * 6, 11.4, 0).eulerAngles.z = k * 0.12 }
            }
        } else if l <= 5 {   // a wooden hut
            front = 8; hollow(18, 10, 0x2E1D10, back: -6, to: 4)
            let plank: (Int, Int, Int) -> UInt32 = { _, x, y in y % 4 == 3 ? 0x8A6335 : (x + y / 4 * 5) % 13 == 0 ? 0x9C7240 : 0xC09258 }
            for k in [-1.0, 1.0] { put(2, 14, 15, k * 10, 7, 0, plank); put(3, 14, 2, k * 8.4, 7, 7, plank) }
            put(20, 14, 2, 0, 7, -7, plank); put(20, 4, 2, 0, 12.6, 7.1, plank); put(18, 1, 13, 0, 0.3, 0) { _, _, _ in 0x5A3D22 }
            for i in 0..<6 { let w = 26 - i * 4; put(w, 2, 19, 0, 15 + CGFloat(i) * 2, 0.4, noise: 0.12) { f, x, y in f == 0 || f == 2 ? (x < 2 || x >= w - 2 ? theme : 0xC09258) : (x + y) % 5 == 0 ? shade(theme, 0.85) : theme } }
            cushion(13, 14, 3); sign(19, 10.1, 7)
            if l >= 4 {
                one(1, 12, 1, 0x6B4521, 0, 31, -5); put(9, 5, 1, 5, 34, -5) { _, x, y in x > 6 && y == 2 ? shade(theme, 0.7) : x < 2 ? gold : theme }
                put(6, 2, 6, -14, 1, 10) { f, x, y in f == 4 && x > 0 && x < 5 && y > 0 && y < 5 ? 0x8A5C2E : 0xD9E0E8 }   // a bowl
            }
            if l >= 5 {
                for k in [-1.0, 1.0] { one(1, 1, 4, 0x4A4A52, k * 10.6, 13, 9.6); glow(3, 4, 3, 0xFFD76A, k * 10.6, 10.4, 11); one(3, 1, 3, 0x3A3A42, k * 10.6, 12.8, 11) }
                for i in 0..<4 { one(1, 6, 1, 0xE8DCC4, -14.5 - CGFloat(i) * 3, 3, 5) }; one(12, 1, 1, 0xE8DCC4, -18.8, 4.4, 5.2)
            }
        } else {   // a stone keep that ends up a palace
            front = 9; hollow(20, 13, 0x1F1C26, back: -6, to: 4)
            let royal = l >= 9, brick: (Int, Int, Int) -> UInt32 = { f, x, y in y % 4 == 3 || (x + y / 4 * 4) % 8 == 0 ? 0x77777C : l == 10 ? 0xC9C6D2 : 0xA0A0A6 }, trim = royal ? gold : theme
            for k in [-1.0, 1.0] { put(3, 18, 17, k * 12, 9, 0, brick); put(4, 18, 3, k * 9, 9, 7.4, brick); glow(2, 4, 1, 0xFFE08A, k * 11.4, 10, 8.8) }
            put(26, 18, 3, 0, 9, -7.2, brick); put(26, 5, 3, 0, 16, 7.5, brick); put(24, 1, 15, 0, 0.3, 0) { _, _, _ in 0x4A4A52 }
            put(28, 2, 19, 0, 19, 0) { _, _, _ in trim }
            for x in stride(from: -12.0, through: 12, by: 6) { put(3, 3, 3, x, 21.5, 8, brick); put(3, 3, 3, x, 21.5, -8, brick); if royal { one(3, 1, 3, gold, x, 23.4, 8) } }
            cushion(15, 16, 3); sign(16.2, 9.8, 7)
            func tower(_ x: CGFloat) {
                put(9, 30, 9, x, 15, -4, brick); glow(2, 4, 1, 0xFFE08A, x, 24, 0.8); put(11, 1, 11, x, 30, -4) { _, _, _ in trim }
                for i in 0..<4 { let w = 10 - i * 3 + (i == 3 ? 1 : 0); put(max(1, w), 2, max(1, w), x, 31.5 + CGFloat(i) * 2, -4) { _, _, _ in theme } }
                if royal { one(1, 2, 1, gold, x, 40, -4) }
            }
            if l >= 7 { tower(14) }
            if l >= 8 { for k in [-1.0, 1.0] { glow(2, 8, 2, theme, k * 14.5, 4, 11); glow(1, 5, 1, shade(theme, 1.35), k * 16.4, 2.5, 11.6); glow(2, 3, 2, shade(theme, 1.35), k * 12.8, 1.5, 12) } }
            if l >= 9 { for k in [-1.0, 1.0] { put(4, 10, 1, k * 9, 11.5, 9.4) { _, x, y in y == 0 || y == 9 ? gold : (y == 4 || y == 5) && (x == 1 || x == 2) ? gold : theme } } }
            if l == 10 {
                tower(-14)
                put(9, 1, 14, 0, 0.5, 17) { f, x, _ in x == 0 || x == 8 ? gold : 0xB8261F }
                let g = SCNNode(); g.position.y = 38 * px; node.addChildNode(g); spinner = g
                let m = mats.make(pixels(4, 4) { x, y in (x + y) % 3 == 0 ? 0xFFFFFF : shade(theme, 1.35) }, tint: false)
                for (w, y) in [(0.14, 0.2), (0.28, 0.06), (0.28, -0.06), (0.14, -0.2)] { let b = SCNNode(geometry: SCNBox(width: w, height: 0.14, length: w, chamferRadius: 0)); b.geometry!.materials = [m]; b.position.y = y; g.addChildNode(b) }
                for a in 0..<4 { let b = mats.box(2, 2, 2, seed: 3) { _, _, _ in gold }; b.position = SCNVector3(0.36 * cos(CGFloat(a) * .pi / 2), 0, 0.36 * sin(CGFloat(a) * .pi / 2)); g.addChildNode(b) }
            }
        }
    }
}
