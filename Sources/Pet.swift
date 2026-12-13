import AppKit
import SceneKit

/// Everything about the pets that survives a restart. Each species has its own name, level and appetite.
final class PetSave {
    let d: UserDefaults
    init(_ d: UserDefaults) { self.d = d }
    /// The dog keeps the names used before there were other pets, so nobody's progress is lost.
    private func key(_ k: String, _ s: Species) -> String { s == .dog ? k : "\(s.rawValue).\(k)" }
    var species: Species { get { Species(rawValue: d.string(forKey: "species") ?? "") ?? .dog } set { d.set(newValue.rawValue, forKey: "species") } }
    func name(_ s: Species) -> String { d.string(forKey: key("name", s)) ?? s.defaultName }
    func xp(_ s: Species) -> Int { d.integer(forKey: key("xp", s)) }
    /// Pets and monsters share the same ten levels.
    static let topLevel = 10
    func level(_ s: Species) -> Int { min(Self.topLevel, Int((Double(xp(s)) / 10).squareRoot()) + 1) }
    static func xp(forLevel l: Int) -> Int { 10 * (l - 1) * (l - 1) }
    var name: String { get { name(species) } set { d.set(newValue, forKey: key("name", species)) } }
    var xp: Int { get { xp(species) } set { d.set(newValue, forKey: key("xp", species)) } }
    var level: Int { level(species) }
    var form: Int { Species.form(level: level) }
    /// 0...100, falling by about 8 an hour whether or not the app is open.
    var fullness: Double {
        get {
            guard let v = d.object(forKey: key("full", species)) as? Double, let t = d.object(forKey: key("fullAt", species)) as? Double else { return 70 }
            return max(0, min(100, v - max(0, Date().timeIntervalSince1970 - t) / 3600 * 8))
        }
        set { d.set(max(0, min(100, newValue)), forKey: key("full", species)); d.set(Date().timeIntervalSince1970, forKey: key("fullAt", species)) }
    }

    /// The role each saved conversation was started with; those without one are not listed.
    private var roles: [String: String] { get { d.dictionary(forKey: "chatRoles") as? [String: String] ?? [:] } set { d.set(newValue, forKey: "chatRoles") } }
    func role(of chat: String) -> Role { roles[chat].flatMap(Role.init) ?? .other }
    func setRole(_ r: Role, of chat: String) { if role(of: chat) != r { roles[chat] = r == .other ? nil : r.rawValue } }

    // MARK: Gear

    /// The highest level any pet has ever reached decides what is unlocked, so a pet that dies takes nothing with it.
    var best: Int { max(d.integer(forKey: "gearLevel"), Species.allCases.map(level).max()!) }
    private var slots: [String: String] { get { d.dictionary(forKey: "gear") as? [String: String] ?? [:] } set { d.set(newValue, forKey: "gear") } }
    var wearing: Set<String> { Set(slots.values) }
    func toggle(_ g: Gear) { slots[g.place.rawValue] = slots[g.place.rawValue] == g.id ? nil : g.id }
    /// Puts on whatever has been unlocked since the last call and returns it.
    func unlock() -> [Gear] {
        let seen = d.integer(forKey: "gearLevel"), now = best
        guard now > seen else { return [] }
        let new = Gear.all.filter { $0.level > seen && $0.level <= now }
        for g in new { slots[g.place.rawValue] = g.id }
        d.set(now, forKey: "gearLevel")
        return new
    }
}

final class Pet {
    enum Mode: String { case idle, walk, happy, toFood, eat, chase, fetch, sleep, work, fly, fight, dead }
    private(set) var mode = Mode.idle
    /// The pet lives in this node's coordinates: the spot in front of the camera, or in front of the player.
    let stage = SCNNode()
    let root = SCNNode()
    let save: PetSave
    var stats = Stats()
    var say: ((String) -> Void)?
    var changed: (() -> Void)?
    var onGear: (([Gear]) -> Void)?
    var onEvolved: ((String) -> Void)?, onReborn: (() -> Void)?
    /// Where the cursor is relative to the pet's head, in points (right, up).
    var gaze: (() -> CGPoint)?
    /// The player's hand: told what to do, and asked where it is (world coordinates) when something leaves it.
    var onHand: ((Act) -> Void)?, hand: (() -> SCNVector3)?
    /// Where the player stands, when there is one to bring the ball back to.
    var owner: (() -> CGPoint?)?
    /// The player is beside the pet rather than behind it, so things are thrown toward the camera.
    var beside = false
    private var loading: Act?, loadT: CGFloat = 0, landing = SCNVector3Zero
    /// Its place to sleep, in the stage's coordinates, and which way it lies; nil when that is out of reach.
    var bed: (() -> (at: CGPoint, yaw: CGFloat)?)?
    /// Asleep, rather than still on the way to bed.
    private(set) var resting = false
    /// True while it follows the player around the meadow.
    var roaming = false

    private let world: World, scene: SCNScene, mats: Materials
    private(set) var body: Body, kind: Species, form: Int
    private let shadow = SCNNode()
    private let held = SCNNode(), bench = SCNNode()
    private var benches: [(Job, SCNNode)] = []
    private(set) var job: Job?
    private let food: SCNNode, ball: SCNNode
    private var foodV = SCNVector3Zero, foodFlying = false, ballV = SCNVector3Zero, ballFlying = false
    private var t: CGFloat = 0, modeT: CGFloat = 0, stride: CGFloat = 0, wait: CGFloat = 3, blinkAt: CGFloat = 2, emitAt: CGFloat = 0, quiet: CGFloat = 0
    private var goal = CGPoint.zero, yaw: CGFloat = 0.35, hy: CGFloat = 0, hp: CGFloat = 0, low: CGFloat = 0, chipAt: CGFloat = 0, benchSize: CGFloat = 0
    private var bits: [(n: SCNNode, v: SCNVector3, life: CGFloat)] = []
    private var evolving: CGFloat = -1, foot = 0
    /// It nods off and wakes up when it feels like it: seconds until each. Nights are for longer sleep.
    private(set) var sleepyIn: CGFloat = 0, wakesIn: CGFloat = 0
    var naps = true
    private var night: Bool { world.hour >= 22 || world.hour < 6 }
    private func freshen() { sleepyIn = night ? .random(in: 60...360) : .random(in: 180...900) }
    private func sleep() { wakesIn = night ? .random(in: 480...1500) : .random(in: 60...420); goal = bed?()?.at ?? goal; set(.sleep) }
    /// For the self-test.
    func rig(sleepyIn a: CGFloat? = nil, wakesIn b: CGFloat? = nil) { if let a { sleepyIn = a; quiet = 100 }; if let b { wakesIn = b } }
    /// Working hard, short of memory, or simply warm by macOS's own reckoning.
    var hot: Bool { stats.cpu > 0.85 || stats.pressure >= 4 || stats.thermal >= 1 }
    var hasBall: Bool { !ball.isHidden || loading == .ball }
    var hasFood: Bool { !food.isHidden || loading == .food }
    var inFlight: Bool { foodFlying || ballFlying }
    var isEvolving: Bool { evolving >= 0 }
    /// Grown pets are bigger; everything measured from the body scales with this.
    var size: CGFloat { [1, 1.18, 1.38][form] }
    /// Free to be swapped, or to follow when the player walks on.
    var free: Bool { [.idle, .walk, .happy, .fly].contains(mode) }
    /// Its part in the current battle, which decides where it stands.
    private(set) var fighter: Fighter?
    private var owed = 0, owedLevels = 0, tilt: CGFloat = 0, flash = false
    var inBattle: Bool { mode == .fight || mode == .dead }
    /// Height above the ground; always 0 for pets without wings.
    private(set) var altitude: CGFloat = 0
    private var hover = true, lapWanted = false, lapFrom: CGFloat = 0, lapWay: CGFloat = 1, bank: CGFloat = 0, bankTo: CGFloat = 0, nose: CGFloat = 0, beat: CGFloat = 0
    private var cruise: CGFloat { [0.4, 0.6, 0.75][form] * (roaming ? 1.35 : 1) }

    init(world: World, save: PetSave) {
        self.world = world; scene = world.scene; mats = world.mats; self.save = save
        kind = save.species; form = save.form
        body = Body(kind, form: form, wearing: save.wearing)
        food = SCNNode(geometry: SCNPlane(width: 0.42, height: 0.42)); food.isHidden = true
        ball = world.mats.box(4, 4, 4, seed: 2, noise: 0.03) { f, _, y in f < 4 && (y == 1 || y == 2) ? 0xFFFFFF : 0xE0403A }
        ball.isHidden = true
        shadow.geometry = SCNPlane(width: 0.62, height: 0.72)
        let sm = mats.make(pixels(8, 8) { x, y in (x == 0 || x == 7) && (y == 0 || y == 7) ? nil : 0x000000 }, tint: false)
        sm.transparency = 0.25; sm.writesToDepthBuffer = false
        shadow.geometry!.materials = [sm]; shadow.eulerAngles.x = -.pi / 2; shadow.position.y = 0.006
        buildWorkshop()
        for n in [root, food, ball, shadow, bench] { stage.addChildNode(n) }
        scene.rootNode.addChildNode(stage)
        rebuild(); freshen()
    }

    // MARK: Model

    /// Builds the current species at its current form, wearing its current gear.
    func rebuild() {
        let carrying = ball.parent === body.head
        held.removeFromParentNode(); body.torso.removeFromParentNode()
        kind = save.species; form = save.form
        if !kind.flies { altitude = 0; bank = 0; nose = 0; lapWanted = false }
        body = Body(kind, form: form, wearing: save.wearing)
        body.mats.setTint(world.light)
        root.addChildNode(body.torso); body.head.addChildNode(held)
        if carrying { body.head.addChildNode(ball) }
        root.scale = SCNVector3(size, size, size)
        let m = mats.make(Sprite.foods[kind.index]); m.isDoubleSided = true
        food.geometry!.materials = [m]
    }
    /// Swaps in another pet. False while this one is in the middle of something.
    func change(to s: Species) -> Bool {
        guard s != kind else { return true }
        guard job == nil, !isEvolving, free || mode == .sleep else { return false }
        save.species = s
        rebuild()
        for _ in 0..<8 { emit(Sprite.star, spread: 0.5, up: 0.8) }
        quiet = 0; freshen(); set(.happy); voice()
        say?("\(s.voice)！我是\(save.name)！")
        return true
    }
    // MARK: Battle

    /// Drops whatever it was doing and faces the monsters.
    func fight(_ f: Fighter) {
        food.isHidden = true; foodFlying = false; ballFlying = false; loading = nil; freshen(); quiet = 0
        ball.isHidden = true
        if isEvolving { evolving = -1; rebuild() }
        f.at = CGPoint(x: max(-1.4, min(1.4, root.position.x)), y: max(-0.9, min(0.7, root.position.z))); f.yaw = yaw
        fighter = f; set(.fight)
    }
    func win(_ xp: Int) {
        fighter = nil; opacity(1); owed += xp
        for _ in 0..<8 { emit(Sprite.star, spread: 0.7, up: 1.1) }
        wait = 4; set(.happy); settle()
    }
    /// Back to level 1. The save changes at once; the body follows when it has finished falling, or now if nobody is looking.
    func die(watched: Bool) {
        fighter = nil; save.xp = 0; save.fullness = max(60, save.fullness); opacity(1)
        if watched { set(.dead) } else { rise() }
    }
    private func rise() {
        tilt = 0; opacity(1); evolving = -1; rebuild()
        root.position.x = max(-0.6, min(0.6, root.position.x)); root.position.z = 0
        for _ in 0..<12 { emit(Sprite.star, spread: 0.7, up: 1.2) }
        set(.happy); say?("我回來了！從 Lv.1 再練\(kind.voice)！"); Sound.shared.play("reborn", 0.7)
        onReborn?(); settle()
    }
    /// Experience earned during a battle counts once it is over.
    private func settle() { let n = owed + (owedLevels > 0 ? save.xp(up: owedLevels) : 0); owed = 0; owedLevels = 0; if n > 0 { reward(n) } else { changed?() } }
    private func opacity(_ v: CGFloat) { if root.opacity != v { root.opacity = v } }

    func voice(_ v: Float = 0.8) { Sound.shared.play((form == 2 ? "big-" : "") + kind.rawValue, v) }

    /// Stands still for a picture.
    func hold() { yaw = 0.45; wait = 60; if free { set(.idle) } }
    /// Moves the stage without moving the pet, so it has to walk after the player.
    func follow(_ o: CGPoint, _ angle: CGFloat) {
        guard free, job == nil else { return }
        let w = stage.convertPosition(root.position, to: nil), before = stage.eulerAngles.y
        stage.position = SCNVector3(o.x, 0, o.y); stage.eulerAngles.y = angle
        let l = stage.convertPosition(w, from: nil)
        root.position.x = l.x; root.position.z = l.z
        yaw += before - angle
    }
    /// Back in front of the fixed camera, bringing along anything in progress.
    func comeHome() {
        stage.position = SCNVector3Zero; stage.eulerAngles.y = 0; roaming = false
        root.position.x = max(-2.3, min(2.3, root.position.x)); root.position.z = max(-1.2, min(1, root.position.z))
    }

    /// A block to work at for each kind of job, and the tool held in the mouth.
    private func buildWorkshop() {
        let ore = mats.box(10, 10, 10, seed: 31, noise: 0.12) { f, x, y in [12, 13, 23, 37, 38, 47, 61, 62, 72, 85, 86].contains((x + f * 3) % 10 + y * 10) ? 0x5FE3E8 : 0x7E7E7E }
        let shelf = mats.box(10, 10, 10, seed: 32, noise: 0.06) { f, x, y in
            f >= 4 || y == 0 || y == 5 || y == 9 ? 0xA97B43 : [0xB5382F, 0x3E6DB0, 0x3E8E4B, 0xD9B13B, 0x7B4AA0][(x * 3 + y / 5 + f) % 5] }
        let table = mats.box(10, 10, 10, seed: 33, noise: 0.08) { f, x, y in
            if f == 4 { return x % 3 == 0 || y % 3 == 0 ? 0x6B4521 : 0xC08A4E }
            return y < 2 ? 0xC08A4E : (x == 2 || x == 7) && y > 3 && y < 8 ? 0x9AA2AA : 0x8A5C2E }
        let globe = mats.box(10, 10, 10, seed: 34, noise: 0.06) { f, x, y in (x * x + y * 3 + f * 7) % 9 < 4 ? 0x5DAA46 : 0x3F86D6 }
        benches = [(.mine, ore), (.read, shelf), (.craft, table), (.explore, globe)]
        for (_, n) in benches { n.position.y = 5 * px; n.isHidden = true; bench.addChildNode(n) }
        bench.eulerAngles.y = -0.5; bench.scale = SCNVector3(0.01, 0.01, 0.01); bench.isHidden = true
        held.geometry = SCNPlane(width: 0.42, height: 0.42)
        held.position = SCNVector3(0, 0.5 * px, 12 * px); held.eulerAngles.y = -.pi / 2; held.isHidden = true
    }

    /// Called as Claude moves between steps; nil when it is done.
    func setJob(_ j: Job?) {
        job = j; quiet = 0
        for (k, n) in benches { n.isHidden = k != j }
        if let j, j != .think, j != .ask {
            let m = heldMaterials[j] ?? { let m = mats.make(Sprite.forJob(j)); m.isDoubleSided = true; heldMaterials[j] = m; return m }()
            held.geometry!.materials = [m]; held.isHidden = false
        } else { held.isHidden = true }
        if j != nil, free || mode == .sleep { startWork() }
        if j == nil, mode == .work { wait = 4; set(.idle) }
    }
    private var heldMaterials: [Job: SCNMaterial] = [:]
    private func startWork() { goal = CGPoint(x: -0.15 * size, y: 0.4); bench.position = SCNVector3(0.15 + 0.57 * size, 0, 0.35); set(.work) }
    func celebrate() {
        for _ in 0..<6 { emit(Sprite.star, spread: 0.5, up: 1) }
        if mode == .idle || mode == .walk || mode == .fly { set(.happy) }
        voice(0.6); reward(8)
    }

    /// For emptying the Trash: whole levels, or a little experience when there are none to give.
    func thank(levels: Int, bits: CGImage = Sprite.paper) {
        for _ in 0..<8 { emit(bits, spread: 0.9, up: 1.3, size: 0.16); emit(Sprite.star, spread: 0.7, up: 1) }
        if inBattle { if levels > 0 { owedLevels += levels } else { owed += 20 }; return }
        wake(); if free { set(.happy) }
        voice(0.6); reward(levels > 0 ? save.xp(up: levels) : 20)
    }

    // MARK: Things the user can do

    private func set(_ m: Mode) { mode = m; modeT = 0; resting = false; emitAt = 0; changed?() }
    private func reward(_ n: Int) {
        if inBattle { owed += n; return }
        let before = save.level
        save.xp += n
        if save.level > before { say?("升級！Lv.\(save.level) \(kind.voice)！"); Sound.shared.play("levelup", 0.7) }
        if save.form > form, !isEvolving { evolving = 0; say?("身體…好燙！要長大了！"); Sound.shared.play("evolve", 0.8) }
        let new = save.unlock()
        if !new.isEmpty { if !isEvolving, new.contains(where: \.forPet) { rebuild() }; onGear?(new) }
        changed?()
    }
    private func wake() { quiet = 0; if mode == .sleep { freshen(); wait = 4; set(.idle) } }

    func pat() {
        if inBattle { if mode == .fight { emit(Sprite.heart, spread: 0.4, up: 0.9); voice(0.5) }; return }
        let wasAsleep = mode == .sleep
        wake()
        for _ in 0..<5 { emit(Sprite.heart, spread: 0.45, up: 0.9) }
        if mode == .idle || mode == .walk { set(.happy); lapWanted = kind.flies }
        voice(); onHand?(.pat)
        if wasAsleep { say?("嗯…早安\(kind.voice)") }
        else if save.fullness < 25 { say?("好舒服…但肚子餓了") }
        else if stats.pressure >= 2 { say?("記憶體好擠，關點程式吧") }
        else {
            let own = [["頭上的芽芽別拔喔", "守衛犬報到！", "森林由我來守護"], ["呼嚕呼嚕…", "影子裡也找得到你", "黑夜都聽我的"], ["再摸就要噴火囉！", "要不要飛一圈？", "烈焰也不會燙到你"], ["抱一個！", "我力氣很大喔", "冰冰的，很舒服吧"]][kind.index][form]
            say?(["嘿嘿，再摸一下！", "最喜歡你了\(kind.voice)！", own, own, "今天也辛苦了！"].randomElement()!)
        }
        reward(1)
    }
    func feed() {
        if inBattle { return }
        wake()
        if hasFood { return }
        if mode == .work { say?("等我忙完這件事！"); return }
        if save.fullness > 92 { say?("吃不下了啦～"); return }
        if mode == .chase || mode == .fetch { say?("等我撿完球！"); return }
        let side: CGFloat = root.position.x > 0 ? -0.95 : 0.95
        landing = SCNVector3(root.position.x + side, 0.22, 0.55)
        goal = CGPoint(x: landing.x - (side > 0 ? 0.42 : -0.42) * size, y: 0.5)
        raise(.food)
        set(.toFood)
    }
    func throwBall() {
        if inBattle { return }
        wake()
        if hasBall { return }
        if mode == .work { say?("先讓我把事情做完！"); return }
        if mode == .toFood || mode == .eat { say?("先讓我吃完！"); return }
        if save.fullness < 8 { say?("沒力氣了…先吃飯"); return }
        ball.removeFromParentNode(); stage.addChildNode(ball)
        let side: CGFloat = root.position.x > 0 ? -1 : 1
        landing = beside ? SCNVector3(.random(in: 0.1...0.7), 2 * px, .random(in: 0.5...0.8)) : SCNVector3(side * .random(in: 0.6...0.9), 2 * px, .random(in: -0.6 ... -0.2))
        raise(.ball)
        say?("球！！"); voice(0.6)
        set(.chase)
    }
    private func raise(_ a: Act) { loading = a; loadT = Player.release; onHand?(a) }
    /// Leaves the hand on a curve that comes down at `landing`.
    private func letGo(_ a: Act) {
        let from = stage.convertPosition(hand?() ?? SCNVector3Zero, from: nil), n = a == .food ? food : ball, time: CGFloat = 0.7
        let v = SCNVector3((landing.x - from.x) / time, (landing.y - from.y) / time + 3.5 * time, (landing.z - from.z) / time)
        n.position = from; n.scale = SCNVector3(0.6, 0.6, 0.6); n.isHidden = false
        if a == .food { foodV = v; foodFlying = true } else { ballV = v; ballFlying = true }
        Sound.shared.play("throw", 0.5)
    }
    func toggleSleep() {
        if mode == .sleep { wake(); say?("睡飽了\(kind.voice)！"); voice(0.5) }
        else if free { sleep(); say?(bed?() == nil ? "晚安…" : "回窩睡覺，晚安…") }
        else { say?(mode == .fight ? "現在不能睡！" : "等一下再睡！") }
    }
    func walk(to w: SCNVector3) {
        guard free else { return }
        let l = stage.convertPosition(w, from: nil), p = CGPoint(x: l.x, y: l.z)
        quiet = 0
        goal = Den.clear(CGPoint(x: min(1.7, max(-1.7, p.x)), y: min(0.9, max(-1.1, p.y))))
        set(.walk)
    }

    // MARK: Frame update

    private func emit(_ img: CGImage, spread: CGFloat, up: CGFloat, size: CGFloat = 0.2, at: SCNVector3? = nil, life: CGFloat = 1.2) {
        guard bits.count < 24 else { return }
        let n = SCNNode(geometry: SCNPlane(width: size, height: size * CGFloat(img.height) / CGFloat(img.width)))
        let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = img
        m.diffuse.magnificationFilter = .nearest; m.diffuse.minificationFilter = .nearest; m.writesToDepthBuffer = false
        n.geometry!.materials = [m]; n.constraints = [SCNBillboardConstraint()]
        let h = at ?? SCNVector3(root.position.x, root.position.y + 1.05 * self.size, root.position.z + 0.35 * self.size)
        n.position = stage.convertPosition(SCNVector3(h.x + .random(in: -spread...spread), h.y + .random(in: -0.1...0.15), h.z), to: nil)
        scene.rootNode.addChildNode(n)
        bits.append((n, SCNVector3(.random(in: -0.15...0.15), up * .random(in: 0.7...1.2), 0), life))
    }

    private func ease(_ a: inout CGFloat, _ b: CGFloat, _ k: CGFloat, _ dt: CGFloat) { a += (b - a) * (1 - exp(-k * dt)) }
    private func turn(_ to: CGFloat, _ dt: CGFloat) {
        let was = yaw
        ease(&yaw, yaw + atan2(sin(to - yaw), cos(to - yaw)), 9, dt)
        bankTo = max(-0.55, min(0.55, (was - yaw) / max(dt, 0.001) * 0.2))
    }
    /// A lap through the air around the middle of the scene.
    private func takeOff() {
        lapFrom = atan2(root.position.z + 0.3, root.position.x + 0.1); lapWay = Bool.random() ? 1 : -1
        set(.fly)
    }
    private var distance: CGFloat { hypot(goal.x - root.position.x, goal.y - root.position.z) }
    /// How high a winged pet wants to be just now. It comes down to eat, sleep, work and pick things up.
    private var wantedAltitude: CGFloat {
        guard kind.flies else { return 0 }
        switch mode {
        case .fly: return cruise * (1.45 + 0.25 * sin(modeT * 2.1))
        case .walk: return cruise
        case .happy: return cruise * 1.1
        case .idle: return hover ? cruise * 0.8 + 0.06 * sin(t * 2.4) : 0
        case .toFood, .chase: return distance > 0.8 || ballFlying || loading != nil ? cruise * 0.8 : 0
        case .fetch: return distance > 0.7 ? cruise * 0.8 : 0.1
        case .fight: return cruise * 0.75 + ((fighter?.hover ?? 0) > 0 ? 0.95 : 0) + 0.05 * sin(t * 3)
        case .sleep: return resting || distance < 0.7 ? 0 : cruise * 0.7
        case .eat, .work, .dead: return 0
        }
    }

    /// Steps toward `goal`; true once there.
    private func step(_ speed: CGFloat, _ dt: CGFloat) -> Bool {
        let dx = goal.x - root.position.x, dz = goal.y - root.position.z, d = hypot(dx, dz)
        if d < 0.04 { return true }
        let s = min(d, speed * dt)
        root.position.x += dx / d * s; root.position.z += dz / d * s
        if roaming {
            let w = stage.convertPosition(root.position, to: nil), c = World.clear(CGPoint(x: w.x, y: w.z))
            if c.x != w.x || c.y != w.z { let l = stage.convertPosition(SCNVector3(c.x, w.y, c.y), from: nil); root.position.x = l.x; root.position.z = l.z }
        }
        stride += speed * dt * 9
        turn(atan2(dx, dz), dt)
        return false
    }

    func tick(_ dt: CGFloat) {
        t += dt; modeT += dt; quiet += dt
        if free { sleepyIn -= dt }
        var moving = false, hop: CGFloat = 0, dip: CGFloat = 0, wag: CGFloat = 5
        switch mode {
        case .idle:
            if job != nil { startWork(); break }
            turn(0.3 * sin(t * 0.2), dt)
            wait -= dt
            if roaming, hypot(root.position.x, root.position.z) > 1.9 || root.position.z > 1.1 || root.position.x < -0.85 { goal = CGPoint(x: .random(in: -0.5...0.6), y: .random(in: -0.6...0.3)); set(.walk) }
            else if naps, !roaming, quiet > 45, sleepyIn <= 0 { say?(["呵啊…睏了，去睡一下", "眼皮好重…晚安", "我去窩裡躺一下"].randomElement()!); sleep() }
            else if wait <= 0, kind.flies, Int.random(in: 0..<5) < 2 { takeOff() }
            else if wait <= 0 { let p = CGPoint(x: roaming ? .random(in: -0.6...0.7) : .random(in: -1.5...1.1), y: .random(in: -0.9...0.6)); goal = roaming ? p : Den.clear(p); set(.walk) }
        case .walk:
            moving = true
            let far = hypot(goal.x - root.position.x, goal.y - root.position.z)
            if step(roaming && far > 1 ? min(3.6, 0.6 + far * 1.2) : 0.8, dt) || modeT > 12 { wait = .random(in: 5...12); hover = Int.random(in: 0..<3) > 0; set(.idle) }
        case .happy:
            turn(0, dt); hop = abs(sin(modeT * 7)) * 0.22; wag = 22
            if modeT > 1.35 { if lapWanted { lapWanted = false; takeOff() } else { wait = 4; hover = true; set(.idle) } }
        case .fly:
            if job != nil { startWork(); break }
            moving = true
            let lap: CGFloat = 4.2, a = lapFrom + lapWay * (0.4 + modeT / lap * 2 * .pi), r: CGFloat = roaming ? 1.3 : 1.15
            goal = CGPoint(x: -0.1 + r * cos(a), y: -0.3 + r * 0.8 * sin(a))
            _ = step(2.3, dt)
            if modeT > lap * 1.2 { wait = .random(in: 4...9); hover = Bool.random(); set(.idle) }
        case .toFood:
            wag = 16; moving = true
            if step(1.5, dt) || modeT > 5, loading == nil, !foodFlying, altitude < 0.12 { set(.eat); Sound.shared.play("eat", 0.7) }
        case .eat:
            turn(atan2(food.position.x - root.position.x, food.position.z - root.position.z), dt)
            dip = 0.55 + 0.2 * sin(modeT * 16); wag = 16
            if modeT > emitAt { emitAt = modeT + 0.16; emit(Sprite.crumb, spread: 0.12, up: 0.5, size: 0.06, at: SCNVector3(food.position.x, 0.2, food.position.z + 0.1), life: 0.4) }
            if modeT > 1.8 {
                food.isHidden = true; emitAt = 0
                save.fullness += 25; say?("好吃！謝謝\(kind.voice)！"); reward(3)
                for _ in 0..<3 { emit(Sprite.heart, spread: 0.35, up: 0.8) }
                set(.happy)
            }
        case .chase:
            wag = 20
            goal = CGPoint(x: min(1.8, max(-1.8, ball.position.x)), y: min(1, max(-1.3, ball.position.z)))
            if modeT > 0.35, loading == nil {
                moving = true
                let near = hypot(goal.x - root.position.x, goal.y - root.position.z) < 0.45 * size
                if near || modeT > 7, !ballFlying, altitude < 0.12 {
                    Sound.shared.play("pop", 0.5)
                    ball.removeFromParentNode(); ball.position = SCNVector3(0, -0.8 * px, 10 * px); body.head.addChildNode(ball)
                    goal = CGPoint(x: 0, y: 0.85)
                    if let o = owner?() {   // right up to the player
                        let l = stage.convertPosition(SCNVector3(o.x, 0, o.y), from: nil), d = max(0.01, hypot(l.x - root.position.x, l.z - root.position.z)), stop = min(d, 0.75 + 0.25 * size)
                        goal = CGPoint(x: l.x - (l.x - root.position.x) / d * stop, y: l.z - (l.z - root.position.z) / d * stop)
                    }
                    set(.fetch)
                } else { _ = step(near ? 0.3 : 2.1, dt) }
            }
        case .fetch:
            moving = true; wag = 22
            if step(1.5, dt) || modeT > 6 {
                turn(0, dt)
                ball.isHidden = true; onHand?(.take); Sound.shared.play("pop", 0.5)
                save.fullness -= 4; say?("撿回來了！再一次？"); reward(5)
                for _ in 0..<3 { emit(Sprite.heart, spread: 0.35, up: 0.8) }
                set(.happy)
            }
        case .work:
            wag = 10
            if modeT < 4, !step(1.6, dt) { moving = true; break }
            let beat = sin(t * 9)
            switch job {
            case .mine, .craft:
                turn(1.25, dt); dip = 0.12 + 0.34 * beat
                if beat > 0.9, t > chipAt { chipAt = t + 0.4
                    Sound.shared.play(job == .mine ? "dig" : "tap", 0.28)
                    for _ in 0..<3 { emit(job == .mine ? Sprite.chip : Sprite.crumb, spread: 0.12, up: 0.7, size: 0.07, at: SCNVector3(0.15 + 0.3 * size, 0.55, 0.65), life: 0.45) } }
            case .read: turn(1.05, dt); dip = 0.1 + 0.06 * sin(t * 2)
            case .explore: turn(0.9 + 0.35 * sin(t * 1.7), dt)
            case .ask:
                turn(0, dt); hop = max(0, sin(t * 6)) * 0.1; wag = 18
                if t > chipAt { chipAt = t + 1; emit(Sprite.bang, spread: 0.05, up: 0.35, size: 0.09, life: 0.9) }
            default:
                turn(0.25, dt)
                if t > chipAt { chipAt = t + 1.1; emit(Sprite.dots, spread: 0.1, up: 0.3, size: 0.24, life: 1) }
            }
        case .fight:
            guard let f = fighter else { set(.idle); break }
            let blow = f.sinceAct < 0.34 ? sin(.pi * f.sinceAct / 0.34) : 0, was = CGPoint(x: root.position.x, y: root.position.z)
            ease(&root.position.x, f.at.x + sin(f.yaw) * blow * 0.3 + (f.sinceHurt < 0.18 ? 0.05 * sin(t * 70) : 0), 22, dt)
            ease(&root.position.z, f.at.y + cos(f.yaw) * blow * 0.3, 22, dt)
            yaw = f.yaw; moving = f.moving; wag = 14; hop = blow * 0.16; dip = f.stun > 0 ? 0.35 : blow * 0.3
            if f.moving { stride += hypot(root.position.x - was.x, root.position.z - was.y) * 9 }
            opacity(f.dodge > 0 ? 0.45 + 0.15 * sin(t * 12) : 1)
        case .dead:
            wag = 0; ease(&tilt, 1.5, 7, dt); dip = 0.3
            opacity(max(0, min(1, (2.1 - modeT) / 0.7)))
            if modeT > 0.9, modeT > emitAt { emitAt = modeT + 0.16; emit(Sprite.star, spread: 0.35, up: 1.1, size: 0.13, at: SCNVector3(root.position.x, 0.4, root.position.z + 0.2)) }
            if modeT > 2.5 { rise() }
        case .sleep:
            if !resting {
                if let b = bed?(), modeT < 8 { goal = b.at; if step(1.2, dt) { resting = true } else { moving = true; break } } else { resting = true }
            }
            turn(bed?()?.yaw ?? 0.55, dt); wag = 0
            wakesIn -= dt
            if naps, wakesIn <= 0 { say?(["早安！睡飽了\(kind.voice)", "伸個懶腰…\(kind.voice)！", "做了個好夢"].randomElement()!); wake(); break }
            if modeT > emitAt { emitAt = modeT + 1.5; emit(Sprite.zed, spread: 0.08, up: 0.4, size: 0.15, at: SCNVector3(root.position.x + 0.3 * size, 0.85 * size, root.position.z + 0.3 * size), life: 2) }
        }
        if ![.sleep, .eat, .work, .fight, .dead].contains(mode) {
            emitAt = min(emitAt, modeT + 0.7)
            if hot, modeT > emitAt { emitAt = modeT + 0.7; emit(Sprite.drop, spread: 0.4, up: 0.35, size: 0.12, life: 0.8) }
            else if !hot { emitAt = 0 }
        }

        // Pose
        let asleep = mode == .sleep && resting
        ease(&low, asleep ? 1 : 0, 6, dt)
        let up = wantedAltitude
        ease(&altitude, up, up > altitude ? 2.6 : 4.5, dt)
        if !kind.flies || altitude < 0.005 { altitude = max(0, kind.flies ? altitude : 0) }
        let air = min(1, altitude / 0.25)   // 0 on the ground, 1 in flight
        ease(&bank, bankTo * air, 5, dt); ease(&nose, moving ? 0.22 * air : 0, 4, dt); bankTo = 0
        if air > 0.5, mode == .happy { hop *= 0.5 }
        root.eulerAngles = SCNVector3(0, yaw, bank + tilt); root.position.y = hop + altitude + 0.2 * size * min(1, tilt)
        let struck = (fighter?.sinceHurt ?? 9) < 0.12
        if struck != flash { flash = struck; body.mats.setTint(struck ? 0xFF6A5E : world.light) }
        if evolving >= 0 {   // spin faster and faster, change, then settle
            let before = evolving
            evolving += dt
            let grow = 1 + 0.1 * sin(evolving * 24) * min(1, evolving)
            root.scale = SCNVector3(size * grow, size * grow, size * grow)
            root.eulerAngles.y = yaw + evolving * evolving * 7
            if Int(before * 9) != Int(evolving * 9) { emit(Sprite.star, spread: 0.6, up: 1) }
            if before < 1.6, evolving >= 1.6 {
                rebuild(); for _ in 0..<10 { emit(Sprite.star, spread: 0.8, up: 1.3) }
            }
            if evolving > 2 { evolving = -1; root.scale = SCNVector3(size, size, size); set(mode == .idle || mode == .walk ? .happy : mode); voice(1); onEvolved?(kind.forms[form]) }
        }
        let torso = body.torso, f = Int((stride / .pi).rounded(.down))
        if f != foot { foot = f; if roaming, moving, air < 0.3 { Sound.shared.play("step", 0.16) } }
        torso.position.y = -3 * px * low + (moving ? abs(sin(stride)) * 0.6 * px * (1 - air) : 0) + air * 0.6 * px * sin(beat)
        torso.eulerAngles.x = nose
        torso.scale.y = 1 + 0.012 * sin(t * (asleep ? 1.6 : hot ? 9 : 2.6))
        for (i, l) in body.legs.enumerated() {
            let swing: CGFloat = moving ? sin(stride + (i == 0 || i == 3 ? 0 : .pi)) * 0.7 : hop > 0.05 ? (i < 2 ? -0.5 : 0.5) : 0
            let tucked: CGFloat = (i < 2 ? 0.5 : 0.95) + 0.08 * sin(t * 5 + CGFloat(i))   // legs trail behind in the air
            l.eulerAngles.x = (swing * (1 - air) + tucked * air) * (1 - low) + (i < 2 ? -1.45 : 1.45) * low
        }
        if !body.wings.isEmpty {
            // Small wings buzz, big ones sweep; harder while climbing.
            let was = beat, flying = air > 0.1 || isEvolving
            beat += dt * (flying ? [19, 13, 9][form] * (up > altitude + 0.1 ? 1.3 : 1) : 2.2)
            if flying, roaming || mode == .fly, Int(was / (2 * .pi)) != Int(beat / (2 * .pi)) { Sound.shared.play("flap", form == 2 ? 0.34 : form == 1 ? 0.2 : 0.1) }
            let sweep: CGFloat = flying ? 0.7 : 0.1
            for (i, w) in body.wings.enumerated() {
                let k: CGFloat = i == 0 ? -1 : 1, open = flying ? 0.05 : 0.25
                w.eulerAngles = SCNVector3(0, k * (flying ? 0.15 : 0.45), k * (open + sweep * sin(beat)) * (1 - low) - k * 0.5 * low)
            }
        }
        body.tail.eulerAngles.z = wag == 0 ? 0 : sin(t * wag) * (wag > 10 ? 0.55 : 0.25)
        var gy: CGFloat = 0, gp: CGFloat = 0
        if !asleep, !moving, !inBattle, mode != .eat, mode != .work || job == .ask || job == .think, let g = gaze?() {
            gy = max(-0.6, min(0.6, atan2(g.x, 320) - yaw)); gp = max(-0.28, min(0.28, -atan2(g.y, 420)))
        }
        ease(&hy, gy, 7, dt); ease(&hp, asleep ? 0.3 : gp + dip, dip > 0 ? 20 : 7, dt)
        body.head.eulerAngles = SCNVector3(hp, hy, asleep ? 0.12 : 0)
        body.sprout.eulerAngles.z = 0.12 * sin(t * 2.1) + (moving ? 0.15 * sin(stride) : 0) + hop * 0.8
        if t > blinkAt + 0.13 { blinkAt = t + .random(in: 2...5) }
        let shut = asleep || mode == .dead || t > blinkAt || (mode == .happy && modeT < 1)
        let pant = hot && !asleep && ![.eat, .dead, .fight].contains(mode) && !hasBall && !hasFood
        if body.tongue.isHidden == pant { body.tongue.isHidden = !pant }
        if pant { body.tongue.scale.y = 1 + 0.18 * sin(t * 11) }
        if body.headBox.geometry!.materials[0] !== (shut ? body.shut : body.open) { body.headBox.geometry!.replaceMaterial(at: 0, with: shut ? body.shut : body.open) }
        shadow.position.x = root.position.x; shadow.position.z = root.position.z; shadow.eulerAngles.y = yaw
        let ss = max(0.45, 1 - hop - altitude * 0.4) * size; shadow.scale = SCNVector3(ss, ss, 1)

        // Loose objects
        ease(&benchSize, mode == .work && job != nil && job != .think && job != .ask ? 1 : 0, 12, dt)
        bench.isHidden = benchSize < 0.03; bench.scale = SCNVector3(max(0.01, benchSize), max(0.01, benchSize), max(0.01, benchSize))
        if job == .explore { bench.eulerAngles.y += 1.2 * dt }
        if let l = loading { loadT -= dt; if loadT <= 0 { loading = nil; letGo(l) } }
        for n in [food, ball] where n.scale.x < 1 { let k = min(1, n.scale.x + dt * 0.8); n.scale = SCNVector3(k, k, k) }
        if !food.isHidden {
            if foodFlying {
                foodV.y -= 7 * dt
                food.position = SCNVector3(food.position.x + foodV.x * dt, food.position.y + foodV.y * dt, food.position.z + foodV.z * dt)
                if food.position.y <= 0.22, foodV.y < 0 { food.position = landing; foodFlying = false; Sound.shared.play("pop", 0.6) }
            }
            food.eulerAngles.y = mode == .eat ? 0 : food.eulerAngles.y + 2 * dt
        }
        if ballFlying {
            ballV.y -= 7 * dt
            ball.position = SCNVector3(ball.position.x + ballV.x * dt, ball.position.y + ballV.y * dt, ball.position.z + ballV.z * dt)
            ball.eulerAngles.x -= 8 * dt
            if ball.position.y < 2 * px { ball.position.y = 2 * px; ballV = SCNVector3(ballV.x * 0.55, -ballV.y * 0.5, ballV.z * 0.55); Sound.shared.play("bounce", Float(min(0.6, ballV.y * 0.3))); if ballV.y < 0.45 { ballFlying = false; ball.eulerAngles.x = 0 } }
        }
        for i in bits.indices.reversed() {
            bits[i].life -= dt
            let b = bits[i]
            b.n.position = SCNVector3(b.n.position.x + b.v.x * dt, b.n.position.y + b.v.y * dt, b.n.position.z)
            b.n.opacity = min(1, b.life * 3)
            if b.life <= 0 { b.n.removeFromParentNode(); bits.remove(at: i) }
        }
    }
}
