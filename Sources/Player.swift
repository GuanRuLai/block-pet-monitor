import AppKit
import SceneKit

/// What the player's hand does.
enum Act { case food, ball, take, pat, strike }

/// The adventurer seen in third person. An original character, walked with the keyboard or by clicking the ground.
final class Player {
    let node = SCNNode()
    private(set) var at = CGPoint(x: 0, y: 2.3), yaw: CGFloat = .pi
    var keys: Set<String> = [], goal: CGPoint?
    private let mats = Materials(), hips = SCNNode(), head = SCNNode(), gear = SCNNode()
    private var arms: [SCNNode] = [], legs: [SCNNode] = [], cape: SCNNode?
    private var stride: CGFloat = 0, pace: CGFloat = 0, up: CGFloat = 0, rise: CGFloat = 0, t: CGFloat = 0
    private var dressed: [SCNNode] = [], foot = 0
    /// Where to head while "back" is held: straight behind, decided once when the key goes down.
    private var about: CGFloat?
    /// The arm seen in the pet view, attached to the camera.
    let hand = SCNNode()
    private let handArm = SCNNode()
    private var action: Act?, actT: CGFloat = 0, firstPerson = false, sword = false, carried: SCNNode?
    /// How long after the start of a throw the thing leaves the hand.
    static let release: CGFloat = 0.3
    /// When a blow lands, and how long the whole swing takes.
    static let impact: CGFloat = 0.14
    private static func length(_ a: Act) -> CGFloat { a == .strike ? 0.36 : 0.85 }
    private let handSword = SCNNode()
    private var shove = CGPoint.zero, sore: CGFloat = 0, red = false, light: UInt32 = 0xFFFFFF, quick: CGFloat = 1
    /// Share of a monster's blow that gets through the armour; it only ever pushes.
    private(set) var soft: CGFloat = 1
    /// What a blow with the bare hand or the sword in it does.
    private(set) var might: CGFloat = 5
    var isSore: Bool { sore > 0 }
    func reset() { at = CGPoint(x: 0, y: 2.3); yaw = .pi; keys = []; goal = nil; about = nil; pace = 0; up = 0; rise = 0; shove = .zero; sore = 0 }
    var forward: CGPoint { CGPoint(x: sin(yaw), y: cos(yaw)) }

    init() {
        let skin: UInt32 = 0xE3B08C, hair: UInt32 = 0x2B211F, hood: UInt32 = 0xE08A3C, shirt: UInt32 = 0x3F7F62, trousers: UInt32 = 0x4B4A63, boots: UInt32 = 0x3A2A20
        let body = mats.box(8, 12, 4, seed: 41) { f, x, y in y < 2 ? hood : f == 0 && (x == 3 || x == 4) && y < 5 ? hood : y == 11 ? 0x5A3D22 : shirt }
        body.position.y = 18 * px; hips.addChildNode(body)
        let skull = mats.box(8, 8, 8, seed: 42, noise: 0.04) { f, x, y in
            if f == 4 || f == 2 || y < 2 || (f != 0 && f != 5 && y < 5) || (f == 0 && y == 2 && (x < 2 || x == 4 || x > 6)) { return hair }
            if f == 0, y == 4 { return x == 1 || x == 6 ? 0xFFFFFF : x == 2 || x == 5 ? 0x3E6B3A : skin }
            if f == 0, y == 6, x == 3 || x == 4 { return 0xB8745C }
            return skin
        }
        skull.position.y = 4 * px; head.addChildNode(skull); head.position.y = 24 * px; hips.addChildNode(head)
        for k in [-1.0, 1.0] {
            let a = SCNNode(), am = mats.box(4, 12, 4, seed: 43) { _, _, y in y >= 8 ? skin : shirt }
            am.position.y = -5 * px; a.position = SCNVector3(k * 6 * px, 23 * px, 0); a.addChildNode(am); hips.addChildNode(a); arms.append(a)
            let l = SCNNode(), lm = mats.box(4, 12, 4, seed: 44) { _, _, y in y >= 9 ? boots : trousers }
            lm.position.y = -6 * px; l.position = SCNVector3(k * 2 * px, 12 * px, 0); l.addChildNode(lm); hips.addChildNode(l); legs.append(l)
        }
        let fist = mats.box(4, 12, 4, seed: 43) { _, _, y in y >= 8 ? skin : shirt }
        fist.position.y = -5 * px; handArm.addChildNode(fist); hand.addChildNode(handArm); hand.isHidden = true
        hand.scale = SCNVector3(0.8, 0.8, 0.8)
        node.addChildNode(hips)
        node.scale = SCNVector3(0.84, 0.84, 0.84); node.isHidden = true
    }
    func setTint(_ c: UInt32) { light = c; mats.setTint(c) }

    func dress(_ w: Set<String>) {
        dressed.forEach { $0.removeFromParentNode() }; dressed = []; cape = nil
        sword = w.contains("ironsword") || w.contains("woodsword")
        might = w.contains("ironsword") ? 15 : w.contains("woodsword") ? 9 : 5
        soft = (w.contains("gemhelm") ? 0.75 : w.contains("cap") ? 0.85 : 1) * (w.contains("gemchest") ? 0.5 : w.contains("ironchest") ? 0.7 : 1)
        quick = w.contains("cape") ? 1.15 : 1
        if handSword.parent == nil { handArm.addChildNode(handSword); handSword.position = SCNVector3(0, -11 * px, 1 * px); handSword.eulerAngles = SCNVector3(2.75, 0, 0) }
        func add(_ d: (Int, Int, Int), _ c: UInt32, _ p: (CGFloat, CGFloat, CGFloat), _ to: SCNNode) -> SCNNode {
            let n = mats.block(d.0, d.1, d.2, c, at: p.0, p.1, p.2, in: to, noise: 0.06); dressed.append(n); return n
        }
        // arms[0] is at -x, which is the character's right hand.
        if let blade: UInt32 = w.contains("ironsword") ? 0xDDE4EC : w.contains("woodsword") ? 0xB57A3A : nil {
            let s = SCNNode(); s.position = SCNVector3(0, -10 * px, 2 * px); s.eulerAngles = SCNVector3(0.75, 0, 0.75); arms[0].addChildNode(s); dressed.append(s)
            for s in [s, handSword] { _ = add((1, 12, 2), blade, (0, 8, 0), s); _ = add((2, 1, 5), 0x5A3D22, (0, 1.6, 0), s); _ = add((1, 3, 1), 0x5A3D22, (0, 0, 0), s) }
        }
        if w.contains("cap") { _ = add((9, 3, 9), 0xA9663A, (0, 7.2, 0), head); _ = add((9, 1, 3), 0x7A4525, (0, 6, 5.4), head) }
        if w.contains("gemhelm") { _ = add((9, 4, 9), 0x62D9E8, (0, 7, 0), head); for k in [-1.0, 1.0] { _ = add((1, 5, 7), 0x62D9E8, (k * 4.4, 3, -0.8), head) }; _ = add((9, 5, 1), 0x62D9E8, (0, 3, -4.4), head) }
        if let c: UInt32 = w.contains("gemchest") ? 0x62D9E8 : w.contains("ironchest") ? 0xC3CAD2 : nil {
            _ = add((9, 9, 5), c, (0, 19.6, 0), hips)
            for a in arms + [handArm] { _ = add((5, 4, 5), c, (0, -0.6, 0), a) }
        }
        if w.contains("cape") {
            let p = SCNNode(); p.position = SCNVector3(0, 24 * px, -2.8 * px); hips.addChildNode(p); dressed.append(p); cape = p
            _ = add((8, 16, 1), 0xB8261F, (0, -8, 0), p); _ = add((8, 1, 1), 0xF6C945, (0, -0.4, 0.1), p)
        }
    }

    // MARK: Hands

    /// Throws food or the ball, takes the ball back, or reaches out to stroke the pet.
    func act(_ a: Act, food: CGImage, firstPerson f: Bool) {
        carried?.removeFromParentNode(); carried = nil
        action = a; actT = 0; firstPerson = f; handSword.isHidden = a != .strike
        guard a == .food || a == .ball else { return }
        let n: SCNNode
        if a == .ball { n = mats.box(4, 4, 4, seed: 2, noise: 0.03) { f, _, y in f < 4 && (y == 1 || y == 2) ? 0xFFFFFF : 0xE0403A } }
        else {
            n = SCNNode(geometry: SCNPlane(width: 0.34, height: 0.34))
            let m = mats.make(food); m.isDoubleSided = true; n.geometry!.materials = [m]; n.eulerAngles.y = f ? 0.5 : .pi / 2
        }
        n.position = SCNVector3(0, -13 * px, 0); (f ? handArm : arms[sword ? 1 : 0]).addChildNode(n); carried = n
    }
    /// The open hand, in world coordinates.
    var palm: SCNVector3 { (firstPerson ? handArm : arms[sword ? 1 : 0]).convertPosition(SCNVector3(0, -13 * px, 0), to: nil) }
    var isActing: Bool { action != nil }

    /// Angle of a throwing or reaching arm: up and back, a quick swing, then down again. Zero hangs straight down.
    private static func swing(_ a: Act, _ t: CGFloat) -> CGFloat {
        let k: [(CGFloat, CGFloat)] = a == .strike ? [(0, 0), (0.07, -2.7), (0.18, -0.7), (0.24, -0.6), (0.36, 0)] : a == .food || a == .ball ? [(0, 0), (0.2, -3.0), (0.42, -1.1), (0.55, -0.9), (0.85, 0)] : [(0, 0), (0.2, -1.15), (0.5, -1.0), (0.75, 0)]
        guard let i = k.firstIndex(where: { $0.0 > t }), i > 0 else { return 0 }
        let u = (t - k[i - 1].0) / (k[i].0 - k[i - 1].0), s = u * u * (3 - 2 * u)
        return k[i - 1].1 + (k[i].1 - k[i - 1].1) * s
    }
    /// Turns to face a point and swings.
    func strike(firstPerson f: Bool, at p: CGPoint?) {
        if let p { yaw = atan2(p.x - at.x, p.y - at.y); goal = nil }
        act(.strike, food: Sprite.bone, firstPerson: f)
    }
    /// Thrown back and dazed for a moment, never worse.
    func knock(from p: CGPoint, _ k: CGFloat) {
        let d = max(0.01, hypot(at.x - p.x, at.y - p.y)), v = 4.2 * k * soft
        shove = CGPoint(x: (at.x - p.x) / d * v, y: (at.y - p.y) / d * v); sore = 0.35; goal = nil
        if up == 0 { rise = 2.2 * soft + 0.6; up = 0.001 }
    }
    func moveHands(_ dt: CGFloat) {
        guard let a = action else { return }
        actT += dt
        if actT >= Self.release { carried?.removeFromParentNode(); carried = nil }
        let end = Self.length(a)
        if firstPerson, a == .strike {   // from the right shoulder across to the lower left
            let inOut = min(1, actT / 0.06) * min(1, max(0, (end - actT) / 0.14)), u = max(0, min(1, (actT - 0.04) / 0.16)), s = u * u * (3 - 2 * u)
            hand.isHidden = false
            hand.position = SCNVector3(0.5 - 0.3 * s, -1.15 + 0.42 * inOut, -1.15)
            handArm.eulerAngles = SCNVector3(2.85 - 0.45 * s, 0, 0.35 - 1.35 * s)
        } else if firstPerson {
            // Rises at the lower right, swings away from the viewer, sinks again.
            let inOut = min(1, actT / 0.14) * min(1, max(0, (end - actT) / 0.25)), throwing = a == .food || a == .ball
            let u = max(0, min(1, (actT - 0.16) / 0.22)), s = u * u * (3 - 2 * u)
            hand.isHidden = false
            hand.position = SCNVector3(0.42, -1.25 + 0.5 * inOut, -1)
            handArm.eulerAngles = SCNVector3(throwing ? 2.95 - 0.8 * s : 2.2, 0, 0.28)
        }
        if actT >= end { action = nil; hand.isHidden = true }
    }

    func tick(_ dt: CGFloat) {
        t += dt
        let has = { (a: String, b: String) in self.keys.contains(a) || self.keys.contains(b) }
        var go: CGFloat = has("w", "up") ? 1 : 0
        let turn: CGFloat = (has("a", "left") ? 1 : 0) - (has("d", "right") ? 1 : 0), back = has("s", "down") && go == 0
        if go != 0 || turn != 0 || back { goal = nil }
        if back {   // turn round and walk, rather than shuffling backwards
            let to = (about ?? yaw + .pi) + turn * 2.4 * dt, d = to - yaw, w = atan2(sin(d), cos(d))
            about = to
            yaw += (abs(w) > 3 ? abs(w) : w) * (1 - exp(-8 * dt)); go = abs(w) < 1.2 ? 1 : 0
        } else { about = nil; yaw += turn * 2.4 * dt }
        if let g = goal {
            let dx = g.x - at.x, dz = g.y - at.y
            if hypot(dx, dz) < 0.12 { goal = nil } else {
                let d = atan2(dx, dz) - yaw, w = atan2(sin(d), cos(d))
                yaw += w * (1 - exp(-7 * dt)); go = abs(w) < 1 ? 1 : 0
            }
        }
        pace += (go - pace) * (1 - exp(-12 * dt))
        let old = at
        at.x += (forward.x * pace * 2.6 * quick + shove.x) * dt; at.y += (forward.y * pace * 2.6 * quick + shove.y) * dt
        shove.x *= exp(-6 * dt); shove.y *= exp(-6 * dt); sore = max(0, sore - dt)
        if (sore > 0) != red { red = sore > 0; mats.setTint(red ? 0xFF6A5E : light) }
        at = World.clear(at)
        at.x = min(World.field.x.upperBound, max(World.field.x.lowerBound, at.x)); at.y = min(World.field.z.upperBound, max(World.field.z.lowerBound, at.y))
        if goal != nil, go != 0, pace > 0.8, hypot(at.x - old.x, at.y - old.y) < 0.3 * dt { goal = nil }   // blocked
        if keys.contains(" "), up == 0 { rise = 4.4 }
        let air = up > 0
        rise -= 13 * dt; up = max(0, up + rise * dt); if up == 0 { rise = 0 }
        stride += pace * 8.5 * dt
        let f = Int((stride / .pi).rounded(.down))
        if (f != foot && up == 0 && abs(pace) > 0.3) || (air && up == 0) { Sound.shared.play("step", 0.5) }
        foot = f
        let s = sin(stride) * min(1, abs(pace)) * 0.75
        legs[0].eulerAngles.x = s; legs[1].eulerAngles.x = -s
        arms[0].eulerAngles.x = -s * 0.8 + 0.03 * sin(t * 1.7); arms[1].eulerAngles.x = s * 0.8 - 0.03 * sin(t * 1.7)
        if !firstPerson, let a = action {
            let k = sword && a != .strike ? 1 : 0, r = CGFloat(k == 0 ? -1 : 1)   // throws with the hand that has no sword in it
            arms[k].eulerAngles = SCNVector3(Self.swing(a, actT), 0, a == .strike ? 0.5 * sin(actT * 9) : r * 0.12)
        } else { for a in arms { a.eulerAngles.z = 0 } }
        head.eulerAngles = SCNVector3(sore > 0 ? -0.35 : 0, turn * 0.25, 0); hips.eulerAngles.x = sore > 0 ? -0.22 * min(1, sore * 5) : 0
        cape?.eulerAngles.x = 0.12 + abs(pace) * 0.5 + 0.05 * sin(t * 3)
        node.position = SCNVector3(at.x, up, at.y); node.eulerAngles.y = yaw
    }
}
