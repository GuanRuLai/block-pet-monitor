import AppKit

/// What an attack looks and sounds like.
enum Fx: String, CaseIterable { case bite, claw, roar, vine, shield, heal, fire, wind, meteor, ice, quake, shadow, poison, rock, soul, dark }

/// One thing a fighter can do. Pets and monsters are built from the same parts.
struct Skill {
    let id: String, name: String, text: String, level: Int, cooldown: CGFloat, range: CGFloat, fx: Fx
    /// Damage as a multiple of the fighter's attack, dealt `hits` times, to everything within `area` of the target (or of the fighter when range is 0).
    var power: CGFloat = 0, hits = 1, area: CGFloat = 0
    /// Seconds of standing still, seconds of half speed, damage over the next 3 seconds, distance thrown back.
    var stun: CGFloat = 0, slow: CGFloat = 0, burn: CGFloat = 0, push: CGFloat = 0
    /// Shares of full health, and the share of damage given back as health.
    var shield: CGFloat = 0, heal: CGFloat = 0, drain: CGFloat = 0
    /// Seconds of dodging, of being out of reach, of returning damage, of having a double.
    var dodge: CGFloat = 0, hover: CGFloat = 0, reflect: CGFloat = 0, clone: CGFloat = 0
    /// Always on: the share of damage that gets through.
    var armor: CGFloat = 1
    var dash = false, flies = false, summon = 0
    var passive: Bool { armor < 1 }
    var onSelf: Bool { power == 0 && burn == 0 && stun == 0 && slow == 0 && !passive }
}

extension Species {
    /// One more way to fight at levels 1, 2, 4, 6, 8 and 10.
    var skills: [Skill] {
        switch self {
        case .dog: return [
            Skill(id: "bite", name: "咬擊", text: "撲上去咬一口", level: 1, cooldown: 0.9, range: 0.75, fx: .bite, power: 1),
            Skill(id: "bark", name: "震懾吠叫", text: "附近怪物嚇到不能動", level: 2, cooldown: 9, range: 0, fx: .roar, power: 0.4, area: 2, stun: 1.4),
            Skill(id: "vine", name: "藤蔓纏繞", text: "變慢並持續受傷", level: 4, cooldown: 8, range: 2.6, fx: .vine, power: 0.8, area: 0.9, slow: 3, burn: 0.9),
            Skill(id: "ward", name: "古木護盾", text: "擋下一大段傷害", level: 6, cooldown: 13, range: 0, fx: .shield, shield: 0.28),
            Skill(id: "mend", name: "森林治癒", text: "受傷時回復生命", level: 8, cooldown: 15, range: 0, fx: .heal, heal: 0.33),
            Skill(id: "wrath", name: "萬木天怒", text: "全場荊棘，重傷並定身", level: 10, cooldown: 14, range: 0, fx: .vine, power: 2.6, area: 3.4, stun: 1)]
        case .cat: return [
            Skill(id: "claw", name: "爪擊", text: "又快又容易爆擊", level: 1, cooldown: 0.65, range: 0.7, fx: .claw, power: 0.78),
            Skill(id: "blink", name: "影步", text: "瞬移到怪物身後重擊", level: 2, cooldown: 6, range: 3.6, fx: .shadow, power: 1.7, dash: true),
            Skill(id: "veil", name: "殘影", text: "短時間閃掉多數攻擊", level: 4, cooldown: 11, range: 0, fx: .shadow, dodge: 3.5),
            Skill(id: "twin", name: "暗影分身", text: "叫出分身一起打", level: 6, cooldown: 14, range: 0, fx: .shadow, clone: 6),
            Skill(id: "leech", name: "吸血爪", text: "造成的傷害變成生命", level: 8, cooldown: 7, range: 0.8, fx: .claw, power: 1.6, drain: 0.8),
            Skill(id: "night", name: "永夜斬", text: "對全場連斬四次", level: 10, cooldown: 13, range: 0, fx: .dark, power: 0.8, hits: 4, area: 3.2)]
        case .dragon: return [
            Skill(id: "spark", name: "火花彈", text: "從遠處吐火球", level: 1, cooldown: 1.1, range: 2.6, fx: .fire, power: 1, flies: true),
            Skill(id: "gust", name: "振翅狂風", text: "把靠近的怪物吹開", level: 2, cooldown: 8, range: 0, fx: .wind, power: 0.5, area: 1.7, push: 1.6),
            Skill(id: "dive", name: "俯衝", text: "從空中撞進怪物群", level: 4, cooldown: 7, range: 3.4, fx: .fire, power: 1.7, area: 0.7, dash: true),
            Skill(id: "breath", name: "烈焰吐息", text: "一片火海持續燃燒", level: 6, cooldown: 9, range: 1.9, fx: .fire, power: 1.4, area: 1.1, burn: 2),
            Skill(id: "soar", name: "高空盤旋", text: "飛高喘口氣，近身攻擊打不到", level: 8, cooldown: 14, range: 0, fx: .wind, heal: 0.14, hover: 5),
            Skill(id: "meteor", name: "流星火雨", text: "全場落下火流星", level: 10, cooldown: 14, range: 3.6, fx: .meteor, power: 3, area: 3.2, burn: 1.8)]
        case .bear: return [
            Skill(id: "paw", name: "熊掌", text: "慢但很重的一掌", level: 1, cooldown: 1.15, range: 0.8, fx: .claw, power: 1.2),
            Skill(id: "hide", name: "厚皮", text: "受到的傷害永久減少", level: 2, cooldown: 0, range: 0, fx: .shield, armor: 0.82),
            Skill(id: "quake", name: "震地", text: "震暈身邊的怪物", level: 4, cooldown: 9, range: 0, fx: .quake, power: 1, area: 1.7, stun: 1.1),
            Skill(id: "frost", name: "冰霜吐息", text: "凍傷並大幅減速", level: 6, cooldown: 9, range: 2, fx: .ice, power: 1.2, area: 1.1, slow: 4, burn: 0.6),
            Skill(id: "mirror", name: "冰甲反擊", text: "護盾加反彈傷害", level: 8, cooldown: 14, range: 0, fx: .ice, shield: 0.18, reflect: 5),
            Skill(id: "blizzard", name: "暴風雪", text: "全場凍結", level: 10, cooldown: 15, range: 0, fx: .ice, power: 2.7, area: 3.4, stun: 1.6, slow: 4)]
        }
    }
    /// Health, attack, speed and chance of a critical hit, relative to the ordinary.
    var build: (hp: CGFloat, atk: CGFloat, speed: CGFloat, crit: Double) { [(1.05, 1, 1.5, 0.1), (0.92, 1.08, 2, 0.25), (1.04, 1.12, 1.6, 0.1), (1.2, 0.95, 1.25, 0.08)][index] }
}

enum Foe: String, CaseIterable {
    case shroom, golem, wisp, boss
    var index: Int { Self.allCases.firstIndex(of: self)! }
    /// The same three stages as the pets, at the same levels.
    var forms: [String] { [["小毒菇", "毒菇戰士", "腐沼菇王"], ["碎石怪", "岩石巨怪", "熔岩巨像"], ["小幽火", "幽火燈靈", "冥火惡靈"], ["深淵魔王", "深淵魔王", "深淵魔王"]][index] }
    var build: (hp: CGFloat, atk: CGFloat, speed: CGFloat, crit: Double) { [(1, 1, 1.15, 0.08), (1.3, 1.1, 0.8, 0.05), (0.75, 1, 1.1, 0.1), (3.1, 1.2, 1, 0.1)][index] }
    var skills: [Skill] {
        switch self {
        case .shroom: return [
            Skill(id: "bump", name: "撞擊", text: "", level: 1, cooldown: 1.3, range: 0.6, fx: .bite, power: 1),
            Skill(id: "spore", name: "毒孢子", text: "", level: 3, cooldown: 9, range: 1.6, fx: .poison, area: 1, burn: 1.4),
            Skill(id: "burst", name: "孢子爆發", text: "", level: 6, cooldown: 12, range: 0, fx: .poison, power: 1.3, area: 1.5, burn: 0.6)]
        case .golem: return [
            Skill(id: "fist", name: "石拳", text: "", level: 1, cooldown: 1.8, range: 0.75, fx: .rock, power: 1.4),
            Skill(id: "slam", name: "重踏", text: "", level: 3, cooldown: 10, range: 0, fx: .quake, power: 0.9, area: 1.3, stun: 0.6),
            Skill(id: "magma", name: "熔岩外殼", text: "", level: 6, cooldown: 14, range: 0, fx: .shield, shield: 0.25)]
        case .wisp: return [
            Skill(id: "orb", name: "幽火彈", text: "", level: 1, cooldown: 1.7, range: 2.3, fx: .soul, power: 0.95, flies: true),
            Skill(id: "chill", name: "寒焰", text: "", level: 3, cooldown: 9, range: 2.3, fx: .soul, power: 0.7, slow: 2.5, flies: true),
            Skill(id: "siphon", name: "吸魂", text: "", level: 6, cooldown: 10, range: 2, fx: .soul, power: 1, drain: 1)]
        case .boss: return [
            Skill(id: "cleave", name: "暗影斬", text: "", level: 1, cooldown: 1.5, range: 1.1, fx: .dark, power: 1, area: 0.6),
            Skill(id: "howl", name: "魔王咆哮", text: "", level: 1, cooldown: 12, range: 0, fx: .roar, power: 0.4, area: 2.2, stun: 0.8),
            Skill(id: "bolt", name: "暗影彈", text: "", level: 1, cooldown: 6, range: 3.6, fx: .dark, power: 1.1, flies: true),
            Skill(id: "abyss", name: "深淵裂隙", text: "", level: 1, cooldown: 13, range: 3, fx: .dark, power: 1.6, area: 1.5),
            Skill(id: "call", name: "召喚手下", text: "", level: 1, cooldown: 24, range: 0, fx: .dark, summon: 1)]
        }
    }
}

/// One raid in a cycle of seven. After the boss the cycle starts over.
struct Wave {
    let number: Int, level: Int, foes: [Foe]
    static let levels = [1, 2, 3, 5, 6, 8, 10]
    static var last: Int { levels.count }
    var isBoss: Bool { number == Self.last }
    static func make(_ n: Int, _ r: inout RNG) -> Wave {
        let n = min(last, max(1, n)), common: [Foe] = [.shroom, .golem, .wisp]
        if n == last { return Wave(number: n, level: levels[n - 1], foes: [.boss, common[Int(r.next() % 3)]]) }
        let count = [2, 2, 3, 3, 3, 4][n - 1]
        // A mix, starting from a random kind, so no two raids look the same.
        let from = Int(r.next() % 3)
        return Wave(number: n, level: levels[n - 1], foes: (0..<count).map { common[(from + $0) % 3] })
    }
    var reward: Int { isBoss ? 130 : 10 + 6 * level }
}

final class Fighter {
    let id: Int, level: Int, species: Species?, foe: Foe?, skills: [Skill], maxHP: CGFloat, speed: CGFloat, crit: Double, radius: CGFloat
    var atk: CGFloat, hp: CGFloat, at: CGPoint, yaw: CGFloat = 0
    var mine: Bool { species != nil }
    var isClone = false, life: CGFloat = .infinity
    var tier: Int { Species.form(level: level) }
    var alive: Bool { hp > 0 && life > 0 }
    var stun: CGFloat = 0, slow: CGFloat = 0, burnT: CGFloat = 0, burnRate: CGFloat = 0, shield: CGFloat = 0, dodge: CGFloat = 0, hover: CGFloat = 0, reflect: CGFloat = 0
    /// Seconds it goes after the player instead of the pet.
    var angry: CGFloat = 0, calm: CGFloat = 0
    var ready: [String: CGFloat] = [:], busy: CGFloat = 0, pause: CGFloat = 1.2, push = CGPoint.zero
    /// For drawing: seconds since the last blow given and taken.
    var sinceAct: CGFloat = 9, sinceHurt: CGFloat = 9, moving = false
    fileprivate var burnTick: CGFloat = 0
    var armor: CGFloat { skills.reduce(1) { $0 * $1.armor } }
    var name: String { foe?.forms[tier] ?? "" }

    static func health(_ l: Int) -> CGFloat { (85 + 31 * CGFloat(l - 1)) * [1, 1.15, 1.35][Species.form(level: l)] }
    static func attack(_ l: Int) -> CGFloat { (8 + 2.4 * CGFloat(l - 1)) * [1, 1.1, 1.25][Species.form(level: l)] }

    init(pet s: Species, level l: Int, hpBonus: CGFloat = 0, atkBonus: CGFloat = 0) {
        id = 0; level = l; species = s; foe = nil; skills = s.skills.filter { $0.level <= l }
        let b = s.build
        maxHP = (Self.health(l) * b.hp * (1 + hpBonus)).rounded(); hp = maxHP; atk = Self.attack(l) * b.atk * (1 + atkBonus)
        speed = b.speed; crit = b.crit; radius = [0.42, 0.52, 0.62][Species.form(level: l)]; at = CGPoint(x: 0, y: 0.1)
    }
    init(foe f: Foe, level l: Int, id: Int, among n: Int, at p: CGPoint) {
        self.id = id; level = l; species = nil; foe = f; skills = f.skills.filter { $0.level <= l }
        let b = f.build, share: (CGFloat, CGFloat) = f == .boss ? (0.8, 0.41) : n >= 4 ? (0.46, 0.35) : n == 3 ? (0.56, 0.38) : (0.7, 0.56)
        maxHP = (Self.health(l) * b.hp * share.0).rounded(); hp = maxHP; atk = Self.attack(l) * b.atk * share.1
        speed = b.speed; crit = b.crit; radius = f == .boss ? 0.68 : [0.32, 0.4, 0.48][Species.form(level: l)]; at = p
    }
    init(cloneOf f: Fighter, id: Int, life: CGFloat) {
        self.id = id; level = f.level; species = f.species; foe = nil; skills = Array(f.skills.prefix(1))
        maxHP = f.maxHP * 0.4; hp = maxHP; atk = f.atk * 0.6; speed = f.speed; crit = f.crit; radius = f.radius
        at = CGPoint(x: f.at.x + 0.6, y: f.at.y - 0.3); isClone = true; self.life = life
    }
}

/// The rules of a fight. Knows nothing about drawing, so the same code runs on screen, behind a hidden panel, and in the balance test.
final class Battle {
    enum Event {
        case used(Fighter, Skill, CGPoint), shot(Fighter, CGPoint, Skill, CGFloat)
        case hit(Fighter, Int, crit: Bool), missed(Fighter), healed(Fighter, Int), blocked(Fighter)
        case died(Fighter), joined(Fighter), gone(Fighter), playerHit(Fighter)
    }
    enum Outcome { case won, lost }
    let pet: Fighter, wave: Wave
    private(set) var others: [Fighter] = [], outcome: Outcome?, time: CGFloat = 0
    /// Where the player is, in the same coordinates; nil when nobody is watching.
    var player: CGPoint?
    var events: [Event] = []
    private var rng: RNG, later: [(CGFloat, () -> Void)] = [], nextID = 1
    /// How far monsters may come toward the viewer.
    var near: CGFloat = 1.3
    var foes: [Fighter] { others.filter { !$0.mine && $0.alive } }
    var fighters: [Fighter] { [pet] + others }

    init(pet: Fighter, wave: Wave, seed: UInt64) {
        self.pet = pet; self.wave = wave; rng = RNG(seed)
        for (i, f) in wave.foes.enumerated() {
            let side: CGFloat = i % 2 == 0 ? 1 : -1
            let l = wave.isBoss && f != .boss ? 6 : wave.level
            add(f, l, among: wave.foes.count, at: CGPoint(x: side * (3.2 + 0.35 * CGFloat(i)), y: -0.9 + 0.5 * CGFloat(i)))
        }
    }
    private func add(_ f: Foe, _ l: Int, among n: Int, at p: CGPoint) {
        let x = Fighter(foe: f, level: l, id: nextID, among: n, at: p); nextID += 1
        x.pause = 0.6 + rng.unit() * 0.6
        others.append(x); events.append(.joined(x))
    }
    private func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
    private func enemies(of f: Fighter) -> [Fighter] { f.mine ? foes : fighters.filter { $0.mine && $0.alive } }

    func tick(_ dt: CGFloat) {
        guard outcome == nil else { return }
        time += dt
        for i in later.indices { later[i].0 -= dt }
        let due = later.filter { $0.0 <= 0 }
        later.removeAll { $0.0 <= 0 }
        for d in due { d.1() }
        for f in fighters where f.alive { advance(f, dt) }
        separate()
        for f in others where !f.alive && f.isClone { events.append(.gone(f)) }
        others.removeAll { !$0.alive }
        if !pet.alive { outcome = .lost } else if foes.isEmpty { outcome = .won }
    }

    private func advance(_ f: Fighter, _ dt: CGFloat) {
        func down(_ v: inout CGFloat) { v = max(0, v - dt) }
        down(&f.stun); down(&f.slow); down(&f.dodge); down(&f.hover); down(&f.reflect); down(&f.angry); down(&f.calm); down(&f.busy); down(&f.pause)
        for k in f.ready.keys { f.ready[k]! -= dt }
        f.life -= dt; f.sinceAct += dt; f.sinceHurt += dt; f.moving = false
        if f.burnT > 0 {
            f.burnT -= dt; f.burnTick += dt
            if f.burnTick >= 0.5 { f.burnTick = 0; hurt(f, f.burnRate * 0.5, by: nil, melee: false) }
        }
        f.at.x += f.push.x * dt; f.at.y += f.push.y * dt
        let fade = exp(-6 * dt); f.push.x *= fade; f.push.y *= fade
        if !f.mine, f.angry == 0, time > 2 {   // nobody snipes from where the pet cannot go
            if abs(f.at.x) > 2 { f.at.x -= (f.at.x > 0 ? 1 : -1) * min(abs(f.at.x) - 2, 1.4 * dt) }
            if f.at.y > 1.1 { f.at.y -= min(f.at.y - 1.1, 1.4 * dt) }
        }
        guard f.alive, f.stun == 0 else { return }
        if !f.mine, f.calm == 0, let p = player, dist(p, f.at) < 1.3 { provoke(f) }   // whoever stands in the way gets hit
        if !f.mine, f.angry > 0, let p = player { chasePlayer(f, p, dt); return }
        guard let target = enemies(of: f).min(by: { dist($0.at, f.at) + ($0.isClone ? -0.4 : 0) < dist($1.at, f.at) + ($1.isClone ? -0.4 : 0) }) else { return }
        face(f, target.at, dt)
        guard f.busy == 0 else { return }
        // Newest tricks first, a moment apart; the basic attack fills the gaps.
        if f.pause == 0, let s = f.skills.dropFirst().reversed().first(where: { usable($0, f, target) }) { use(s, f, target); f.pause = f.mine ? 1.5 : 2.4; return }
        let basic = f.skills[0], d = dist(f.at, target.at)
        if d <= reach(basic, f, target) { if f.ready[basic.id, default: 0] <= 0 { use(basic, f, target) }; return }
        walk(f, target.at, dt)
    }
    private func reach(_ s: Skill, _ f: Fighter, _ t: Fighter) -> CGFloat { s.range + (s.flies ? 0 : f.radius * 0.5 + t.radius * 0.8) }
    private func usable(_ s: Skill, _ f: Fighter, _ t: Fighter) -> Bool {
        guard !s.passive, f.ready[s.id, default: 0] <= 0 else { return false }
        let d = dist(f.at, t.at)
        if s.summon > 0 { return f.hp < f.maxHP * 0.7 && foes.count < 3 }
        if s.heal > 0 { return f.hp < f.maxHP * 0.65 }
        if s.onSelf { return d < 2.2 && f.hp < f.maxHP * 0.92 }
        if s.range == 0 { let n = enemies(of: f).filter { dist($0.at, f.at) <= s.area + $0.radius }.count; return n >= min(2, enemies(of: f).count) }
        return d <= reach(s, f, t)
    }
    private func face(_ f: Fighter, _ p: CGPoint, _ dt: CGFloat) {
        let to = atan2(p.x - f.at.x, p.y - f.at.y), d = to - f.yaw
        f.yaw += atan2(sin(d), cos(d)) * (1 - exp(-10 * dt))
    }
    private func walk(_ f: Fighter, _ p: CGPoint, _ dt: CGFloat) {
        let d = max(0.01, dist(f.at, p)), v = f.speed * (f.slow > 0 ? 0.45 : 1) * dt
        f.at.x += (p.x - f.at.x) / d * min(v, d); f.at.y += (p.y - f.at.y) / d * min(v, d); f.moving = true
    }
    /// The player cannot be hurt, only knocked about.
    private func chasePlayer(_ f: Fighter, _ p: CGPoint, _ dt: CGFloat) {
        face(f, p, dt)
        let basic = f.skills[0], inFront = CGPoint(x: p.x, y: min(p.y, near))
        guard f.busy == 0 else { return }
        if dist(f.at, p) <= basic.range + 0.5 || dist(f.at, inFront) < 0.35 || (basic.flies && dist(f.at, p) <= basic.range + 0.6) {
            guard f.ready[basic.id, default: 0] <= 0 else { return }
            f.ready[basic.id] = basic.cooldown; f.busy = 0.4; f.sinceAct = 0
            events.append(.used(f, basic, p))
            let t: CGFloat = basic.flies ? 0.45 : 0.18
            if basic.flies { events.append(.shot(f, p, basic, t)) }
            later.append((t, { [weak self, weak f] in if let self, let f, f.alive, self.player != nil { self.events.append(.playerHit(f)) } }))
        } else { walk(f, inFront, dt) }
    }
    private func separate() {
        let all = fighters.filter(\.alive)
        for i in all.indices { for j in all.indices where j > i {
            let a = all[i], b = all[j], d = max(0.01, dist(a.at, b.at)), gap = (a.radius + b.radius) * 0.95 - d
            guard gap > 0 else { continue }
            let x = (a.at.x - b.at.x) / d * gap / 2, y = (a.at.y - b.at.y) / d * gap / 2
            a.at.x += x; a.at.y += y; b.at.x -= x; b.at.y -= y
        } }
        for f in all {
            let w: CGFloat = f.mine ? 1.3 : 4.8
            f.at.x = max(-w, min(w, f.at.x)); f.at.y = max(f.at.x > 0.2 ? -0.7 : -1.3, min(f.mine ? 0.9 : max(near, 0.9), f.at.y))
        }
    }

    private func use(_ s: Skill, _ f: Fighter, _ t: Fighter) {
        f.ready[s.id] = s.cooldown; f.busy = s.onSelf ? 0.25 : 0.38; f.sinceAct = 0
        events.append(.used(f, s, s.range == 0 ? f.at : t.at))
        if s.shield > 0 { f.shield = max(f.shield, f.maxHP * s.shield) }
        if s.heal > 0 { mend(f, f.maxHP * s.heal) }
        f.dodge = max(f.dodge, s.dodge); f.hover = max(f.hover, s.hover); f.reflect = max(f.reflect, s.reflect)
        if s.clone > 0 { let c = Fighter(cloneOf: f, id: nextID, life: s.clone); nextID += 1; others.append(c); events.append(.joined(c)) }
        for _ in 0..<s.summon { add([.shroom, .golem, .wisp][Int(rng.next() % 3)], 6, among: 4, at: CGPoint(x: f.at.x > 0 ? 3.2 : -3.2, y: -0.6)) }
        if s.onSelf { return }
        if s.dash {
            let d = max(0.01, dist(f.at, t.at)), gap = f.radius + t.radius
            f.at = CGPoint(x: t.at.x + (t.at.x - f.at.x) / d * gap, y: t.at.y + (t.at.y - f.at.y) / d * gap); f.yaw += .pi
        }
        var wait: CGFloat = 0.16
        if s.flies { wait = max(0.15, dist(f.at, t.at) / 5); events.append(.shot(f, t.at, s, wait)) }
        for i in 0..<s.hits { later.append((wait + CGFloat(i) * 0.16, { [weak self, weak f, weak t] in if let self, let f, let t { self.land(s, f, t) } })) }
    }
    private func land(_ s: Skill, _ f: Fighter, _ t: Fighter) {
        guard f.hp > 0 else { return }
        let c = s.range == 0 ? f.at : t.at
        let who = s.area > 0 ? enemies(of: f).filter { dist($0.at, c) <= s.area + $0.radius } : t.alive ? [t] : []
        for v in who {
            let crit = rng.unit() < f.crit
            var took = true
            if s.power > 0 {
                let n = f.atk * s.power * (0.85 + 0.3 * rng.unit()) * (crit ? 1.6 : 1) * (1 + time / 90)   // long fights heat up, so every one ends
                let dealt = hurt(v, n, by: f, melee: !s.flies && s.range <= 1.2, crit: crit)
                took = dealt != nil
                if s.drain > 0, let d = dealt { mend(f, d * s.drain) }
            }
            guard took, v.alive else { continue }
            let firm: CGFloat = v.foe == .boss ? 0.4 : 1
            v.stun = max(v.stun, s.stun * firm); v.slow = max(v.slow, s.slow)
            if s.burn > 0 { v.burnRate = max(v.burnT > 0 ? v.burnRate : 0, f.atk * s.burn / 3); v.burnT = 3 }
            if s.push > 0 { let d = max(0.01, dist(v.at, f.at)); v.push = CGPoint(x: (v.at.x - f.at.x) / d * s.push * 6 * firm, y: (v.at.y - f.at.y) / d * s.push * 6 * firm) }
        }
    }
    /// Returns the damage done, or nil if it missed.
    @discardableResult
    private func hurt(_ v: Fighter, _ amount: CGFloat, by f: Fighter?, melee: Bool, crit: Bool = false) -> CGFloat? {
        guard v.alive else { return nil }
        if f != nil, (v.hover > 0 && melee) || (v.dodge > 0 && rng.unit() < 0.65) { events.append(.missed(v)); return nil }
        var n = amount * v.armor
        if v.reflect > 0, let f, melee { hurt(f, n * 0.5, by: nil, melee: false) }
        if v.shield > 0 { let s = min(v.shield, n); v.shield -= s; n -= s; if n < 0.5 { events.append(.blocked(v)); return 0 } }
        v.hp -= n
        // A pet at the highest level cannot be beaten, whatever it faces.
        if v === pet, v.level >= PetSave.topLevel { v.hp = max(1, v.hp) }
        v.sinceHurt = 0
        events.append(.hit(v, max(1, Int(n.rounded())), crit: crit))
        if v.hp <= 0 { v.hp = 0; events.append(.died(v)) }
        return n
    }
    private func mend(_ f: Fighter, _ n: CGFloat) {
        guard f.alive else { return }
        let h = min(f.maxHP - f.hp, n)
        f.hp += h
        if h >= 1 { events.append(.healed(f, Int(h.rounded()))) }
    }

    // MARK: What the player can do

    func strike(_ f: Fighter, _ damage: CGFloat, from p: CGPoint) {
        guard outcome == nil, f.alive else { return }
        let crit = rng.unit() < 0.12
        hurt(f, damage * (0.85 + 0.3 * rng.unit()) * (crit ? 1.6 : 1), by: nil, melee: true, crit: crit)
        provoke(f)
        let d = max(0.01, dist(f.at, p)), k: CGFloat = f.foe == .boss ? 0.6 : 2
        f.push = CGPoint(x: (f.at.x - p.x) / d * k, y: (f.at.y - p.y) / d * k)
    }
    /// It turns on the player for a while, then remembers what it came for.
    private func provoke(_ f: Fighter) { if f.calm == 0 { f.angry = f.foe == .boss ? 2.5 : 3.5; f.calm = f.foe == .boss ? 9 : 7 } }
    func throwBall(at f: Fighter) {
        guard outcome == nil, f.alive else { return }
        hurt(f, 6, by: nil, melee: false); f.stun = max(f.stun, f.foe == .boss ? 0.8 : 2)
    }
    func treat() { if outcome == nil { mend(pet, pet.maxHP * 0.2) } }
}
