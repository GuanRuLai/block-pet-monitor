import AppKit
import SceneKit

enum Species: String, CaseIterable {
    case dog, cat, dragon, bear
    var defaultName: String { ["麻糬", "芝麻", "火花", "年糕"][index] }
    var index: Int { Self.allCases.firstIndex(of: self)! }
    /// Young, grown, beast.
    var forms: [String] { [["芽芽柴犬", "森林守衛犬", "古木魔狼"], ["小黑貓", "影子貓", "暗夜魔豹"], ["小飛龍", "疾風飛龍", "烈焰魔龍"], ["小棕熊", "山嶺熊", "冰霜魔熊"]][index] }
    var voice: String { ["汪", "喵", "嘎嗚", "吼"][index] }
    var english: String { ["shiba dog with a sprout on its head", "black cat", "little dragon", "bear cub"][index] }
    static func form(level: Int) -> Int { level >= 6 ? 2 : level >= 3 ? 1 : 0 }
    static let formLevels = [1, 3, 6]
    var flies: Bool { self == .dragon }
    var denWord: String { ["狗窩", "貓窩", "龍巢", "熊窩"][index] }

    struct Colors { var fur, belly, ink, blush, eye: UInt32; var accent: UInt32 }
    func colors(_ form: Int) -> Colors {
        switch (self, form) {
        case (.dog, 2): return Colors(fur: 0x8A5230, belly: 0xD9C29A, ink: 0x24170F, blush: 0x7A4A32, eye: 0x9CFF5A, accent: 0x4F9A3A)
        case (.dog, _): return Colors(fur: 0xE79A45, belly: 0xFFF0D9, ink: 0x33241B, blush: 0xF7A392, eye: 0x33241B, accent: 0x7CCB4B)
        case (.cat, 2): return Colors(fur: 0x2E2148, belly: 0x5B4585, ink: 0x120B20, blush: 0x7A4FB0, eye: 0xFF5AF0, accent: 0xB45CFF)
        case (.cat, _): return Colors(fur: 0x4A4855, belly: 0xECE6F2, ink: 0x201E28, blush: 0xF2A0B0, eye: 0xE8B92C, accent: 0xB45CFF)
        case (.dragon, 2): return Colors(fur: 0xB22D26, belly: 0xF0B04A, ink: 0x2A0D0A, blush: 0xE05A2E, eye: 0xFFF05A, accent: 0x3B1A1A)
        case (.dragon, _): return Colors(fur: 0x41A883, belly: 0xF6E8A8, ink: 0x1C3A30, blush: 0xF2A07A, eye: 0x1C3A30, accent: 0xF2C14A)
        case (.bear, 2): return Colors(fur: 0xD3E4F3, belly: 0xFFFFFF, ink: 0x1F3550, blush: 0x9CC8EA, eye: 0x35D0FF, accent: 0x6CC7F2)
        case (.bear, _): return Colors(fur: 0x8B5E3C, belly: 0xE8CFA6, ink: 0x2C1B10, blush: 0xE09A7C, eye: 0x2C1B10, accent: 0x6CC7F2)
        }
    }
    var portrait: CGImage { Sprite.portraits[index] }
}

/// The moving parts of one built animal.
final class Body {
    let torso = SCNNode(), head = SCNNode(), tail = SCNNode(), sprout = SCNNode(), tongue = SCNNode()
    var legs: [SCNNode] = [], wings: [SCNNode] = [], headBox = SCNNode(), open = SCNMaterial(), shut = SCNMaterial()
    let mats = Materials()

    init(_ s: Species, form: Int, wearing: Set<String>) {
        let c = s.colors(form), beast = form == 2, m = mats
        let body = m.box(7, 6, 9, seed: 11) { f, x, y in f == 5 || (f < 4 && y >= 4) || (f == 0 && x > 1 && x < 5) ? c.belly : c.fur }
        body.position.y = 7 * px
        torso.addChildNode(body)

        func face(_ closed: Bool) -> (Int, Int, Int) -> UInt32 { { f, x, y in
            guard f == 0 else { return s != .dragon && (f == 5 || (f != 4 && f != 2 && y >= 6)) ? c.belly : c.fur }
            let k = x > 4 ? 8 - x : x
            if y == 1 && k == 2 && s == .dog && !beast { return c.belly }
            if beast && y == 2 && (k == 1 || k == 2) { return c.ink }
            if closed { if y == 4 && (k == 1 || k == 2) { return c.ink } }
            else if (y == 3 || y == 4) && (k == 1 || k == 2) {
                if beast { return y == 3 && k == 1 ? c.ink : c.eye }
                if s == .cat { return k == 2 ? c.ink : c.eye }
                return y == 3 && (x == 2 || x == 7) ? 0xFFFFFF : c.ink
            }
            if !beast, (y == 5 && k == 0) || (y == 6 && k <= 1) { return c.blush }
            return y >= 5 || (k >= 3 && y >= 4 && s != .dragon) ? c.belly : c.fur
        } }
        headBox = m.box(9, 8, 8, seed: 12, noise: 0.05, face(false))
        open = headBox.geometry!.materials[0]
        shut = m.box(9, 8, 8, seed: 12, noise: 0.05, face(true)).geometry!.materials[0]
        headBox.position = SCNVector3(0, 3 * px, 3 * px)
        head.addChildNode(headBox)

        let (sw, sh, sd) = [(3, 3, 2), (3, 2, 1), (5, 3, 3), (3, 3, 2)][s.index]
        let snout = m.box(sw, sh, sd, seed: 13, noise: 0.03) { f, x, y in
            if s == .dragon { return f == 0 && y == 0 && (x == 1 || x == 3) ? c.ink : y == sh - 1 && f < 4 ? c.belly : c.fur }
            return x == sw / 2 && ((f == 0 && y == 0) || (f == 4 && y == sd - 1)) ? c.ink : f == 0 && y == 2 && x == 1 ? 0xC9806B : c.belly
        }
        snout.position = SCNVector3(0, (CGFloat(sh) / 2 - 1) * px, (7 + CGFloat(sd) / 2) * px)
        head.addChildNode(snout)
        if beast { for x in [-1.0, 1.0] { _ = m.block(1, 2, 1, 0xFFFFFF, at: x * (CGFloat(sw) / 2 - 0.5), -1.8, 6.6 + CGFloat(sd), in: head) } }
        // Hangs out when the computer runs hot, the way a dog pants.
        _ = m.block(2, 3, 1, 0xF0788A, at: 0, -2.2, 6.7 + CGFloat(sd), in: tongue, noise: 0.05)
        _ = m.block(2, 1, 1, 0xC85068, at: 0, -3.4, 6.7 + CGFloat(sd), in: tongue, noise: 0)
        tongue.isHidden = true; head.addChildNode(tongue)

        for k in [-1.0, 1.0] {
            switch s {
            case .dog, .cat:
                let ear = m.box(2, 3, 2, seed: 14) { f, _, y in f == 0 && y > 0 ? c.blush : c.fur }
                ear.position = SCNVector3(k * 3.5 * px, 8.5 * px, 3 * px); head.addChildNode(ear)
                if s == .cat { _ = m.block(1, 1, 1, c.fur, at: k * 3.9, 10.4, 3, in: head) }
            case .bear:
                let ear = m.box(3, 2, 2, seed: 14) { f, x, y in f == 0 && x == 1 && y == 1 ? c.blush : c.fur }
                ear.position = SCNVector3(k * 3.4 * px, 7.8 * px, 3 * px); head.addChildNode(ear)
            case .dragon:
                let horn = m.block(1, 3 + form * 2, 1, c.accent, at: k * 3, 8 + CGFloat(form), 1.5, in: head); horn.eulerAngles.x = -0.5
            }
        }

        // Growing up: size comes from the caller, the rest is added here.
        if s == .dog {
            _ = m.block(1, 2, 1, 0x4F9A3A, at: 0, 1, 0, in: sprout)
            for k in [-1.0, 1.0] { m.block(3 + form, 1, 2 + form, c.accent, at: k * (1.7 + CGFloat(form) * 0.5), 2.4, 0, in: sprout).eulerAngles.z = k * 0.35 }
            if form == 1 { _ = m.block(2, 2, 2, 0xFFB7D0, at: 0, 3.6, 0, in: sprout) }
            if beast { for k in [-1.0, 1.0] {   // antlers of old wood
                m.block(1, 7, 1, 0x5A3D22, at: k * 3.6, 10.5, 1.5, in: head).eulerAngles.z = -k * 0.45
                _ = m.block(3, 1, 1, 0x5A3D22, at: k * 6.2, 11, 1.5, in: head); _ = m.block(2, 2, 2, c.accent, at: k * 7.8, 12, 1.5, in: head)
            } }
        }
        if form >= 1 {
            let mane: UInt32 = [0x4F9A3A, c.accent, c.accent, beast ? c.accent : 0x6B4529][s.index]
            for (x, y) in [(-4.0, 9.0), (4.0, 9.0), (-3.4, 5.6), (3.4, 5.6), (0, 4.4)] where s != .dragon { _ = m.block(beast ? 4 : 3, beast ? 4 : 3, 3, mane, at: x, y, 4, in: torso, noise: 0.16) }
            for (i, z) in [2.5, 0, -2.5].enumerated() {   // a ridge along the back
                let spike = m.block(1 + (beast ? 1 : 0), 2 + form + (i == 1 ? 1 : 0), 2, mane, at: 0, 11 + CGFloat(form) * 0.4, z, in: torso, noise: 0.14)
                spike.eulerAngles.x = -0.35
            }
        }
        if beast, s == .cat || s == .bear { for k in [-1.0, 1.0] {   // crystals on the shoulders
            m.block(2, 6, 2, c.accent, at: k * 4.2, 11, 2, in: torso, noise: 0.2).eulerAngles.z = -k * 0.5
            m.block(1, 4, 1, shade(c.accent, 1.25), at: k * 5, 9.5, -0.5, in: torso, noise: 0.2).eulerAngles.z = -k * 0.8
        } }
        if s == .dragon { for k in [-1.0, 1.0] {
            let pivot = SCNNode(), w = [5, 8, 13][form], h = [4, 6, 9][form]
            let wing = m.box(w, h, 1, seed: 19) { _, x, y in x % 4 == 0 || y == 0 ? shade(c.fur, 0.7) : c.belly }
            wing.position = SCNVector3(k * CGFloat(w) / 2 * px, CGFloat(h) / 2 * px, 0)
            pivot.position = SCNVector3(k * 3 * px, 9 * px, -0.5 * px); pivot.addChildNode(wing)
            torso.addChildNode(pivot); wings.append(pivot)
        } }
        sprout.position = SCNVector3(0, 7 * px, 3 * px)
        head.addChildNode(sprout)
        head.position = SCNVector3(0, 9 * px, 3.5 * px)
        torso.addChildNode(head)

        for (x, z) in [(-2.0, 3.0), (2, 3), (-2, -3), (2, -3)] {
            let pivot = SCNNode(), wide = s == .bear || beast ? 3 : 2
            let leg = m.box(wide, 4, wide, seed: 16) { f, x, y in beast && y == 3 && f == 0 && x != 1 ? 0xF4F0E4 : s == .dog && (f == 5 || y >= 2) ? c.belly : c.fur }
            leg.position.y = -2 * px; pivot.position = SCNVector3(x * px, 4 * px, z * px)
            pivot.addChildNode(leg); torso.addChildNode(pivot); legs.append(pivot)
        }
        switch s {
        case .dog: let n = m.box(2 + form / 2, 5 + form, 2 + form / 2, seed: 17) { f, _, y in f == 4 || y < 2 ? c.belly : c.fur }; n.position.y = 2 * px; tail.addChildNode(n)
        case .cat:
            for k in beast ? [-1.0, 1.0] : [0.0] { let n = m.box(1 + form / 2, 9, 1 + form / 2, seed: 17) { _, _, y in y < 2 ? c.accent : c.fur }; n.position = SCNVector3(k * 1.6 * px, 4 * px, 0); n.eulerAngles.z = -k * 0.3; tail.addChildNode(n) }
        case .dragon:
            _ = m.block(3, 8 + form * 2, 2, c.fur, at: 0, 3 + CGFloat(form), 0, in: tail); _ = m.block(4 + form, 3, 1, c.accent, at: 0, 8 + CGFloat(form) * 2, 0, in: tail)
        case .bear: _ = m.block(2, 2, 2, c.fur, at: 0, 0, 0, in: tail)
        }
        tail.position = SCNVector3(0, 9 * px, -4 * px); tail.eulerAngles.x = s == .dragon ? -1.5 : -0.5
        torso.addChildNode(tail)
        dress(wearing, c)
    }

    private func dress(_ w: Set<String>, _ c: Species.Colors) {
        if w.contains("scarf") {
            _ = mats.block(9, 2, 4, 0xD8362E, at: 0, 8.6, 4, in: torso); _ = mats.block(2, 5, 1, 0xD8362E, at: 2.6, 5.6, 5.6, in: torso); _ = mats.block(2, 1, 1, 0xFFE9D0, at: 2.6, 2.9, 5.6, in: torso)
        }
        if w.contains("saddle") {
            _ = mats.block(8, 1, 5, 0x8A4B25, at: 0, 10.4, -1, in: torso)
            for k in [-1.0, 1.0] { _ = mats.block(2, 4, 4, 0xA9663A, at: k * 4.4, 7.6, -1, in: torso); _ = mats.block(1, 1, 2, 0xF2C14A, at: k * 5.2, 7.6, -1, in: torso) }
        }
        if w.contains("crown") {
            sprout.isHidden = true
            _ = mats.block(7, 2, 7, 0xF6C945, at: 0, 8, 3, in: head)
            for (x, z) in [(-3.0, 0.0), (3, 0), (-3, 6), (3, 6), (0, 6)] { _ = mats.block(1, 2, 1, 0xF6C945, at: x, 10, z, in: head) }
            _ = mats.block(1, 1, 1, 0xE0403A, at: 0, 8, 6.8, in: head)
        }
    }
}

struct Gear {
    enum Place: String { case petNeck, petBack, petHead, hand, head, chest, back }
    let id: String, name: String, level: Int, place: Place, icon: CGImage
    var forPet: Bool { [.petNeck, .petBack, .petHead].contains(place) }
    /// What it does when monsters come.
    var perk: String { ["scarf": "生命 +5%", "woodsword": "攻擊 9", "cap": "被打退少 15%", "saddle": "生命 +10%", "ironchest": "被打退少 30%", "ironsword": "攻擊 15", "gemhelm": "被打退少 25%", "gemchest": "被打退少 50%", "cape": "跑快 15%", "crown": "攻擊 +10%"][id]! }
    static let all: [Gear] = [
        Gear(id: "scarf", name: "紅圍巾", level: 2, place: .petNeck, icon: Sprite.make(["..........", ".RRRRRRRR.", "RRRRRRRRRR", ".RRRRRRRR.", "......RRR.", "......RRR.", "......RRR.", "......WWW.", "......RRR."])),
        Gear(id: "woodsword", name: "木劍", level: 2, place: .hand, icon: Sprite.make(["........LL", ".......LLL", "......LLL.", ".....LLL..", "B...LLL...", "BB.LLL....", ".BBLL.....", "..BB......", ".B.BB.....", "B........."])),
        Gear(id: "cap", name: "皮革帽", level: 3, place: .head, icon: Sprite.make(["...LLLL...", "..LLLLLL..", ".LLLLLLLL.", ".LLLLLLLL.", "BBBBBBBBBB", "B........B"])),
        Gear(id: "saddle", name: "冒險鞍袋", level: 4, place: .petBack, icon: Sprite.make([".BBBBBBBB.", "BBBBBBBBBB", "LLL....LLL", "LLL....LLL", "LYL....LYL", "LLL....LLL", "LLL....LLL"])),
        Gear(id: "ironchest", name: "鐵胸甲", level: 5, place: .chest, icon: Sprite.make(["XX......XX", "XXXX..XXXX", "XXXXXXXXXX", "XXZZXXXXXX", ".XZXXXXXX.", ".XXXXXXXX.", ".XXXXXXXX.", ".XXXXXXXX."])),
        Gear(id: "ironsword", name: "鐵劍", level: 6, place: .hand, icon: Sprite.make(["........ZZ", ".......ZXZ", "......ZXZ.", ".....ZXZ..", "S...ZXZ...", "SS.ZXZ....", ".SSXZ.....", "..SS......", ".B.SS.....", "B........."])),
        Gear(id: "gemhelm", name: "藍晶頭盔", level: 7, place: .head, icon: Sprite.make(["..CCCCCC..", ".CWCCCCCC.", "CCWCCCCCCC", "CCCCCCCCCC", "CCC....CCC", "CC......CC", "CC......CC"])),
        Gear(id: "gemchest", name: "藍晶胸甲", level: 8, place: .chest, icon: Sprite.make(["CC......CC", "CCCC..CCCC", "CCCCCCCCCC", "CCWWCCCCCC", ".CWCCCCCC.", ".CCCCCCCC.", ".CCCCCCCC.", ".CCCCCCCC."])),
        Gear(id: "cape", name: "英雄披風", level: 9, place: .back, icon: Sprite.make(["..YYYYYY..", "..RRRRRR..", ".RRRRRRRR.", ".RRRRRRRR.", ".RRRRRRRR.", "RRRRRRRRRR", "RRRRRRRRRR", "RRR.RR.RRR"])),
        Gear(id: "crown", name: "魔獸王冠", level: 10, place: .petHead, icon: Sprite.make(["Y...YY...Y", "YY..YY..YY", "YYYYYYYYYY", "YYRYYYYRYY", "YYYYYYYYYY", "YYYYYYYYYY"])),
    ]
}
