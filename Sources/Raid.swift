import AppKit
import SceneKit
import UserNotifications

/// macOS notifications. During the self-test nothing is posted, only written down.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let live: Bool, d: UserDefaults
    private(set) var posted: [(title: String, body: String, sound: Bool)] = []
    /// nil until the user has answered macOS's own question.
    private(set) var allowed: Bool?
    var onOpen: (() -> Void)?, onFallback: ((String, String) -> Void)?
    init(live: Bool, _ d: UserDefaults) { self.live = live; self.d = d; super.init() }
    /// The user's own switch. Off means silence: no notification and no bubble at the menu-bar icon either.
    var on: Bool {
        get { d.object(forKey: "notify") as? Bool ?? true }
        set { d.set(newValue, forKey: "notify"); if newValue { setUp() } else if live { UNUserNotificationCenter.current().removeAllDeliveredNotifications() } }
    }
    func setUp() {
        guard live, on else { return }
        let c = UNUserNotificationCenter.current(); c.delegate = self
        c.requestAuthorization(options: [.alert, .sound]) { _, e in if let e { NSLog("BlockPet notifications: %@", "\(e)") }; self.refresh() }
    }
    func refresh(_ then: (() -> Void)? = nil) {
        guard live else { return }
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let a: Bool? = s.authorizationStatus == .notDetermined ? nil : s.authorizationStatus != .denied
            DispatchQueue.main.async { self.allowed = a; then?() }
        }
    }
    func post(_ title: String, _ body: String, sound: Bool) {
        guard on else { return }
        posted.append((title, body, sound)); if posted.count > 20 { posted.removeFirst() }
        guard live else { return }
        refresh {
            guard self.allowed == true else { self.onFallback?(title, body); return }
            let n = UNMutableNotificationContent(); n.title = title; n.body = body; if sound { n.sound = .default }
            // One at a time: the result replaces the warning.
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "raid", content: n, trigger: nil)) { e in
                if let e { NSLog("BlockPet notifications: %@", "\(e)"); DispatchQueue.main.async { self.onFallback?(title, body) } }
            }
        }
    }
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound, .list] }
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async { await MainActor.run { self.onOpen?() } }
}

/// Decides when monsters come, runs the fight whether or not anyone is watching, and deals with how it ends.
final class Raid {
    enum Phase { case quiet, warning, fight, over }
    enum Pace: String, CaseIterable {
        case often, normal, rare, off
        var title: String { ["常常（約 10 分鐘一次）", "普通（20～45 分鐘一次）", "偶爾（1～2 小時一次）", "關閉侵襲"][Self.allCases.firstIndex(of: self)!] }
        var gap: ClosedRange<Double> { [480...720, 1200...2700, 3600...7200, 3600...7200][Self.allCases.firstIndex(of: self)!] }
    }
    static let notice = 40.0
    private unowned let panel: PanelView
    private let d: UserDefaults, notes: Notifier
    private(set) var phase = Phase.quiet { didSet { onChange?() } }
    /// Seconds until the warning, or until the monsters arrive.
    private(set) var left: Double
    private(set) var next: Wave
    private(set) var battle: Battle?, arena: Arena?
    /// Blows the adventurer has taken and given in this fight.
    private(set) var taken = 0, given = 0
    var onChange: (() -> Void)?
    /// The screen is on and unlocked; otherwise time stands still.
    var awake = true { didSet { if awake != oldValue { last = ProcessInfo.processInfo.systemUptime; schedule() } } }
    /// Somebody can see the panel, which then drives the fight itself.
    var watched = false { didSet { if watched != oldValue { if !watched { arena?.close(); arena = nil; if phase == .over { phase = .quiet } }; schedule() } } }
    private var last = ProcessInfo.processInfo.systemUptime, saved = 0.0, timer: Timer?, activity: NSObjectProtocol?, rng = RNG(UInt64.random(in: 1...UInt64.max / 2))
    private var hitCool: CGFloat = 0, healCool: CGFloat = 0, ballCool: CGFloat = 0, chase: Fighter?, later: [(CGFloat, () -> Void)] = [], overT: CGFloat = 0, red = 0.0
    /// How far the camera stands back, and to which side, to keep the fight in the picture.
    private(set) var wide: CGFloat = 0, pan: CGFloat = 0
    static let healWait: CGFloat = 10, ballWait: CGFloat = 10

    init(_ p: PanelView, _ d: UserDefaults, _ n: Notifier) {
        panel = p; self.d = d; notes = n
        left = d.object(forKey: "raidIn") as? Double ?? 300   // the first one comes after five minutes
        next = Wave(number: 1, level: 1, foes: [])
        next = Wave.make(number, &rng)
    }
    var pace: Pace {
        get { Pace(rawValue: d.string(forKey: "raidPace") ?? "") ?? .normal }
        set { d.set(newValue.rawValue, forKey: "raidPace"); if phase == .quiet { left = newValue == .off ? left : min(left, .random(in: newValue.gap)) }; if newValue == .off, phase == .warning { calm() }; keep(); schedule(); onChange?() }
    }
    private(set) var number: Int { get { min(Wave.last, max(1, d.integer(forKey: "raidWave"))) } set { d.set(newValue, forKey: "raidWave") } }
    private(set) var won: Int { get { d.integer(forKey: "raidWon") } set { d.set(newValue, forKey: "raidWon") } }
    private(set) var lost: Int { get { d.integer(forKey: "raidLost") } set { d.set(newValue, forKey: "raidLost") } }
    private var pet: Pet { panel.pet }
    private func keep() { saved = left; d.set(left, forKey: "raidIn") }

    /// Not while Claude is working, and not in the middle of growing up or a meal.
    private var ready: Bool { pet.job == nil && pet.mode != .dead && (!watched || (!pet.isEvolving && (pet.free || pet.mode == .sleep))) }

    // MARK: Time

    func start() { last = ProcessInfo.processInfo.systemUptime; schedule() }
    private func schedule() {
        timer?.invalidate(); timer = nil
        guard awake, !(phase == .quiet && pace == .off), !(phase == .fight && watched) else { return }
        let wait = phase == .fight ? 0.1 : phase == .quiet ? min(10, max(0.5, left)) : 0.5
        let t = Timer(timeInterval: wait, repeats: false) { [weak self] _ in self?.beat() }
        t.tolerance = wait * 0.2
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    private func beat() {
        let now = ProcessInfo.processInfo.systemUptime, dt = now - last; last = now
        switch phase {
        case .quiet:
            left -= dt
            if abs(saved - left) > 30 { keep() }
            if left <= 0, ready { warn(Self.notice) }
        case .warning:
            left -= dt; onChange?()
            if left <= 0, ready { begin() }
        case .fight:
            if !watched, let b = battle {
                b.player = nil
                var t = min(2, dt)
                while t > 0, b.outcome == nil { b.tick(0.05); t -= 0.05 }
                b.events = []
                if b.outcome != nil { finish() }
            }
        case .over: if !watched { phase = .quiet }
        }
        schedule()
    }
    /// The menu's "now": a short warning, or no more waiting if one is already running.
    func hurry() { if phase == .quiet { if ready { warn(6) } else { panel.say("等我忙完再打！") } } else if phase == .warning { left = min(left, 0.5) } ; last = ProcessInfo.processInfo.systemUptime; schedule() }
    private func warn(_ s: Double) {
        left = s; phase = .warning
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "monster raid")
        let lv = pet.save.level, weak = next.level >= lv + 2
        notes.post(next.isBoss ? "魔王來襲！" : "怪物來襲！第 \(next.number)/\(Wave.last) 波", "\(next.roll) Lv.\(next.level)，\(Int(s)) 秒後到。\(pet.save.name) Lv.\(lv) " + (weak ? "可能打不過，點這裡幫忙或換寵物！" : "準備迎戰，點這裡去幫忙！"), sound: !watched)
        guard watched else { return }
        panel.closeList()
        panel.showToast(Toast(title: next.isBoss ? "魔王來襲！" : "怪物來襲！", text: "Lv.\(next.level) \(next.roll)", icon: Sprite.fiend), now: true)
        panel.say(weak ? "牠們好強…幫幫我！" : "有怪物！看我的\(pet.kind.voice)！")
        Sound.shared.play("alarm", 0.7)
    }
    private func calm() { if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }; phase = .quiet; left = .random(in: pace.gap); keep(); panel.hud.clear(); panel.hud.isHidden = true }

    // MARK: The fight

    private func begin() {
        let w = pet.save.wearing
        let f = Fighter(pet: pet.kind, level: pet.save.level, hpBonus: (w.contains("scarf") ? 0.05 : 0) + (w.contains("saddle") ? 0.1 : 0), atkBonus: w.contains("crown") ? 0.1 : 0)
        if watched { panel.closeList(); if panel.front { panel.setFront(false) } }   // the fight is behind the front camera
        pet.fight(f)
        battle = Battle(pet: f, wave: next, seed: rng.next() >> 1)
        taken = 0; given = 0; hitCool = 0; healCool = 0; ballCool = 0; chase = nil; later = []
        left = 60; keep()   // if the app is closed now, the same wave comes back
        phase = .fight; last = ProcessInfo.processInfo.systemUptime; schedule()
        if watched { Sound.shared.fight(next.isBoss ? "boss" : "battle"); pet.voice(0.8) }
        panel.refreshPet()
    }
    private func finish() {
        guard let b = battle, let o = b.outcome else { return }
        let w = b.wave, name = pet.save.name, before = pet.save.level
        battle = nil; chase = nil; later = []
        // Every raid makes the next one stronger, won or lost, until the boss has been.
        number = w.isBoss ? 1 : w.number + 1
        next = Wave.make(number, &rng)
        left = .random(in: pace.gap); keep()
        if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }
        overT = 0; phase = watched ? .over : .quiet
        Sound.shared.fight(nil)
        let after = w.isBoss ? "怪物重新從 Lv.1 開始" : "下一波 Lv.\(next.level)" + (next.isBoss ? " 魔王" : "")
        if o == .won {
            won += 1; pet.win(w.reward)
            if watched { panel.showToast(Toast(title: "打贏了！＋\(w.reward) 經驗", text: taken > 0 ? "你被打了 \(taken) 下・\(after)" : after, icon: w.isBoss ? Gear.all.last!.icon : Sprite.star), now: true); Sound.shared.play("win", 0.7) }
            else { notes.post(w.isBoss ? "\(name)打倒魔王了！" : "\(name)打贏了！", "得到 \(w.reward) 經驗" + (pet.save.level > before ? "，升到 Lv.\(pet.save.level)" : "") + "。\(after)。", sound: true) }
        } else {
            lost += 1; pet.die(watched: watched)
            if watched { arena?.scatter(); panel.showToast(Toast(title: "\(name)倒下了…", text: "Lv.1 重來・窩變紙箱・裝備還在", icon: Sprite.fiend), now: true); Sound.shared.play("lose", 0.7) }
            else { notes.post("\(name)倒下了…", "從 Lv.\(before) 重生為 Lv.1，\(pet.kind.denWord)也變回紙箱，裝備都還在。\(after)。", sound: true) }
        }
        panel.refreshPet()
    }

    /// Called for every frame while the panel can be seen, before the pet moves.
    func frame(_ dt: CGFloat) {
        let boss = battle?.wave.isBoss ?? (phase == .warning && next.isBoss), live = phase == .fight
        wide += ((live || (phase == .over && overT < 1.6) ? boss ? 1.9 : 0.9 : 0) - wide) * (1 - exp(-3 * dt))
        var middle: CGFloat = 0
        if live, let b = battle { let near = b.foes.map { max(-2.2, min(2.2, $0.at.x)) }; middle = 0.12 + (b.pet.at.x * 2 + near.reduce(0, +)) / CGFloat(near.count + 2) }   // the buttons cover the right edge
        pan += (max(-1.3, min(1.3, middle)) - pan) * (1 - exp(-2.5 * dt))
        red += max(-Double(dt), min(Double(dt), (live || phase == .warning ? boss ? 1 : 0.35 : 0) - red)); panel.world.omen = (red * 8).rounded() / 8
        if phase == .warning {
            panel.hud.isHidden = false
            let s = max(0, Int((left - (ProcessInfo.processInfo.systemUptime - last)).rounded(.up)))
            panel.hud.setStrip(next.isBoss ? "魔王來襲！" : "第 \(next.number)/\(Wave.last) 波怪物 Lv.\(next.level)", note: ready || s > 0 ? "\(s) 秒後到" : "等\(pet.save.name)忙完")
        }
        guard let b = battle, live else { return }
        if arena == nil {
            b.events = []
            arena = Arena(b, world: panel.world, pet: pet, hud: panel.hud); arena!.onPlayerHit = { [weak self] f in self?.struck(by: f) }
            Sound.shared.fight(boss ? "boss" : "battle")
        }
        let me = panel.third ? pet.stage.convertPosition(SCNVector3(panel.player.at.x, 0, panel.player.at.y), from: nil) : SCNVector3(0, 0, 2.2)
        b.player = CGPoint(x: me.x, y: me.z); b.near = panel.third ? 6 : 1.3
        b.tick(dt)
        if panel.third { for f in b.fighters { let w = pet.stage.convertPosition(SCNVector3(f.at.x, 0, f.at.y), to: nil), c = World.clear(CGPoint(x: w.x, y: w.z)); if c.x != w.x || c.y != w.z { let l = pet.stage.convertPosition(SCNVector3(c.x, 0, c.y), from: nil); f.at = CGPoint(x: l.x, y: l.z) } } }   // round the trees
        hitCool = max(0, hitCool - dt); healCool = max(0, healCool - dt); ballCool = max(0, ballCool - dt)
        panel.setCooling(heal: healCool / Self.healWait, ball: ballCool / Self.ballWait)
        for i in later.indices { later[i].0 -= dt }
        let due = later.filter { $0.0 <= 0 }; later.removeAll { $0.0 <= 0 }
        for x in due { x.1() }
        if let f = chase { if !f.alive || panel.player.keys.contains(where: { $0 != " " && $0 != "e" }) { chase = nil } else { attack(f) } }
        let p = b.pet
        panel.hud.setStrip("\(pet.save.name) \(Int(p.hp.rounded(.up)))/\(Int(p.maxHP))", note: boss ? "魔王戰" : "第 \(b.wave.number)/\(Wave.last) 波", part: p.hp / p.maxHP, tint: p.hp > p.maxHP * 0.5 ? 0x58D83A : p.hp > p.maxHP * 0.25 ? 0xF2B52C : 0xF0483A)
        if b.outcome != nil { finish() }
    }
    /// Called after the pet has moved.
    func draw(_ dt: CGFloat) {
        arena?.tick(dt)
        guard phase == .over else { return }
        overT += dt
        if overT > 0.3 { panel.hud.setStrip(nil) }
        if overT > 2 { arena?.close(); arena = nil; phase = .quiet; schedule() }
    }

    // MARK: The adventurer

    private func inWorld(_ f: Fighter) -> CGPoint { let w = pet.stage.convertPosition(SCNVector3(f.at.x, 0, f.at.y), to: nil); return CGPoint(x: w.x, y: w.z) }
    /// Hits a monster, walking up to it first in third person.
    func attack(_ f: Fighter) {
        guard phase == .fight, let b = battle, f.alive else { chase = nil; return }
        let p = panel.player, to = inWorld(f), d = hypot(to.x - p.at.x, to.y - p.at.y), reach = 1.0 + f.radius
        if panel.third, d > reach {
            chase = f; let k = (d - reach * 0.8) / d
            if !p.isSore { p.goal = CGPoint(x: p.at.x + (to.x - p.at.x) * k, y: p.at.y + (to.y - p.at.y) * k) }
            return
        }
        guard hitCool <= 0, !p.isSore else { return }
        chase = nil; hitCool = 0.5
        p.strike(firstPerson: !panel.third, at: panel.third ? to : nil); Sound.shared.play("swing", 0.5)
        later.append((Player.impact, { [weak self] in
            guard let self, self.battle === b, let me = b.player else { return }
            self.given += 1; b.strike(f, p.might, from: me)
        }))
    }
    /// The nearest monster within a few steps (the E key).
    func attackNearest() {
        guard phase == .fight, let b = battle, let me = b.player else { return }
        if let f = b.foes.min(by: { hypot($0.at.x - me.x, $0.at.y - me.y) < hypot($1.at.x - me.x, $1.at.y - me.y) }) { attack(f) }
    }
    private func struck(by f: Fighter) {
        taken += 1; hitCool = max(hitCool, 0.3)
        Sound.shared.play("hurt", 0.6); Sound.shared.play("hit", 0.4)
        panel.hud.ouch()
        let k: CGFloat = f.foe == .boss ? 1.6 : f.foe == .golem ? 1.25 : 1, p = panel.player
        if panel.third { p.knock(from: inWorld(f), k); panel.hud.pop("好痛！", SCNVector3(p.at.x, 1.8, p.at.y), 0xFF9A8A) }
        else { panel.world.shake = max(panel.world.shake, 1.3 * k * p.soft); panel.hud.pop("好痛！", pet.stage.convertPosition(SCNVector3(f.at.x, 1.2, f.at.y), to: nil), 0xFF9A8A, size: 15) }
    }
    /// Throws the pet something to eat, which heals it.
    func treat() {
        guard phase == .fight, let b = battle, let a = arena else { return }
        guard healCool <= 0 else { Sound.shared.play("no", 0.4); return }
        healCool = Self.healWait
        let n = SCNNode(geometry: SCNPlane(width: 0.36, height: 0.36)), m = panel.world.mats.make(Sprite.foods[pet.kind.index], tint: false); m.isDoubleSided = true; n.geometry!.materials = [m]
        throwing(.food, n, a, { SCNVector3(b.pet.at.x, 0.7, b.pet.at.y) }) { [weak self] in if self?.battle === b { b.treat(); Sound.shared.play("mend", 0.5) } }
    }
    /// Throws the ball at the strongest monster, which leaves it dazed.
    func ball() {
        guard phase == .fight, let b = battle, let a = arena else { return }
        guard ballCool <= 0, let f = b.foes.filter({ abs($0.at.x) < 3 }).max(by: { $0.hp < $1.hp }) else { Sound.shared.play("no", 0.4); return }
        ballCool = Self.ballWait
        let n = SCNNode(geometry: SCNBox(width: 0.24, height: 0.24, length: 0.24, chamferRadius: 0)), m = panel.world.mats.make(pixels(4, 4) { _, y in y == 1 || y == 2 ? 0xFFFFFF : 0xE0403A }, tint: false); n.geometry!.materials = [m]
        throwing(.ball, n, a, { a.target(f) }) { [weak self] in if self?.battle === b { b.throwBall(at: f); Sound.shared.play("bounce", 0.6) } }
    }
    private func throwing(_ act: Act, _ n: SCNNode, _ a: Arena, _ to: @escaping () -> SCNVector3, _ then: @escaping () -> Void) {
        let p = panel.player
        p.act(act, food: Sprite.foods[pet.kind.index], firstPerson: !panel.third)
        later.append((Player.release, { [weak self] in
            guard let self else { return }
            Sound.shared.play("throw", 0.5)
            a.shoot(self.pet.stage.convertPosition(p.palm, from: nil), to(), 0.4, [0xFFFFFF], arc: 0.35, node: n)
            self.later.append((0.4, then))
        }))
    }

    // MARK: For the self-test

    func rig(wave: Int? = nil, in s: Double? = nil) { if let wave { number = wave; next = Wave.make(wave, &rng) }; if let s { left = s; last = ProcessInfo.processInfo.systemUptime; schedule() } }
}

extension Wave {
    /// Who is coming, in words.
    var roll: String {
        if isBoss { return "深淵魔王" }
        var seen: [(String, Int)] = []
        for f in foes { let n = f.forms[Species.form(level: level)]; if let i = seen.firstIndex(where: { $0.0 == n }) { seen[i].1 += 1 } else { seen.append((n, 1)) } }
        return seen.map { $0.0 + ($0.1 > 1 ? "×\($0.1)" : "") }.joined(separator: "、")
    }
}
