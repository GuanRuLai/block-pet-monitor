import AppKit
import SceneKit

let px: CGFloat = 1.0 / 16

/// Unlit, nearest-filtered materials. Each face carries its own fixed shade; `tint` darkens everything at night.
final class Materials {
    private var tinted: [SCNMaterial] = [], tint: UInt32 = 0xFFFFFF
    func make(_ img: CGImage, tint on: Bool = true) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = img
        m.diffuse.magnificationFilter = .nearest; m.diffuse.minificationFilter = .nearest; m.diffuse.mipFilter = .none
        if on { m.multiply.contents = color(tint); tinted.append(m) }
        return m
    }
    func setTint(_ c: UInt32) { tint = c; for m in tinted { m.multiply.contents = color(c) } }

    /// A box measured in pixels. `paint(face, x, y)` returns a colour; faces are front, right, back, left, top, bottom.
    func box(_ w: Int, _ h: Int, _ d: Int, seed: UInt64 = 1, noise: Double = 0.07, _ paint: (Int, Int, Int) -> UInt32) -> SCNNode {
        let g = SCNBox(width: CGFloat(w) * px, height: CGFloat(h) * px, length: CGFloat(d) * px, chamferRadius: 0)
        let dims = [(w, h), (d, h), (w, h), (d, h), (w, d), (w, d)], k = [0.96, 0.8, 0.88, 0.8, 1.04, 0.6]
        var rng = RNG(seed)
        g.materials = (0..<6).map { f in
            make(pixels(dims[f].0, dims[f].1) { x, y in shade(paint(f, x, y), k[f] * (1 - noise + 2 * noise * rng.unit())) })
        }
        return SCNNode(geometry: g)
    }
    /// A box of one colour, placed in pixels.
    func block(_ w: Int, _ h: Int, _ d: Int, _ c: UInt32, at x: CGFloat, _ y: CGFloat, _ z: CGFloat, in parent: SCNNode, noise: Double = 0.07) -> SCNNode {
        let n = box(w, h, d, seed: UInt64(w * 31 + h * 7 + d), noise: noise) { _, _, _ in c }
        n.position = SCNVector3(x * px, y * px, z * px)
        parent.addChildNode(n)
        return n
    }
}

func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
    func m(_ s: UInt32) -> UInt32 { UInt32(Double(a >> s & 255) * (1 - t) + Double(b >> s & 255) * t) << s }
    return m(16) | m(8) | m(0)
}

/// The meadow and its sky. The time of day runs continuously: dawn, day, dusk, night.
final class World {
    let scene = SCNScene(), camera = SCNNode(), mats = Materials()
    /// Follows the camera, so sky objects never get closer.
    let sky = SCNNode()
    let orb = SCNNode()
    private let clouds = SCNNode()
    private(set) var light: UInt32 = 0xFFFFFF
    private let sunFace: SCNMaterial, moonFace: SCNMaterial
    private(set) var hour = -1.0
    /// 0...1: how red the sky has turned because something is coming.
    var omen = 0.0 { didSet { if omen != oldValue { hour = -1 } } }
    /// Set to shake the camera; it dies away by itself.
    var shake: CGFloat = 0
    var onTint: ((UInt32) -> Void)?
    /// Where the player may walk, and round things to walk around (x, z, radius).
    static let field = (x: -5.5...5.5, z: -0.2...8.0) as (x: ClosedRange<CGFloat>, z: ClosedRange<CGFloat>)
    static let trunks: [(CGFloat, CGFloat, CGFloat)] = [(-2.6, -2, 0.75), (Den.spot.x, Den.spot.y, 1.05), (4, 5.5, 0.8), (-9, 1, 0.75), (9, 0, 0.75), (-7, 11, 0.75), (1, 12, 0.75), (8, 11, 0.75)]
    static func clear(_ p: CGPoint) -> CGPoint {
        for (x, z, r) in trunks { let d = hypot(p.x - x, p.y - z); if d < r, d > 0.001 { return CGPoint(x: x + (p.x - x) / d * r, y: z + (p.y - z) / d * r) } }
        return p
    }

    init() {
        let cam = SCNCamera(); cam.fieldOfView = 36; cam.zNear = 0.1; cam.zFar = 60
        camera.camera = cam
        scene.rootNode.addChildNode(camera)
        sunFace = mats.make(pixels(8, 8) { x, y in x == 0 || y == 0 || x == 7 || y == 7 ? 0xFFE27A : 0xFFF8C9 }, tint: false)
        moonFace = mats.make(pixels(8, 8) { x, y in [10, 21, 22, 44, 50].contains(y * 8 + x) ? 0xBFC6DA : 0xEEF1FA }, tint: false)
        buildGround(); buildSky(); aim(0, nil)
    }

    private func buildGround() {
        let still = SCNNode()
        let grass = (0..<3).map { v in mats.box(16, 16, 16, seed: UInt64(v + 3), noise: 0.13) { f, x, y in
            let lip = 3 + [0, 1, 0, 2, 1, 0, 1, 1, 0, 2, 0, 1, 0, 1, 2, 0][(x + v * 5) % 16]
            if f == 4 || (f < 4 && y < lip) { return 0x6DB547 }
            return (x * 7 + y * 13 + v) % 11 == 0 ? 0x9B7653 : 0x84603F
        } }
        func put(_ n: SCNNode, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) {
            let c = n.clone(); c.position = SCNVector3(x, y, z); still.addChildNode(c)
        }
        for x in -13...13 { for z in -7...15 {
            let back = (z <= -4 && abs(x) >= 2) || (z == -3 && x >= 3) || z <= -6
            let edge = abs(x) >= 10 || z >= 12, high = abs(x) >= 12 || z >= 14 || (z <= -6 && abs(x) >= 5)
            put(grass[abs(x * 5 + z * 3) % 3], CGFloat(x), (high ? 2 : back || edge ? 1 : 0) - 0.5, CGFloat(z))
            if high { put(grass[abs(x + z) % 3], CGFloat(x), 0.5, CGFloat(z)) }
        } }
        let log = mats.box(16, 16, 16, seed: 8, noise: 0.1) { f, x, _ in f >= 4 ? 0xB08A55 : (x % 5 == 0 ? 0x4F3A20 : 0x6B4F2C) }
        let leaf = mats.box(16, 16, 16, seed: 9, noise: 0.22) { _, x, y in (x * 3 + y * 5) % 7 == 0 ? 0x2F6B25 : 0x43892F }
        for (tx, tz, base, tall) in [(-2.6, -2.0, 0.0, 2), (4.0, 5.5, 0.0, 3), (-9.0, 1.0, 0.0, 3), (9.0, 0.0, 0.0, 2), (-7.0, 11.0, 0.0, 3), (1.0, 12.0, 1.0, 3), (8.0, 11.0, 0.0, 2)] {
            for y in 0..<tall { put(log, tx, base + CGFloat(y) + 0.5, tz) }
            for x in -1...1 { for z in -1...1 { put(leaf, tx + CGFloat(x), base + CGFloat(tall) + 0.5, tz + CGFloat(z)) } }
            put(leaf, tx, base + CGFloat(tall) + 1.5, tz)
        }
        for (i, p) in [(2.75, -0.8), (-1.2, -1.9), (2.35, 0.2), (-0.2, -2.4), (-4.2, 2.2), (-3.1, 6.4), (2.2, 8.6), (5.6, 2.8), (-1.5, 9.4), (6.5, 7.6)].enumerated() {
            let petal: UInt32 = [0xE8473F, 0xF7D038, 0xF7D038, 0xE8473F, 0x6F8DF0][i % 5]
            let stem = mats.box(1, 5, 1) { _, _, _ in 0x3E8E33 }, head = mats.box(3, 3, 3, seed: 4) { f, x, y in x == 1 && y == 1 && f == 4 ? 0x5A3A16 : petal }
            put(stem, p.0, 2.5 * px, p.1); put(head, p.0, 6.5 * px, p.1)
        }
        // A small cabin at the edge of the field.
        let plank = mats.box(16, 16, 16, seed: 21, noise: 0.07) { _, x, y in y % 4 == 3 || (x + y / 4 * 7) % 16 == 0 ? 0x8A6335 : 0xB98D55 }
        let window = mats.box(16, 16, 16, seed: 22, noise: 0.03) { f, x, y in (3...12).contains(x) && (3...12).contains(y) && f < 4 ? (x == 7 || y == 7 ? 0x8A6335 : 0xFFE9A0) : 0xB98D55 }
        let roof = mats.box(16, 16, 16, seed: 23, noise: 0.1) { _, _, y in y % 5 == 4 ? 0x6E2F27 : 0x9C4438 }
        for x in -9 ... -7 { for z in 4...7 { for y in 0..<2 where !(x == -7 && z == 5 && y < 2) { put(y == 1 && (z == 4 || z == 7 || x == -7) ? window : plank, CGFloat(x), CGFloat(y) + 0.5, CGFloat(z)) } } }
        for z in 3...8 { for x in -10 ... -6 { put(roof, CGFloat(x), 2.5, CGFloat(z)) } ; for x in -9 ... -7 { put(roof, CGFloat(x), 3.5, CGFloat(z)) } }
        let stick = mats.box(2, 8, 2, seed: 5) { _, _, _ in 0x8A6335 }
        let torches: [(CGFloat, CGFloat)] = [(0.2, -1.9), (-5.9, 3.6), (-5.9, 6.4), (0, 10)]
        for t in torches { put(stick, t.0, 4 * px, t.1) }
        scene.rootNode.addChildNode(still.flattenedClone())
        let fire = mats.make(pixels(2, 2) { _, y in y == 0 ? 0xFFF3A0 : 0xFFB52E }, tint: false)
        for t in torches {
            let f = SCNNode(geometry: SCNBox(width: 2 * px, height: 2 * px, length: 2 * px, chamferRadius: 0))
            f.geometry!.materials = [fire]; f.position = SCNVector3(t.0, 9 * px, t.1)
            scene.rootNode.addChildNode(f)
        }
    }

    private func buildSky() {
        let white = mats.make(pixels(1, 1) { _, _ in 0xFFFFFF })
        for (i, (y, w)) in [(5.2, 4.0), (6.3, 5.0), (5.0, 3.5), (6.0, 4.5), (5.6, 5.5), (6.6, 3.5), (4.9, 4.2), (6.1, 5.0), (5.4, 3.8), (6.4, 4.6), (5.1, 5.2), (5.9, 4.0)].enumerated() {
            let group = SCNNode(); group.eulerAngles.y = CGFloat(i) * .pi / 6 + 0.2
            for (dx, s) in [(0.0, 1.0), (w * 0.35, 0.6)] {
                let b = SCNNode(geometry: SCNBox(width: w * s, height: 0.6, length: 1.5, chamferRadius: 0))
                b.geometry!.materials = [white]; b.opacity = 0.85
                b.position = SCNVector3(dx, y + (s < 1 ? 0.5 : 0), -26)
                group.addChildNode(b)
            }
            clouds.addChildNode(group)
        }
        orb.geometry = SCNPlane(width: 2, height: 2)
        sky.addChildNode(clouds); sky.addChildNode(orb)
        scene.rootNode.addChildNode(sky)
    }

    /// Watches the pet from the front, looks over the player's shoulder, or faces the player.
    /// Around the player the camera travels on a circle, so it never cuts through them; dt 0 jumps.
    func aim(_ dt: CGFloat, _ p: Player?, front: Bool = false, lift: CGFloat = 0, wide: CGFloat = 0, pan: CGFloat = 0) {
        func ease(_ a: inout CGFloat, _ b: CGFloat, _ k: CGFloat) { a += (b - a) * (dt == 0 ? 1 : 1 - exp(-k * dt)) }
        if let p {
            let want = p.yaw + (front ? .pi : 0)
            if blend < 0.01 { azimuth = want; pivot = p.at; orbit = Orbit.back }
            ease(&azimuth, azimuth + atan2(sin(want - azimuth), cos(want - azimuth)), 5)
            ease(&pivot.x, p.at.x, 12); ease(&pivot.y, p.at.y, 12)
            let to = front ? Orbit.front : Orbit.back
            ease(&orbit.side, to.side, 6); ease(&orbit.height, to.height, 6); ease(&orbit.ahead, to.ahead, 6); ease(&orbit.lookSide, to.lookSide, 6); ease(&orbit.lookHeight, to.lookHeight, 6)
        }
        ease(&blend, p == nil ? 0 : 1, 6)
        // Steps back and looks up for a flying pet, and further back to take in a battle.
        var e = SCNVector3(pan, 1.55 + 0.3 * lift + 0.55 * wide, 4.7 + 0.8 * lift + 1.1 * wide), l = SCNVector3(pan, 0.66 + 0.6 * lift * (1 - 0.6 * min(1, wide)) + 0.1 * wide, 0)
        if blend > 0.001 {
            let f = CGPoint(x: sin(azimuth), y: cos(azimuth)), r = CGPoint(x: -f.y, y: f.x)
            func spot(_ ahead: CGFloat, _ side: CGFloat, _ y: CGFloat) -> SCNVector3 { SCNVector3(pivot.x + f.x * ahead + r.x * side, y, pivot.y + f.y * ahead + r.y * side) }
            var d: CGFloat = 0.6
            while d < 3.2 {   // come closer instead of looking through a tree or the cabin
                let q = spot(-d - 0.2, orbit.side, 0)
                if Self.trunks.contains(where: { hypot(q.x - $0.0, q.z - $0.1) < 0.85 }) || (q.x < -5.4 && q.z > 2.3 && q.z < 8.7) { break }
                d += 0.2
            }
            ease(&distance, d, 8)
            let e3 = spot(-distance, orbit.side, orbit.height), l3 = spot(orbit.ahead, orbit.lookSide, orbit.lookHeight), t = blend
            e = SCNVector3(e.x + (e3.x - e.x) * t, e.y + (e3.y - e.y) * t, e.z + (e3.z - e.z) * t)
            l = SCNVector3(l.x + (l3.x - l.x) * t, l.y + (l3.y - l.y) * t, l.z + (l3.z - l.z) * t)
        }
        let dx = l.x - e.x, dy = l.y - e.y, dz = l.z - e.z
        shake *= exp(-5 * dt)
        if shake > 0.02 { e.x += .random(in: -0.06...0.06) * shake; e.y += .random(in: -0.06...0.06) * shake }
        camera.position = e; camera.eulerAngles = SCNVector3(atan2(dy, hypot(dx, dz)), atan2(-dx, -dz), 0)   // always level
        camera.camera!.fieldOfView = 36 + 14 * blend
        sky.position = SCNVector3(e.x, 0, e.z)
    }
    private struct Orbit {
        var side, height, ahead, lookSide, lookHeight: CGFloat
        static let back = Orbit(side: 1, height: 1.95, ahead: 2.2, lookSide: 0.6, lookHeight: 0.8), front = Orbit(side: 0.55, height: 1.45, ahead: 0, lookSide: 0.6, lookHeight: 0.85)
    }
    private var azimuth: CGFloat = .pi, pivot = CGPoint(x: 0, y: 2.3), orbit = Orbit.back, distance: CGFloat = 3.2, blend: CGFloat = 0

    /// Hour, top of the sky, horizon, and the light on everything else.
    private static let keys: [(Double, UInt32, UInt32, UInt32)] = [
        (0, 0x0B1030, 0x27346B, 0x8D97CC), (4.6, 0x0B1030, 0x27346B, 0x8D97CC), (5.9, 0x4A4E8C, 0xFF9E7A, 0xD9B6B8), (7, 0x6FA8F0, 0xFFE0C0, 0xFFF0E0),
        (8.5, 0x6FB1FF, 0xC4E2FF, 0xFFFFFF), (16, 0x6FB1FF, 0xC4E2FF, 0xFFFFFF), (17.4, 0x6A6CB0, 0xFFB070, 0xF4CFB4), (18.6, 0x2E3066, 0xC0607A, 0xB9A0C0),
        (19.6, 0x0B1030, 0x27346B, 0x8D97CC), (24, 0x0B1030, 0x27346B, 0x8D97CC)]
    private static let stars: Set<Int> = { var r = RNG(77); return Set((0..<70).map { _ in Int(r.next() % (128 * 72)) }) }()

    /// Redraws only when the light would visibly change (every ten minutes of the day).
    func setHour(_ h: Double) {
        let q = (h * 6).rounded() / 6
        guard q != hour else { return }
        hour = q
        let i = max(1, Self.keys.firstIndex { $0.0 >= q } ?? 1), a = Self.keys[i - 1], b = Self.keys[i], t = (q - a.0) / (b.0 - a.0)
        let top = mix(mix(a.1, b.1, t), 0x240512, omen * 0.85), low = mix(mix(a.2, b.2, t), 0x9A2230, omen * 0.85), dark = q < 12 ? max(0, min(1, (5.8 - q))) : max(0, min(1, (q - 18.4)))
        scene.background.contents = NSImage(cgImage: pixels(128, 72) { x, y in
            let c = mix(top, low, Double(y / 6) / 11)
            return dark > 0 && Self.stars.contains(y * 128 + x) ? mix(c, 0xE6ECFF, dark) : c
        }, size: NSSize(width: 128, height: 72))
        scene.background.magnificationFilter = .nearest
        let sun = (5.8...18.4).contains(q), u = sun ? (q - 5.8) / 12.6 : (q > 18 ? q - 18.4 : q + 5.6) / 11.4
        orb.geometry!.materials = [sun ? sunFace : moonFace]
        orb.position = SCNVector3(-7 + 14 * u, 1.2 + 3.1 * sin(.pi * u), -25)
        light = mix(mix(a.3, b.3, t), 0xD89A98, omen * 0.6)
        mats.setTint(light); onTint?(light)
    }

    func drift(_ dt: CGFloat) { clouds.eulerAngles.y -= 0.005 * dt }
}

/// Which time of day to show.
enum Clock: String, CaseIterable {
    case real, morning, dusk, night, game
    var title: String { ["跟著真實時間", "早上", "黃昏", "晚上", "遊戲時間（20 分鐘一天）"][Self.allCases.firstIndex(of: self)!] }
    var icon: CGImage { [Sprite.clock, Sprite.sun, Sprite.dusk, Sprite.moon, Sprite.fast][Self.allCases.firstIndex(of: self)!] }
    var next: Clock { let a = Self.allCases; return a[(a.firstIndex(of: self)! + 1) % a.count] }
    var hour: Double {
        switch self {
        case .morning: return 9
        case .dusk: return 17.7
        case .night: return 22
        case .game: return Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1200) / 50
        case .real: let c = Calendar.current.dateComponents([.hour, .minute], from: Date()); return Double(c.hour!) + Double(c.minute!) / 60
        }
    }
}
