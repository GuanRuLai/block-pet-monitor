import AppKit
import SceneKit

/// `--selftest <folder>`: clicks through every feature with real mouse events, saves screenshots, and reports pass or fail.
/// Uses its own saved data, so it never touches the user's pet.
final class SelfTest {
    let a: AppDelegate, dir: String
    var failures = 0, steps: [(Double, () -> Void)] = []
    init(_ a: AppDelegate, _ dir: String) { self.a = a; self.dir = dir }
    var pet: Pet { a.panel.pet }

    func check(_ what: String, _ ok: Bool) { if !ok { print("   real cursor over the test window:", a.window.frame.contains(NSEvent.mouseLocation), "buttons held:", NSEvent.pressedMouseButtons) }; print(ok ? "PASS" : "FAIL", what); if !ok { failures += 1 } }
    func click(_ p: NSPoint) {   // panel coordinates
        let w = a.panel.convert(p, to: nil)
        for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            a.window.sendEvent(NSEvent.mouseEvent(with: t, location: w, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: a.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
    }
    func slot(_ i: Int) { let f = a.panel.slots[i].frame; click(NSPoint(x: f.midX, y: f.midY)) }
    func petPoint() -> NSPoint {
        let p = pet.root.position, v = a.panel.sceneView.projectPoint(pet.stage.convertPosition(SCNVector3(p.x, p.y + 0.5 * pet.size, p.z), to: nil)), r = a.panel.sceneRect
        return NSPoint(x: r.minX + v.x, y: r.maxY - v.y)
    }
    func shot(_ name: String) {
        let v = a.panel!, scene = v.sceneView.snapshot()
        func grab(_ x: NSView) -> NSImage { let r = x.bitmapImageRepForCachingDisplay(in: x.bounds)!; x.cacheDisplay(in: x.bounds, to: r); let i = NSImage(size: x.bounds.size); i.addRepresentation(r); return i }
        let base = grab(v), s = v.bounds.size, tops = ([v.overlay, v.bag] + v.minis).filter { !$0.isHidden }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(s.width * 2), pixelsHigh: Int(s.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = s
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let r = v.sceneRect, f = NSRect(x: r.minX, y: s.height - r.maxY, width: r.width, height: r.height)
        base.draw(in: NSRect(origin: .zero, size: s)); scene.draw(in: f)
        defer { NSGraphicsContext.restoreGraphicsState(); try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name).png")) }
        if !v.hud.isHidden {
            let c = NSGraphicsContext.current!.cgContext
            c.saveGState(); c.translateBy(x: v.hud.frame.minX, y: s.height - v.hud.frame.maxY); c.clip(to: v.hud.bounds); v.hud.layer!.render(in: c); c.restoreGState()
        }
        for t in tops { grab(t).draw(in: NSRect(x: t.frame.minX, y: s.height - t.frame.maxY, width: t.frame.width, height: t.frame.height)) }
        if let m = v.bag.model, !v.bag.isHidden, !m.isHidden { m.snapshot().draw(in: NSRect(x: v.bag.frame.minX + m.frame.minX, y: s.height - v.bag.frame.minY - m.frame.maxY, width: m.frame.width, height: m.frame.height)) }
    }
    // MARK: Live conversation (`--live`): talks to the real tool in a throwaway conversation.

    func wait(_ what: String, _ limit: Double, _ cond: @escaping () -> Bool, _ then: @escaping () -> Void) {
        if cond() { then(); return }
        if limit <= 0 { check("timed out: " + what, false); finish(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.wait(what, limit - 0.1, cond, then) }
    }
    func finish() {
        a.chat.shutDown(); UserDefaults().removePersistentDomain(forName: "local.blockpet.selftest")
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
    }
    func press(_ v: NSView) {
        let p = v.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil)
        for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            v.window!.sendEvent(NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
    }
    func say(_ s: String) { a.chat.input.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)); a.chat.input.doCommand(by: #selector(NSResponder.insertNewline(_:))) }
    func shots(_ n: String) {
        shot(n)
        let v = a.chat!, r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: r)
        try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(n)-chat.png"))
    }
    func live() {
        let room = Brain.room, yes = room.appendingPathComponent("selftest-yes.txt"), no = room.appendingPathComponent("selftest-no.txt"), late = room.appendingPathComponent("selftest-late.txt"), fm = FileManager.default
        for f in [yes, no, late] { try? fm.removeItem(at: f) }
        a.chatWindow.ignoresMouseEvents = true
        slot(0); check("chat opens", a.chatWindow.isVisible)
        say("請用 Bash 執行 touch selftest-yes.txt，完成後用一句話告訴我。")
        check("message is sent", a.brain.busy && a.chat.input.string.isEmpty)
        wait("first approval", 60, { self.a.chat.card != nil }) {
            self.press(self.a.chat.card!.buttons[1]); self.check("a click right as the board appears approves nothing", self.a.chat.card != nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                self.shots("a-ask"); self.check("nothing ran before approval", !fm.fileExists(atPath: yes.path))
                self.press(self.a.chat.card!.buttons[1])
                self.wait("first answer", 60, { !self.a.brain.busy }) {
                    print("model:", self.a.brain.model)
                    self.check("approved command ran", fm.fileExists(atPath: yes.path)); 
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.shots("b-done"); self.liveDeny(no, late) }
                }
            }
        }
    }
    func liveDeny(_ no: URL, _ late: URL) {
        say("請用 Bash 執行 touch selftest-no.txt。如果我拒絕，就說知道了，不要再試。")
        wait("second approval", 60, { self.a.chat.card != nil }) {
            self.press(self.a.chat.card!.buttons[0])
            self.wait("second answer", 60, { !self.a.brain.busy }) {
                self.check("declined command did not run", !FileManager.default.fileExists(atPath: no.path))
                self.say("請用 Bash 執行這個指令，不要改寫：for i in $(seq 1 40); do ping -c 1 -t 1 127.0.0.1 >/dev/null; perl -e 'select(undef,undef,undef,0.5)'; done; touch selftest-late.txt")
                self.wait("third approval", 60, { self.a.chat.card != nil }) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        self.press(self.a.chat.card!.buttons[1])
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                            self.shots("c-working"); self.check("still working, pet is mining", self.a.brain.busy && self.a.panel.pet.job == .mine)
                            self.press(self.a.chat.sendButton)
                            self.wait("stop", 12, { !self.a.brain.busy }) {
                                self.check("stop ends the turn", true)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 25) { self.check("stopped command never finished", !FileManager.default.fileExists(atPath: late.path)); self.shots("d-stopped"); self.liveResume() }
                            }
                        }
                    }
                }
            }
        }
    }
    func liveResume() {
        a.brain.shutDown()   // what happens after five idle minutes
        say("我剛剛第一個請你建立的檔名是什麼？只回答檔名。")
        wait("resumed answer", 60, { !self.a.brain.busy }) {
            self.check("conversation continues after a pause", self.a.chat.log.string.components(separatedBy: "只回答檔名").last!.contains("selftest-yes"))
            self.shots("e-resumed")
            try? FileManager.default.removeItem(at: Brain.room.appendingPathComponent("selftest-yes.txt"))
            self.wait("pet to be free", 10, { self.pet.free && !self.pet.isEvolving }) {
                self.a.panel.choose(.dragon)
                self.say("你現在是什麼動物？叫什麼名字？我第一個請你建立的檔名又是什麼？")
                self.wait("answer from the new pet", 60, { !self.a.brain.busy }) {
                    let t = self.a.chat.log.string.components(separatedBy: "檔名又是什麼").last!
                    self.check("a switched pet knows who it is and remembers the conversation", t.contains("龍") && t.contains("火花") && t.contains("selftest-yes"))
                    self.shots("f-switched"); self.finish()
                }
            }
        }
    }

    /// `--say text verdict [text verdict ...]`: everyday requests, each approval answered with the given verdict (yes or no).
    func everyday(_ q: [String]) {
        guard q.count >= 2 else { finish(); return }
        let before = a.chat.log.string.count, t0 = Date()
        if !a.chatWindow.isVisible { a.chatWindow.ignoresMouseEvents = true; slot(0) }
        say(q[0]); var asked = 0
        func poll() {
            if let c = a.chat.card, c !== seen { seen = c; asked += 1
                print("ASKED:", c.summaryForTest)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.shots("say\(q.count)-\(asked)"); self.press(c.buttons[q[1] == "yes" ? 1 : 0]) } }
            if a.brain.busy, -t0.timeIntervalSinceNow < 120 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: poll); return }
            check("finished: " + q[0], !a.brain.busy)
            print("approvals: \(asked), seconds: \(Int(-t0.timeIntervalSinceNow)), model: \(a.brain.model)\n" + a.chat.log.string.dropFirst(before) + "\n---")
            everyday(Array(q.dropFirst(2)))
        }
        poll()
    }
    private var seen: AskCard?

    /// `--jobs`: one picture of the pet at each kind of work, without contacting anything.
    func jobs() {
        var i = 0
        func next() {
            let all: [(Job, String)] = [(.think, "think"), (.mine, "mine"), (.read, "read"), (.craft, "craft"), (.explore, "explore"), (.ask, "ask")]
            guard i < all.count else { finish(); return }
            let (j, n) = all[i]; i += 1
            a.panel.pet.setJob(j)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.9) { self.shot("job\(i)-" + n); next() }
        }
        next()
    }

    // MARK: Adventure features (`--play`) and a picture of every look (`--looks`).

    func key(_ code: UInt16, _ chars: String, down: Bool) {
        a.window.sendEvent(NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: a.window.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!)
    }
    func inBag(_ r: NSRect) { let o = a.panel.bag.frame.origin; click(NSPoint(x: o.x + r.midX, y: o.y + r.midY)) }
    func mini(_ i: Int) { let f = a.panel.minis[i].frame; click(NSPoint(x: f.midX, y: f.midY)) }
    func become(_ s: Species, level: Int) { pet.save.species = s; pet.save.xp = PetSave.xp(forLevel: level); _ = pet.save.unlock(); pet.rebuild(); a.panel.player.dress(pet.save.wearing) }
    func looks() {
        a.panel.setClock(.morning)
        var queue: [(String, Double, () -> Void)] = []
        for s in Species.allCases { for (i, l) in Species.formLevels.enumerated() { queue.append(("look-\(s.index)\(i)-\(s.rawValue)", 0.7, { self.pet.save.d.removeObject(forKey: "gear"); self.pet.save.d.set(99, forKey: "gearLevel"); self.become(s, level: l); self.pet.root.position.x = 0; self.pet.root.position.z = 0.6; self.a.panel.overlay.bubble = nil; self.pet.hold() })) } }
        queue.append(("sky-dusk", 4, { self.a.panel.setClock(.dusk) })); queue.append(("sky-night", 2.5, { self.a.panel.setClock(.night) }))
        queue.append(("view-plain", 3.5, { self.a.panel.setClock(.morning); self.become(.dog, level: 1); self.a.panel.setThird(true) }))
        queue.append(("view-geared", 1.2, { self.pet.save.d.set(0, forKey: "gearLevel"); self.become(.dragon, level: 10) }))
        queue.append(("view-back", 2.6, { self.a.panel.player.goal = CGPoint(x: -1, y: 6) }))
        queue.append(("view-cabin", 3.2, { self.a.panel.player.goal = CGPoint(x: -5, y: 5.6) }))
        func next() {
            guard !queue.isEmpty else { finish(); return }
            let q = queue.removeFirst(); q.2()
            DispatchQueue.main.asyncAfter(deadline: .now() + q.1) { self.shot(q.0); next() }
        }
        next()
    }
    func play() {
        let p = a.panel!, w = a.window!, save = pet.save
        var at = CGPoint.zero, frame = NSRect.zero, yaw: CGFloat = 0
        func scene() -> NSPoint { w.convertPoint(toScreen: p.convert(p.sceneRect.origin, to: nil)) }
        func petFromPlayer() -> CGFloat { let q = pet.stage.convertPosition(pet.root.position, to: nil); return hypot(q.x - p.player.at.x, q.z - p.player.at.y) }
        steps = [
            (2, { self.check("music is playing", Sound.shared.tune?.isPlaying == true && Sound.shared.playing.hasSuffix("m4a"))
                self.check("there is music for every part of the day", ["day", "dusk", "night"].allSatisfy { !Sound.shared.builtIn($0).isEmpty }) }),
            (0, { self.slot(5); self.check("bag opens", !p.bag.isHidden && p.minis[0].isHidden) }),
            (0.2, { self.shot("p01-bag-empty"); self.inBag(p.bag.cell(0)); self.check("locked gear cannot be worn", save.wearing.isEmpty) }),
            (0, { self.slot(5); self.check("bag closes", p.bag.isHidden); save.xp = 9; self.click(self.petPoint()) }),
            (0.8, { self.shot("p02-first-gear"); self.check("level 2 brings the scarf and wooden sword", save.level == 2 && save.wearing == ["scarf", "woodsword"] && p.overlay.toast != nil) }),
            (1, { save.xp = 39; self.click(self.petPoint()); self.check("level 3 starts growing up", self.pet.isEvolving) }),
            (1.2, { self.shot("p03-evolving") }),
            (1.8, { self.check("grown into the second form", self.pet.form == 1 && !self.pet.isEvolving); self.check("pet voice, level and evolve sounds", ["dog", "levelup", "evolve", "click"].allSatisfy(Sound.shared.heard.contains)) }),
            (7, { self.shot("p04-evolved"); self.slot(5); self.inBag(p.bag.cell(0)); self.check("gear can be taken off", !save.wearing.contains("scarf")); self.inBag(p.bag.cell(0)); self.check("and put on again", save.wearing.contains("scarf")) }),
            (0.2, { self.shot("p05-bag-gear"); self.inBag(p.bag.tabRect(1)); self.check("pets tab", p.bag.tab == 1) }),
            (0.2, { self.shot("p06-bag-pets"); self.inBag(p.bag.cell(1)); self.check("switched to the cat, which starts at level 1", self.pet.kind == .cat && save.level == 1 && save.name == "芝麻" && p.bag.isHidden) }),
            (1, { self.shot("p07-cat"); self.pet.setJob(.mine); p.choose(.bear); self.check("no switching while Claude is working", self.pet.kind == .cat); self.pet.setJob(nil) }),
            (0.5, { p.choose(.dog); self.check("the dog kept its level", self.pet.kind == .dog && save.level == 3) }),
            (0.5, { self.mini(0); self.check("third person starts and takes the keyboard", p.third && w.canBecomeKey); at = p.player.at; self.key(13, "w", down: true) }),
            (1.3, { self.key(13, "w", down: false); self.check("W walks forward from \(at) to \(p.player.at), facing \(p.player.yaw)", hypot(p.player.at.x - at.x, p.player.at.y - at.y) > 1); self.shot("p08-walk"); yaw = p.player.yaw; self.key(0, "a", down: true) }),
            (1.3, { self.key(0, "a", down: false); self.check("A turns", p.player.yaw - yaw > 1.5); self.key(49, " ", down: true) }),
            (0.2, { self.key(49, " ", down: false); self.check("space jumps", p.player.node.position.y > 0.2); self.shot("p09-jump") }),
            (3.2, { self.shot("p10-followed"); self.check("the pet catches up", petFromPlayer() < 4.3); self.check("footsteps", Sound.shared.heard.contains("step")); at = p.player.at; self.click(NSPoint(x: 150, y: 200)) }),
            (0, { self.check("clicking the ground sends the adventurer", p.player.goal != nil) }),
            (1.5, { self.check("who walks there", hypot(p.player.at.x - at.x, p.player.at.y - at.y) > 0.15); self.slot(2); self.check("ball works in third person", self.pet.hasBall) }),
            (0.8, { self.shot("p11-ball") }),
            (9, { self.check("and is brought back", !self.pet.hasBall); p.player.goal = CGPoint(x: 4, y: 8) }),
            (5, { self.check("walking goes round a tree", World.trunks.allSatisfy { hypot(p.player.at.x - $0.0, p.player.at.y - $0.1) >= $0.2 - 0.01 }); self.shot("p12-far"); self.key(53, "\u{1b}", down: true); self.check("Esc returns to the pet view", !p.third && !w.canBecomeKey && !w.isKeyWindow) }),
            (2.5, { self.shot("p13-home"); let q = self.petPoint(); self.check("pet is in view again", p.sceneRect.contains(q)); frame = w.frame; at = scene(); self.mini(3) }),
            (0.5, { self.check("shrinks to the scene without moving it", w.frame.size == PanelView.compactSize && scene() == at && p.slots.allSatisfy(\.isHidden)); self.check("its buttons stay away until the cursor arrives", p.minis.allSatisfy(\.isHidden)); self.shot("p14-compact")
                p.mouseEntered(with: NSEvent()); self.check("then appear, chat included", p.minis.allSatisfy { !$0.isHidden }); self.shot("p15-compact-hover"); self.mini(5); self.check("chat opens from there, on screen", self.a.chatWindow.isVisible && NSScreen.main!.visibleFrame.contains(self.a.chatWindow.frame)); self.mini(5) }),
            (0.3, { self.mini(3) }),
            (0.4, { self.check("expands back to exactly where it was", w.frame == frame && !p.slots[0].isHidden); self.mini(4); self.check("hides completely, music too", !w.isVisible && Sound.shared.tune?.isPlaying == false) }),
            (0.5, { _ = self.a.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false); self.check("opening the app again brings it back", w.isVisible && Sound.shared.tune?.isPlaying == true) }),
            (0.3, { self.mini(2); self.check("sound button: effects only", !Sound.shared.music && Sound.shared.effects); self.mini(2); self.check("then silent", Sound.shared.stage == 0); self.mini(2); self.check("then everything", Sound.shared.stage == 2) }),
            (0.2, { self.mini(1); self.check("time button: morning", p.clock == .morning) }),
            (4, { self.check("the sun gets there", abs(p.world.hour - 9) < 0.2); self.mini(1); self.mini(1) }),
            (4, { self.check("night falls", p.clock == .night && abs(p.world.hour - 22) < 0.2); self.shot("p16-night") }),
            (4, { self.check("with night music", Sound.shared.playing.hasPrefix("night")); self.a.fillMenu(self.a.status.menu!); print("menu:", self.a.status.menu!.items.map(\.title).joined(separator: " / ")) ; self.finish() }),
        ]
        next()
    }

    /// `--hands`: the three views, turning round, throwing and catching, and the figure in the bag.
    func hands() {
        let p = a.panel!, save = pet.save
        var yaw: CGFloat = 0, at = CGPoint.zero, dir = CGPoint.zero, xp = 0, full = 0.0, turned: CGFloat = 0
        func wrap(_ d: CGFloat) -> CGFloat { atan2(sin(d), cos(d)) }
        /// 1 when the camera looks the way the player faces, -1 when it looks them in the face.
        func behind() -> CGFloat { let f = p.world.camera.worldFront, n = hypot(f.x, f.z); return (f.x * p.player.forward.x + f.z * p.player.forward.y) / n }
        func onScreen(_ n: SCNVector3) -> Bool { let v = p.sceneView.projectPoint(n); return v.z < 1 && NSRect(origin: .zero, size: p.sceneRect.size).contains(NSPoint(x: v.x, y: v.y)) }
        steps = [
            (0.5, { p.setClock(.morning); self.become(.dog, level: 5); p.overlay.bubble = nil }),
            (3.5, { full = save.fullness; save.fullness = 50; self.slot(1); self.check("the hand holds the food first", self.pet.hasFood && !self.pet.inFlight && p.player.isActing) }),
            (0.17, { self.shot("h01-feed-hand") }),
            (0.22, { self.shot("h02-feed-swing") }), (0.2, { self.shot("h03-feed-air"); self.check("then it flies", self.pet.inFlight) }),
            (5, { self.check("and is eaten", save.fullness > 70 && !self.pet.hasFood && !p.player.isActing && p.player.hand.isHidden); self.slot(2) }),
            (0.17, { self.shot("h04-ball-hand") }), (0.35, { self.shot("h05-ball-air"); self.check("the ball flies from the hand", self.pet.inFlight) }),
            (8, { self.check("and is fetched", !self.pet.hasBall); self.mini(0); self.check("button: from behind", p.third && !p.front) }),
            (2.5, { self.check("camera is behind", behind() > 0.9); yaw = p.player.yaw; at = p.player.at; dir = p.player.forward; self.key(1, "s", down: true) }),
            (0.2, { self.shot("h06-turning") }),
            (1.3, { self.key(1, "s", down: false); self.shot("h07-turned"); turned = p.player.yaw
                self.check("back turns right round", abs(abs(wrap(turned - yaw)) - .pi) < 0.1)
                self.check("and walks that way", (p.player.at.x - at.x) * dir.x + (p.player.at.y - at.y) * dir.y < -1) }),
            (1, { self.check("the camera has come round too", behind() > 0.9); self.key(1, "s", down: true) }),
            (0.8, { self.key(1, "s", down: false); self.check("pressing it again turns round again", abs(wrap(p.player.yaw - yaw)) < 0.15) }),
            (2.5, { xp = save.xp; save.fullness = 60; self.slot(2) }),
            (0.15, { self.shot("h08-throw-a") }), (0.12, { self.shot("h09-throw-b") }), (0.2, { self.shot("h10-throw-c"); self.check("the adventurer throws the ball", self.pet.inFlight) }),
            (3.0, { self.shot("h11-bringing") }),
            (4.5, { self.check("and gets it back", !self.pet.hasBall && save.xp >= xp + 5); self.slot(1) }),
            (0.2, { self.shot("h12-feed-third") }),
            (6, { self.check("feeding works there too", !self.pet.hasFood); self.mini(0); self.check("button: from the front", p.front) }),
            (0.35, { self.shot("h13-orbiting") }),
            (3.5, { self.check("camera faces the adventurer", behind() < -0.9); self.check("who is in the picture, with the pet", onScreen(SCNVector3(p.player.at.x, 1, p.player.at.y)) && onScreen(self.pet.stage.convertPosition(self.pet.root.position, to: nil))); self.shot("h14-front"); self.slot(2) }),
            (0.2, { self.shot("h15-front-throw") }), (0.4, { self.shot("h16-front-air") }),
            (8, { self.check("ball comes back in the front view", !self.pet.hasBall); self.key(3, "f", down: true); self.key(3, "f", down: false); self.check("F goes behind", p.third && !p.front); self.key(3, "f", down: true); self.check("and in front again", p.front) }),
            (1, { self.mini(0); self.check("button: back to the pet", !p.third && !p.front) }),
            (1.5, { self.shot("h17-home"); self.slot(5); self.check("the bag shows the adventurer", p.bag.model != nil && !p.bag.showsPet); turned = p.bag.model!.facing }),
            (0.8, { self.check("slowly turning", p.bag.model!.facing > turned + 0.3); self.shot("h18-bag"); self.inBag(p.bag.cell(4)); self.check("armour comes off", !save.wearing.contains("ironchest")) }),
            (0.8, { self.shot("h19-bag-without"); self.inBag(p.bag.cell(4)); self.inBag(p.bag.cell(0)); self.check("pet gear shows the pet", p.bag.showsPet && !save.wearing.contains("scarf")); self.inBag(p.bag.cell(0)) }),
            (0.8, { self.shot("h20-bag-pet"); self.inBag(p.bag.modelRect); self.check("a click on the figure swaps back", !p.bag.showsPet) }),
            (0.2, { self.inBag(p.bag.tabRect(1)); self.check("no figure on the pets page", p.bag.model!.isHidden); self.slot(5); self.check("and it is gone once the bag closes", p.bag.model == nil); p.bag.tab = 0 }),
            (0.2, { self.become(.dragon, level: 10); p.toggleBag(); p.bag.refreshModel(show: true) }),
            (0.6, { self.shot("h21-bag-dragon"); p.bag.refreshModel(show: false) }), (1.0, { self.shot("h22-bag-full"); p.closeList(); self.finish() }),
        ]
        next()
    }

    /// `--fly`: the dragon at every age takes off, stays in the picture, and comes down when it has to.
    func fly() {
        let p = a.panel!
        var top: CGFloat = 0, outside = 0, seen = 0, watch = false
        let timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
            guard watch else { return }
            top = max(top, self.pet.altitude); seen += 1
            if !p.sceneRect.insetBy(dx: -4, dy: -4).contains(self.petPoint()) { outside += 1 }
        }
        _ = timer
        steps = [(0.5, { p.setClock(.morning); self.become(.dog, level: 6); watch = true }), (4, { self.check("a dog stays on the ground", top == 0); self.slot(0); self.a.closeChat() })]
        for (i, l) in Species.formLevels.enumerated() {
            let n = ["young", "grown", "beast"][i]
            steps += [
                (0.2, { self.become(.dragon, level: l); self.pet.save.fullness = 40; self.pet.hold(); top = 0; outside = 0; seen = 0 }),
                (1.5, { self.click(self.petPoint()); self.check("\(n): clicking a hovering dragon pats it", self.pet.mode == .happy) }),
                (2.1, { self.check("\(n): then it flies a lap", self.pet.mode == .fly); self.shot("f\(i)1-lap") }), (1.0, { self.shot("f\(i)2-lap") }), (1.0, { self.shot("f\(i)3-lap") }),
                (2.5, { self.check("\(n): really off the ground, at most \(String(format: "%.2f", top))", top > 0.5); self.check("\(n): in the picture throughout", outside == 0 && seen > 60); self.slot(1) }),
                (2.4, { self.shot("f\(i)4-eat"); self.check("\(n): lands to eat", self.pet.mode == .eat ? self.pet.altitude < 0.15 : true) }),
                (4, { self.check("\(n): has eaten", !self.pet.hasFood && self.pet.save.fullness > 60); self.slot(2) }),
                (9, { self.check("\(n): fetches the ball", !self.pet.hasBall); self.slot(3) }),
                (6, { self.check("\(n): sleeps on the ground, in its den", self.pet.mode == .sleep && self.pet.resting && self.pet.altitude < 0.02); self.shot("f\(i)5-sleep"); self.slot(3) }),
            ]
        }
        steps += [
            (0.5, { self.pet.setJob(.mine) }), (2.5, { self.check("works on the ground", self.pet.mode == .work && self.pet.altitude < 0.02); self.shot("f60-work"); self.pet.setJob(nil) }),
            (0.5, { watch = false; p.setThird(true); p.player.keys = ["w"]; top = 0 }), (1.6, { self.shot("f61-follow"); self.check("follows through the air", self.pet.altitude > 0.5); p.player.keys = [] }),
            (2.5, { self.shot("f62-hover"); self.check("with wingbeats", Sound.shared.heard.contains("flap")); p.setFront(true) }),
            (3.5, { self.shot("f63-front"); p.setThird(false); p.choose(.cat) }), (2, { self.check("a cat after a dragon stands on the ground", self.pet.kind == .cat && self.pet.altitude == 0 && self.pet.root.position.y < 0.3); self.finish() }),
        ]
        next()
    }

    /// `--raid`: warnings, fighting alongside the pet, winning, dying, the boss, and all of it behind a hidden panel.
    func raids() {
        let p = a.panel!, r = p.raid!, save = pet.save, n = a.notes
        var xp = 0, hp: CGFloat = 0, at = CGPoint.zero, worn: Set<String> = [], count = 0, downed = 0
        func clean() { p.overlay.bubble = nil; p.overlay.toast = nil }
        func spot(_ f: Fighter) -> NSPoint { let v = p.sceneView.projectPoint(pet.stage.convertPosition(SCNVector3(f.at.x, 0.45, f.at.y), to: nil)), q = p.sceneRect; return NSPoint(x: q.minX + v.x, y: q.maxY - v.y) }
        func near() -> Fighter? { r.battle?.foes.filter { p.sceneRect.insetBy(dx: 10, dy: 10).contains(spot($0)) }.min { abs($0.at.x) < abs($1.at.x) } }
        func kill() { for f in r.battle?.foes ?? [] { f.hp = 1; f.shield = 0 }; r.battle?.pet.hp = r.battle!.pet.maxHP }
        func begin(_ w: Int) -> [(Double, () -> Void)] { [(0.2, { r.rig(wave: w, in: 0.01) }), (1.2, { r.hurry() }), (1.4, { self.check("wave \(w) has started", r.phase == .fight) })] }
        steps = [
            (2, { p.setClock(.morning); self.become(.dog, level: 2); r.start(); self.check("the first raid is minutes away", r.phase == .quiet && r.left > 200); r.rig(wave: 1, in: 0.01) }),
            (1.2, { self.check("a warning comes first", r.phase == .warning && r.left > 30 && Sound.shared.heard.contains("alarm")); self.check("with a system notification: \(n.posted.last?.title ?? "-") / \(n.posted.last?.body ?? "-")", n.posted.last?.title.contains("怪物來襲") == true)
                self.check("and a countdown in the menu bar:\(self.a.status.button!.title)", self.a.status.button!.title.contains("秒")); self.shot("r01-warning"); p.choose(.cat); self.check("pets can still be swapped", self.pet.kind == .cat) }),
            (1.6, { p.choose(.dog); self.check("and back", self.pet.kind == .dog) }),
            (1.6, { clean(); r.hurry() }),
            (0.9, { self.check("then the monsters arrive", r.phase == .fight && self.pet.mode == .fight && r.battle!.foes.count == 2); self.check("the same level as pets can be", r.battle!.foes.allSatisfy { $0.level == 1 && $0.tier == 0 }); self.check("battle music", Sound.shared.marching == "battle"); self.check("food heals, the ball stuns", p.slots[1].title == "補血" && p.slots[2].title == "砸球"); p.choose(.cat); self.check("no swapping during a fight", self.pet.kind == .dog) }),
            (2.2, { clean(); self.shot("r02-fight"); r.battle!.pet.hp = 40; for f in r.battle!.foes { f.hp = f.maxHP }; count = r.given; if let f = near() { self.click(spot(f)) }; self.check("a click on a monster swings the sword", p.player.isActing) }),
            (0.05, { self.shot("r03-swing-a") }), (0.03, { self.shot("r04-swing-b") }),
            (0.25, { self.check("and hits it", r.given == count + 1); r.battle!.pet.hp = 40; for f in r.battle!.foes { f.stun = 3 }; hp = 40; self.slot(1) }),
            (0.35, { self.shot("r05-heal") }),
            (0.6, { self.check("food heals the pet: 40 to \(Int(r.battle!.pet.hp))", r.battle!.pet.hp >= hp + 20); self.check("and has to recharge", p.slots[1].cooling > 0.5); hp = r.battle!.pet.hp; self.slot(1); self.slot(2) }),
            (0.8, { self.check("no second helping yet", r.battle!.pet.hp <= hp); self.check("the ball dazes a monster", r.battle!.foes.contains { $0.stun > 0.4 }); self.shot("r06-ball"); for f in r.battle!.foes { f.hp = f.maxHP; f.stun = 0; f.calm = 0 }; r.battle!.pet.hp = r.battle!.pet.maxHP; if let f = near() { r.attack(f) } }),
        ] + (0..<12).map { _ in (0.6, { if r.taken == 0, let b = r.battle { for f in b.foes { f.hp = f.maxHP }; b.pet.hp = b.pet.maxHP; if let f = near() { r.attack(f) } } }) } + [
            (0.1, { self.check("monsters turn on the adventurer, \(r.taken) blows so far", r.taken > 0 && Sound.shared.heard.contains("hurt")); self.shot("r07-hit"); xp = save.xp; kill() }),
            (3, { self.check("won: \(save.xp - xp) experience", r.phase != .fight && save.xp - xp == 16 && r.won == 1); self.check("the next wave is stronger", r.number == 2 && r.next.level == 2); self.check("back to normal", !self.pet.inBattle && p.slots[1].title == "餵食" && Sound.shared.marching == "" && Sound.shared.heard.contains("win")); self.shot("r08-won") }),
            (1.5, { self.check("the stage is empty again", r.arena == nil && p.hud.isHidden && p.hud.barCount == 0 && r.phase == .quiet); clean(); p.setThird(true) }),
            (1, {}),
        ]
        // In third person.
        steps += begin(3) + [
            (1.2, { clean(); self.shot("r10-third"); for f in r.battle!.foes { f.hp = f.maxHP }; r.battle!.pet.hp = r.battle!.pet.maxHP; count = r.given; self.key(14, "e", down: true); self.key(14, "e", down: false) }),
            (1.9, { self.shot("r11-third-strike"); self.check("E walks up and strikes", r.given > count); at = p.player.at; for f in r.battle!.foes { f.hp = f.maxHP }; r.battle!.pet.hp = r.battle!.pet.maxHP }),
            (2.2, { self.check("and gets knocked about: \(r.taken)", r.taken > 0 && hypot(p.player.at.x - at.x, p.player.at.y - at.y) > 0.05); clean(); self.shot("r12-third-hit"); p.player.knock(from: CGPoint(x: p.player.at.x, y: p.player.at.y - 1), 1.2) }),
            (0.12, { self.shot("r13-knocked") }), (0.5, { p.setFront(true) }), (1.4, { clean(); self.shot("r14-front"); p.setThird(false) }), (1, { clean(); self.shot("r15-back-home"); self.check("still fighting in the pet view", r.phase == .fight || r.phase == .over); kill() }),
            (4, { self.check("won in third person", r.won == 2 && !self.pet.inBattle) }),
            // Dying.
            (0.1, { self.become(.dog, level: 6); worn = save.wearing; self.check("armed for level 6", worn.contains("ironsword")) }),
        ] + begin(6) + [
            (0.5, { self.check("monsters have stages too", r.battle!.foes.allSatisfy { $0.level == 8 && $0.tier == 2 }); clean(); r.battle!.pet.hp = 1; r.battle!.pet.shield = 0 }),
        ] + (0..<14).map { i in (0.35, { if self.pet.mode == .dead { downed += 1; if downed < 6 { self.shot("r2d-\(i)-dying") } } }) } + [
            (0.1, { self.check("the pet falls", r.phase != .fight && r.lost == 1 && downed > 2); self.check("and its den with it", p.den.level == 1 && p.den.species == .dog) }),
            (3, { self.shot("r22-reborn"); self.check("and is reborn at level 1, small again", save.level == 1 && save.xp == 0 && self.pet.form == 0 && !self.pet.inBattle && self.pet.root.opacity == 1); self.check("all gear is kept", save.wearing == worn && save.best == 6); self.check("the next wave still comes", r.number == 7 && r.next.isBoss) }),
            (4, { clean(); self.slot(5); p.bag.tab = 0 }), (0.3, { self.shot("r23-bag"); self.inBag(p.bag.cell(5)); self.check("level 6 gear can still be taken off and on", !save.wearing.contains("ironsword")); self.inBag(p.bag.cell(5)); self.check("at level 1", save.wearing == worn); self.inBag(p.bag.tabRect(2)) }),
            (0.2, { self.shot("r24-skills"); self.check("the skills page", p.bag.tab == 2); p.bag.tab = 0; p.closeList(); self.become(.bear, level: 10); xp = save.xp }),
        ]
        // The boss.
        steps += begin(7) + [
            (0.5, { self.check("boss music and a notification", Sound.shared.marching == "boss" && n.posted.last?.title == "魔王來襲！"); clean() }),
            (2.5, { self.shot("r30-boss"); self.check("the sky turns red", p.world.omen == 1) }), (1.5, { clean(); self.shot("r31-boss") }), (1.5, { self.shot("r32-boss") }),
            (0.1, { for f in r.battle?.foes ?? [] where f.foe == .boss { f.hp = 2; f.shield = 0 }; for f in r.battle?.foes ?? [] where f.foe != .boss { f.hp = 1 } }),
            (1.0, { self.shot("r33-boss-falls") }),
            (3.5, { self.check("the boss is beaten", r.won == 3 && save.xp > xp); self.check("and the monsters start over", r.number == 1 && r.next.level == 1) }),
            (2, { clean(); self.check("the sky clears", p.world.omen == 0) }),
            // Waiting its turn.
            (0.1, { self.pet.setJob(.mine); r.rig(wave: 2, in: 0.01) }), (2.5, { self.check("no raid while Claude is working", r.phase == .quiet); self.pet.setJob(nil); r.rig(in: 0.01) }),
            (1.5, { self.check("it comes afterwards", r.phase == .warning); r.pace = .off; self.check("switching raids off calls it off", r.phase == .quiet); r.rig(in: 0.01) }),
            (1.5, { self.check("and none come", r.phase == .quiet); r.pace = .normal; r.awake = false; r.rig(in: 0.01) }),
            (1.5, { self.check("nor while the screen is off", r.phase == .quiet); r.rig(in: 500); r.awake = true }),
            // Nobody looking.
            (0.5, { self.become(.cat, level: 4); self.a.toggleVisible(); self.check("the panel is hidden", !self.a.window.isVisible); count = n.posted.count; r.rig(wave: 2, in: 0.01) }),
            (1.5, { self.check("hidden: the notification comes, with sound", r.phase == .warning && n.posted.count == count + 1 && n.posted.last!.sound); xp = save.xp; r.hurry() }),
            (1.5, { self.check("hidden: the fight goes on without a picture", r.phase == .fight && r.arena == nil) }),
            (14, { self.check("hidden: the cat won by itself: \(n.posted.last!.title) \(n.posted.last!.body)", r.phase == .quiet && save.xp == xp + 22 && n.posted.last!.title.contains("打贏")); r.rig(wave: 6, in: 0.01) }),
            (1.5, { r.hurry() }), (13, { self.check("hidden: and lost: \(n.posted.last!.title) \(n.posted.last!.body)", save.level == 1 && save.xp == 0 && n.posted.last!.title.contains("倒下") && self.pet.form == 0); self.check("hidden: its den is a box again", p.den.level == 1); self.become(.dragon, level: 6); r.rig(wave: 5, in: 0.01) }),
            (1.5, { r.hurry() }), (3, { self.a.notes.onOpen?(); self.check("a click on the notification opens the panel", self.a.window.isVisible) }),
            (1.2, { clean(); self.shot("r40-joined"); self.check("in the middle of the fight", r.phase == .fight && r.arena != nil && r.arena!.showing == r.battle!.foes.count && Sound.shared.marching == "battle"); kill() }),
            (4, { self.check("which can be won", r.phase == .quiet && !self.pet.inBattle) }),
            (0.5, { self.a.toggleNotices(); self.check("notifications can be switched off, and it is remembered", !n.on && self.a.defaults.object(forKey: "notify") as? Bool == false); self.a.toggleVisible(); self.become(.cat, level: 4); count = n.posted.count; xp = save.xp; r.rig(wave: 2, in: 0.01) }),
            (1.5, { self.check("silent: the raid still comes", r.phase == .warning); r.hurry() }),
            (15, { self.check("silent: the cat won, and nothing was posted", r.phase == .quiet && save.xp == xp + 22 && n.posted.count == count); self.a.toggleVisible(); self.a.fillMenu(self.a.status.menu!); let i = self.a.status.menu!.items.first { $0.title == "怪物侵襲" }!.submenu!.items.last!; self.check("the menu shows it off", i.title == "侵襲時通知我" && i.state == .off); self.a.toggleNotices(); self.check("and back on", n.on) }),
            (0.5, { self.a.fillMenu(self.a.status.menu!); let m = self.a.status.menu!.items.first { $0.title == "怪物侵襲" }!.submenu!; print("menu:", m.items.map(\.title).joined(separator: " / ")); self.finish() }),
        ]
        next()
    }

    /// `--task <text>`: one real request to Claude. Approves what it asks and prints it, except downloads and anything outside the test folder's reach.
    func realTask(_ text: String) {
        a.openChat(focus: false); a.chat.onFinished = { ok, _ in
            print("LOG", self.a.chat.log.string); print("CONVERSATION", self.a.brain.conversation ?? "-"); self.shots("task"); self.check("finished", ok); self.finish() }
        let show = a.brain.onAsk
        a.brain.onAsk = { q in
            show?(q)
            let bad = q.detail.range(of: #"uv run|uvx|pip3? install|npm |npx |brew install|sudo|rm -|git clone|curl .*(-X|-d |--data|-T |--upload)|https?://(?!(api\.|export\.|www\.)?(github\.com|arxiv\.org|semanticscholar\.org|openalex\.org|crossref\.org|doi\.org))"#, options: .regularExpression) != nil
            print(bad ? "DECLINED" : "APPROVED", q.title, "|", q.summary, "|", q.detail.prefix(700))
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if let b = self.a.chat.card?.buttons { self.press(bad ? b.first { $0.title.contains("拒絕") || $0.title.contains("不") } ?? b[0] : b.first { $0.title.contains("這一次") || $0.title.contains("同意") } ?? b[1]) } }
        }
        if let i = CommandLine.arguments.firstIndex(of: "--role"), let r = Role(rawValue: CommandLine.arguments[i + 1]) { a.chat.choose(r) }
        say(text)
    }

    /// `--history`: past conversations, from two made-up records, listed, opened and carried on.
    func past() {
        let c = a.chat!, folder = URL(fileURLWithPath: dir).appendingPathComponent("records"), fm = FileManager.default
        try? fm.removeItem(at: folder); try! fm.createDirectory(at: folder, withIntermediateDirectories: true)
        func j(_ o: [String: Any]) -> String { String(data: try! JSONSerialization.data(withJSONObject: o), encoding: .utf8)! }
        func record(_ id: String, _ lines: [[String: Any]], ago: Double) {
            let url = folder.appendingPathComponent(id + ".jsonl")
            try! (lines.map(j).joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
            try! fm.setAttributes([.modificationDate: Date().addingTimeInterval(-ago)], ofItemAtPath: url.path)
        }
        func user(_ t: Any) -> [String: Any] { ["type": "user", "message": ["role": "user", "content": t]] }
        func pet(_ parts: [[String: Any]]) -> [String: Any] { ["type": "assistant", "message": ["role": "assistant", "content": parts]] }
        func move(_ v: NSView, _ y: CGFloat) {
            v.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: v.convert(NSPoint(x: 100, y: y), to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!)
        }
        record("old-one", [user("桌面有哪些 PDF？"), pet([["type": "text", "text": "有 2 個：報告.pdf 和 帳單.pdf"]])], ago: 86400 * 3)
        record("new-one", [user("[Note from the app: the pet on screen has changed. From now on you are 小龍.]\n\n我的 Mac 開機多久了？"),
                           pet([["type": "tool_use", "name": "Bash", "input": ["command": "uptime", "description": "查看電腦開機多久"]]]),
                           user([["type": "tool_result", "tool_use_id": "x", "content": "up 3 days"]]),
                           ["type": "user", "isMeta": true, "message": ["role": "user", "content": "<system-reminder>hidden</system-reminder>"]],
                           pet([["type": "text", "text": "已經開機 **3 天**了！"]])], ago: 60)
        record("empty", [["type": "summary", "summary": "nothing said"]], ago: 10)
        if CommandLine.arguments.contains("real") { for p in History.list() { let t = History.turns(p.id); print("REAL", History.when(p.date), p.title.prefix(24), "you \(t.filter { $0.kind == .you }.count) pet \(t.filter { $0.kind == .pet }.count) steps \(t.filter { $0.kind == .step }.count)") } }
        History.folder = folder
        // Links to skills: made, moved along, taken away, and never over a real folder.
        let lib = URL(fileURLWithPath: dir).appendingPathComponent("lib"), room = URL(fileURLWithPath: dir).appendingPathComponent("room"), real = Skills.library
        for u in [lib, room] { try? fm.removeItem(at: u) }
        func skill(_ path: String) { let u = lib.appendingPathComponent(path); try! fm.createDirectory(at: u, withIntermediateDirectories: true); try! "x".write(to: u.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8) }
        func linked(_ n: String) -> String? { (try? fm.destinationOfSymbolicLink(atPath: room.appendingPathComponent(".claude/skills/\(n)").path)).map { String($0.dropFirst(lib.path.count + 1)) } }
        Skills.library = lib; skill("synced/one/xlsx"); skill("synced/one/pdf"); try! fm.createDirectory(at: room.appendingPathComponent(".claude/skills/pdf"), withIntermediateDirectories: true)
        Skills.link(into: room); check("skills of the account are linked, a real folder is left alone", linked("xlsx") == "synced/one/xlsx" && linked("docx") == nil && linked("pdf") == nil && fm.fileExists(atPath: room.appendingPathComponent(".claude/skills/pdf").path))
        check("only those that exist are offered", ChatView.commands.prefix(3).map(\.name) == ["xlsx", "pdf", "github"])
        check("the GitHub skill is written out", (try? String(contentsOf: room.appendingPathComponent(".claude/skills/github/SKILL.md"), encoding: .utf8)) == Skills.github)
        try! fm.moveItem(at: lib.appendingPathComponent("synced/one"), to: lib.appendingPathComponent("synced/two")); Skills.link(into: room); check("a link follows its skill", linked("xlsx") == "synced/two/xlsx")
        try! fm.removeItem(at: lib); Skills.link(into: room); check("and goes when the skill is gone", linked("xlsx") == nil)
        func q(_ c: String) -> Ask { Brain.ask("1", ["tool_name": "Bash", "input": ["command": c, "description": "說明"], "permission_suggestions": [["type": "addRules", "behavior": "allow", "rules": [["toolName": "Bash", "ruleContent": "gh repo:*"]]]]]) }
        let gone = ["gh repo delete me/x --yes", "cd /tmp && gh repo delete me/x", "gh api -X DELETE /repos/me/x", "gh api repos/me/x --method=DELETE", "/opt/homebrew/bin/gh repo delete me/x", "git push origin --delete main"]
        let seen = ["gh repo list", "echo hi; gh pr create", "git -C a push origin main", "curl https://api.github.com/repos/a/b"]
        check("GitHub never gets a standing yes", (gone + seen).allSatisfy { q($0).grants.isEmpty } && !q("ls ~/Desktop").grants.isEmpty && !q("cat high.txt").grants.isEmpty)
        check("and deleting there is spelled out", gone.allSatisfy { q($0).title.contains("刪除") && q($0).summary.contains("⚠") } && seen.allSatisfy { !q($0).title.contains("刪除") })
        let swap = q("cd \"/x/Project\" && zsh tools/install.sh 5.1 \"x\""), rule = Brain.ask("1", ["tool_name": "Edit", "input": ["file_path": "/x/Project/Sources/Brain.swift", "old_string": "a", "new_string": "b"]])
        check("changing the app is asked about every time, and said plainly", swap.grants.isEmpty && swap.title.contains("新版") && q("zsh tools/check.sh").title == "想執行指令")
        check("a change to the rules is pointed out", rule.summary.contains("⚠") && Role.upkeep.style.contains(Upkeep.folder.path) && Role.upkeep.style.contains(Upkeep.version))
        // Only a version built in the project folder, of this same app, is ever taken.
        let usual = Upkeep.folder, proj = URL(fileURLWithPath: dir).appendingPathComponent("proj")
        func offer(_ app: String, _ v: String) -> Bool { try! (app + "\n" + v + "\n").write(to: proj.appendingPathComponent("Update/ready"), atomically: true, encoding: .utf8); return Upkeep.ready != nil }
        Upkeep.folder = proj; try? fm.removeItem(at: proj); for d in ["Update", "Build"] { try! fm.createDirectory(at: proj.appendingPathComponent(d), withIntermediateDirectories: true) }
        let none = Upkeep.ready == nil, mine = proj.appendingPathComponent("Build/a.app").path; try! fm.copyItem(atPath: Bundle.main.bundlePath, toPath: mine)
        check("only a new version from the project folder is taken", none && offer(mine, Upkeep.version) && !offer(mine, "99.9") && !offer(Bundle.main.bundlePath, Upkeep.version) && !offer(mine + "/../../../x.app", Upkeep.version))
        Upkeep.folder = usual; try? fm.removeItem(at: proj)
        Skills.library = real; print("REAL skills:", Skills.available.map(\.name))
        steps = [
            (1.5, { self.a.openChat(focus: false); self.a.chatWindow.makeKey(); self.check("a new conversation first asks for a role", c.choosing && !c.picker.isHidden && Role.allCases.map(\.title) == ["資深 AI（Robotics）領域專家", "資深論文研究員", "這個 App 的優化專家", "其它"]); self.shots("ro01-pick")
                func key(_ code: UInt16, _ ch: String) { c.input.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: self.a.chatWindow.windowNumber, context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code)!) }
                key(36, "\r"); self.check("Return alone picks nothing", c.choosing)
                move(c.picker, 80); self.check("a hand over a role, which is not yet a choice", c.picker.hover == 1 && c.picker.chosen == nil && NSCursor.current == .pointingHand); self.shots("ro02-hover")
                key(125, "\u{F701}"); key(125, "\u{F701}"); self.check("the arrow keys choose", c.picker.chosen == .papers); key(36, "\r")
                self.check("and Return takes it", !c.choosing && c.picker.isHidden && self.a.brain.role == .papers && c.log.string.contains("資深論文研究員") && !self.a.brain.busy); self.shots("ro03-papers")
                self.press(c.view(titled: "新對話")); self.check("every new conversation asks again", c.choosing && self.a.brain.role == .other && c.log.string.isEmpty)
                c.input.insertText("草稿", replacementRange: NSRange(location: NSNotFound, length: 0))
                c.picker.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: c.picker.convert(NSPoint(x: 100, y: 30), to: nil), modifierFlags: [], timestamp: 0, windowNumber: self.a.chatWindow.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
                self.check("a click takes one and keeps what was typed", self.a.brain.role == .robotics && c.input.string == "草稿"); c.input.string = ""; self.shots("ro04-robotics")
                self.check("only the two experts have a charter", !Role.robotics.style.contains("few short sentences") && Role.robotics.style.contains("角色規章") && Role.papers.style.contains("角色規章") && !Role.other.style.contains("角色規章") && Role.other.style.contains("few short sentences"))
                self.a.save.setRole(.papers, of: "new-one"); self.press(c.view(titled: "新對話")); self.press(c.historyButton); self.check("records cover the roles", c.picker.isHidden && !c.historyScroll.isHidden) }),
            (0.4, { let t = c.history.items.map(\.title)
                self.check("the list shows past conversations, newest first: \(t)", t == ["我的 Mac 開機多久了？", "桌面有哪些 PDF？"] && !c.historyScroll.isHidden && c.historyButton.title == "返回"); self.shots("hi01-list")
                c.history.onPick?(c.history.items[0]) }),
            (0.4, { let l = c.log.string
                self.check("opening one shows what was said and done", l.contains("我的 Mac 開機多久了？") && l.contains("查看電腦開機多久") && l.contains("已經開機 3 天了！") && !l.contains("Note from the app") && !l.contains("hidden") && !l.contains("up 3 days"))
                self.check("in the role it was started with", self.a.brain.role == .papers && !c.choosing && c.picker.isHidden)
                self.check("and the next message carries it on", self.a.brain.conversation == "new-one" && c.historyScroll.isHidden); self.shots("hi02-open")
                self.press(c.historyButton) }),
            (0.3, { self.press(c.historyButton); self.check("返回 closes the list", c.historyScroll.isHidden && c.historyButton.title == "紀錄"); History.folder = folder.appendingPathComponent("none"); self.press(c.historyButton) }),
            (0.3, { self.check("with nothing saved it says so", c.historyScroll.isHidden && c.log.string.contains("還沒有以前的對話"))
                History.folder = folder; History.discard = { try FileManager.default.removeItem(at: $0) }; self.press(c.historyButton); c.history.onPick?(c.history.items[0]); self.press(c.historyButton) }),
            (0.3, { self.a.chatWindow.makeKey(); move(c.history, 60); self.check("over a record the cursor is a hand and the row lights up", c.history.hover == 1 && NSCursor.current == .pointingHand); self.shots("hi05-hover")
                print("SYSTEM cursor is the hand:", NSCursor.currentSystem?.hotSpot == NSCursor.pointingHand.hotSpot, "key:", self.a.chatWindow.isKeyWindow)
                move(c.history, 200); self.check("below the last one it is not", c.history.hover == nil && NSCursor.current == .arrow)
                move(c.history, 10); c.history.mouseExited(with: NSEvent()); self.check("nor after leaving", c.history.hover == nil && NSCursor.current == .arrow)
                c.historyButton.mouseEntered(with: NSEvent()); self.check("a hand over the button too", NSCursor.current == .pointingHand); c.historyButton.mouseExited(with: NSEvent()) }),
            (0.3, { c.history.press(0); self.check("delete asks first", c.history.armed == 0 && c.history.items.count == 2); self.shots("hi03-confirm"); c.history.press(0) }),
            (0.3, { let left = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
                self.check("then the record goes, and the open conversation with it", c.history.items.map(\.id) == ["old-one"] && !left.contains("new-one.jsonl") && self.a.brain.conversation == nil && self.a.save.role(of: "new-one") == .other && c.picker.isHidden)
                c.history.press(0); c.history.press(0) }),
            (0.3, { self.check("the last one closes the list", c.historyScroll.isHidden && c.log.string.contains("紀錄都刪掉了") && c.choosing && !c.picker.isHidden); self.shots("ro05-hint"); c.input.insertText("/", replacementRange: NSRange(location: NSNotFound, length: 0)) }),
            (0.3, { self.check("typing / shows the commands", !c.slashScroll.isHidden && c.slash.items.count == ChatView.commands.count); move(c.slash, 40); self.check("a hand over a command", c.slash.hover == 1 && NSCursor.current == .pointingHand); self.shots("hi04-slash")
                // Real key presses, the way the keyboard sends them.
                func key(_ code: UInt16, _ ch: String) { c.input.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: self.a.chatWindow.windowNumber, context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code)!) }
                let up = "\u{F700}", down = "\u{F701}"
                self.check("the mouse moves the choice", c.slash.selected == 1)
                key(125, down); self.check("the down key goes on from there", c.slash.selected == 2); key(126, up); key(126, up); self.check("the up key goes back", c.slash.selected == 0)
                key(126, up); self.check("past the top comes the last, scrolled into sight", c.slash.selected == ChatView.commands.count - 1 && c.slash.visibleRect.maxY >= c.slash.bounds.maxY - 1); self.shots("hi07-last"); key(125, down); self.check("and round again", c.slash.selected == 0 && c.input.string == "/")
                for _ in 0..<5 { key(125, down) }; self.shots("hi06-keys"); key(36, "\r"); self.check("Return picks the chosen one: \(c.input.string)", c.input.string == "/\(ChatView.commands[5].name) " && c.slashScroll.isHidden && !self.a.brain.busy)
                c.input.string = ""; c.input.insertText("/", replacementRange: NSRange(location: NSNotFound, length: 0)); self.check("a new list starts at the top", c.slash.selected == 0 && !c.slashScroll.isHidden)
                key(53, "\u{1b}"); self.check("Esc puts it away", c.slashScroll.isHidden && c.input.string == "/")
                c.input.insertText("mo", replacementRange: NSRange(location: NSNotFound, length: 0)) }),
            (0.3, { self.check("and narrows them down", c.slash.items.map(\.name) == ["model"]); c.slash.onPick?(c.slash.items[0]) }),
            (0.3, { self.check("one that needs more waits for it", c.input.string == "/model " && c.slashScroll.isHidden && !self.a.brain.busy); c.input.string = ""; self.say("/config autoCompact=false") }),
            (0.3, { self.check("settings of Claude itself are not changed from here", !self.a.brain.busy && c.log.string.contains("不開放"))
                if CommandLine.arguments.contains("live") { self.say("/usage") } }),
            (CommandLine.arguments.contains("live") ? 25 : 0.1, { if CommandLine.arguments.contains("live") { print("LIVE", c.log.string.suffix(160).replacingOccurrences(of: "\n", with: " / ")); self.check("a command's output is shown", c.log.string.contains("Current session") || c.log.string.contains("額度") || c.log.string.contains("%")) }
                self.say("/clear") }),
            (0.4, { record("asked", [user("把字改大"), pet([["type": "text", "text": "5.1 準備好了"]])], ago: 5); self.a.save.setRole(.upkeep, of: "asked"); self.a.closeChat()
                self.a.changed(Upkeep.Outcome(ok: true, version: "5.1", why: "", conversation: "asked"))
                self.check("after a change of version the conversation that asked for it is back", self.a.chatWindow.isVisible && self.a.brain.conversation == "asked" && self.a.brain.role == .upkeep && c.log.string.contains("把字改大") && c.log.string.contains("已經換上 5.1") && self.a.brain.news?.contains("5.1") == true); self.shots("up01-back")
                self.a.changed(Upkeep.Outcome(ok: false, version: "5.2", why: "新版打不開", conversation: "gone"))
                self.check("and a failed one is told as such", c.log.string.contains("5.2 沒換成") && self.a.brain.news?.contains("failed") == true); self.say("/clear") }),
            (0.4, { self.check("/clear starts over", !c.log.string.contains("不開放") && self.a.brain.conversation == nil); self.finish() }),
        ]
        next()
    }

    /// `--talks`: several conversations at once, against a stand-in for Claude, and copying with a Chinese keyboard.
    func talks() {
        let c = a.chat!, fm = FileManager.default, folder = URL(fileURLWithPath: dir).appendingPathComponent("talks"), tool = folder.appendingPathComponent("claude")
        try? fm.removeItem(at: folder); try! fm.createDirectory(at: folder.appendingPathComponent("records"), withIntermediateDirectories: true)
        // "slow-x" waits until the file go-x is there; "ask-x" wants permission first.
        try! #"""
        #!/bin/zsh
        here="${0:A:h}"; id="fake-$$"; r=""
        for x in "$@"; do [ "$r" = --resume ] && id="$x"; r="$x"; done
        ok() { print -r -- '{"type":"stream_event","event":{"delta":{"type":"text_delta","text":"'$1'"}}}'; print -r -- '{"type":"result","subtype":"success","is_error":false,"result":""}'; }
        while IFS= read -r l; do
          if [[ "$l" == *control_response* ]]; then [[ "$l" == *deny* ]] && ok refused || ok allowed
          elif [[ "$l" == *'"type":"user"'* ]]; then
            print -r -- '{"type":"system","subtype":"init","session_id":"'$id'","model":"fake"}'
            if [[ "$l" == *ask-* ]]; then print -r -- '{"type":"control_request","request_id":"r1","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"ls","description":"看桌面"}}}'
            else n="${l#*slow-}"; n="${n[1]}"; while [ ! -e "$here/go-$n" ]; do /bin/sleep 0.05; done; ok "done-$n"; fi
          fi
        done
        """#.write(to: tool, atomically: true, encoding: .utf8)
        try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        Brain.standIn = tool.path; History.folder = folder.appendingPathComponent("records")
        func go(_ n: String) { fm.createFile(atPath: folder.appendingPathComponent("go-" + n).path, contents: nil) }
        func new() { press(c.view(titled: "新對話")) }
        func state(_ t: Talk) -> String? { c.history.items.first { $0.id == t.brain.conversation }.flatMap(c.history.state) }
        func pick(_ t: Talk) { c.history.onPick?(c.history.items.first { $0.id == t.brain.conversation }!) }
        var one: Talk!, two: Talk!, three: Talk!, four: Talk!
        steps = [
            (1.5, { self.a.openChat(focus: false); self.a.chatWindow.makeKey(); c.choose(.papers); self.say("slow-a") }),
            (1.2, { one = c.talk; self.check("the first is at work", one.brain.busy && one.brain.conversation != nil)
                new(); self.check("a new conversation leaves it at work", one.brain.busy && c.talk !== one && c.choosing && c.log.string.isEmpty && c.sendButton.title == "送出")
                self.check("and the pet goes on working", self.pet.job != nil); self.say("slow-b") }),
            (1.2, { two = c.talk; self.check("two work at once", one.brain.busy && two.brain.busy && one.brain.conversation != two.brain.conversation)
                self.check("each with its own words", c.log.string.contains("slow-b") && !c.log.string.contains("slow-a") && one.text.string.contains("slow-a"))
                self.press(c.historyButton); self.check("the records can be seen meanwhile, with both marked", !c.historyScroll.isHidden && state(one) == "進行中" && state(two) == "進行中"); self.shots("ta01-list")
                c.history.press(0); c.history.press(0); self.check("one at work cannot be deleted", one.brain.busy && two.brain.busy && c.historyScroll.isHidden && c.log.string.contains("停止後才能刪")); go("a") }),
            (0.8, { self.check("the answer goes to the one that was asked", !one.brain.busy && one.text.string.contains("done-a") && !c.log.string.contains("done-a") && two.brain.busy && c.talk === two)
                self.check("and the one on screen says so", c.log.string.contains("做完了") && one.unread && c.historyButton.face == 0xC77A1E); self.shots("ta02-note")
                self.press(c.historyButton); self.check("marked as done", state(one) == "做完了"); pick(one) }),
            (0.3, { self.check("back in the first, the second goes on", c.talk === one && c.log.string.contains("done-a") && one.brain.role == .papers && two.brain.busy && !one.unread && c.historyButton.face == 0x77776F)
                new(); self.say("ask-c") }),
            (1.2, { three = c.talk; self.check("a question is put up", c.card != nil); new(); self.check("it waits with its conversation", c.card == nil && three.waiting.count == 1 && three.brain.busy)
                self.press(c.historyButton); self.check("marked as waiting", state(three) == "等你同意"); self.shots("ta03-waiting"); pick(three); self.check("and is put up again", c.card != nil && c.talk === three); c.card!.onVerdict?(.once) }),
            (0.6, { self.check("the yes reaches it", !three.brain.busy && c.log.string.contains("allowed")); new(); self.say("ask-d"); four = c.talk; new() }),
            (1.2, { self.check("a question from behind never covers another conversation", c.card == nil && four.waiting.count == 1 && c.log.string.contains("等你同意") && c.historyButton.face == 0xC77A1E); self.shots("ta04-behind")
                self.press(c.historyButton); pick(four); self.press(c.card!.buttons[0]) }),
            (0.6, { self.check("the no reaches it", !four.brain.busy && c.log.string.contains("refused")); new(); self.say("slow-e"); new(); self.say("slow-f") }),
            (1.2, { new(); self.say("slow-g"); self.check("no more than three at once, and what was typed stays", !c.brain.busy && c.input.string == "slow-g" && c.parked.filter { $0.brain.busy }.count == 3); self.shots("ta05-full")
                c.input.string = ""; go("b"); go("e"); go("f") }),
            (1.0, { self.check("all come to their end", !c.busy && two.text.string.contains("done-b") && self.pet.job == nil)
                self.press(c.historyButton); pick(two); self.say("slow-b again") }),
            (1.2, { self.check("one that ended behind can be carried on", c.talk === two && !two.brain.busy && two.text.string.components(separatedBy: "done-b").count == 3)
                // The C key of a Bopomofo keyboard.
                let mine = PixelTextView.board; PixelTextView.board = NSPasteboard(name: .init("local.blockpet.selftest")); PixelTextView.board.clearContents()
                func command(_ plain: String, _ with: String, _ code: UInt16) { _ = self.a.chatWindow.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: self.a.chatWindow.windowNumber, context: nil, characters: with, charactersIgnoringModifiers: plain, isARepeat: false, keyCode: code)!) }
                self.a.chatWindow.makeFirstResponder(c.log); command("ㄇ", "a", 0); command("ㄏ", "c", 8)
                let got = PixelTextView.board.string(forType: .string) ?? ""; self.check("Command-C copies the conversation, also with a Chinese keyboard", got.contains("slow-b") && got.contains("done-b") && !got.contains("\u{FFFC}"))
                c.log.setSelectedRange((c.log.string as NSString).range(of: "done-b")); command("c", "c", 8); self.check("or just what is selected", PixelTextView.board.string(forType: .string) == "done-b"); self.shots("ta06-copy")
                PixelTextView.board.releaseGlobally(); PixelTextView.board = mine; self.finish() }),
        ]
        next()
    }

    /// `--battery`: the battery row, the weekly reward for a battery that holds up, and a pet that pants when the Mac runs hot.
    func power() {
        let p = a.panel!, save = pet.save, r = p.raid!
        let lastWeek = PetSave.week(Date().addingTimeInterval(-7 * 86400))
        func tidy() { p.overlay.bubble = nil; p.overlay.toast = nil }
        func heat(_ t: Int) { var s = Stats(); s.cpu = 0.4; s.memTotal = 8 << 30; s.memUsed = 5 << 30; s.pressure = 1; s.diskTotal = 494_000_000_000; s.diskFree = 120_000_000_000; s.thermal = t; p.update(s) }
        var real: BatteryHealth?, xp = 0
        steps = [
            (2, { self.a.monitor.stop(); p.setClock(.morning); r.rig(in: 9999); p.remindAt = .infinity; self.become(.dog, level: 3); p.refreshPet(); self.pet.hold(); tidy()
                for k in ["batteryWeek", "batteryBase"] { save.d.removeObject(forKey: k) }; heat(0); p.update(Hog(name: "Safari", cpu: 1.3)); p.update(BatteryHealth(health: 92, cycles: 396)) }),
            (0.6, { self.check("the first reading starts the week: \(p.overlay.bubble ?? "-")", save.batteryBase == 92 && save.level == 3 && p.overlay.bubble?.contains("電池") == true); self.shot("b01-row")
                tidy(); save.d.set(lastWeek, forKey: "batteryWeek"); p.update(BatteryHealth(health: 92, cycles: 401)) }),
            (0.3, { self.check("a week that kept its health says so: \(p.overlay.toast?.title ?? "-")", p.overlay.toast?.title.contains("維持 92%") == true); self.shot("b02-kept") }),
            (2.2, { self.check("and is worth two levels: Lv.\(save.level)", save.level == 5); tidy(); p.update(BatteryHealth(health: 92, cycles: 402)) }),
            (0.4, { self.check("but only once a week", save.level == 5 && p.overlay.toast?.title.contains("電池") != true); save.d.set(lastWeek, forKey: "batteryWeek"); p.update(BatteryHealth(health: 91, cycles: 410)) }),
            (0.5, { self.check("a week it dropped brings nothing: \(p.overlay.bubble ?? "-")", save.level == 5 && save.batteryBase == 91 && p.overlay.bubble?.contains("掉到 91%") == true)
                tidy(); self.become(.dog, level: 10); p.refreshPet(); self.pet.hold(); tidy(); save.d.set(lastWeek, forKey: "batteryWeek"); xp = save.xp; p.update(BatteryHealth(health: 91, cycles: 411)) }),
            (2.5, { self.check("at the top level it is experience instead", save.xp == xp + 20); tidy(); self.become(.dog, level: 5); p.refreshPet(); self.pet.hold(); tidy(); heat(1) }),
            (0.8, { self.check("a warm Mac makes the pet pant", self.pet.hot && !self.pet.body.tongue.isHidden); self.check("and name what to close: \(p.overlay.bubble ?? "-")", p.overlay.bubble?.contains("Safari") == true); self.shot("b03-hot"); heat(0) }),
            (0.5, { self.check("cool again, tongue in", !self.pet.hot && self.pet.body.tongue.isHidden); p.update(nil as BatteryHealth?)
                DispatchQueue.global().async { let b = SystemMonitor.battery(); DispatchQueue.main.async { real = b } } }),
            (1.5, { self.shot("b04-no-battery"); self.check("the real battery reads like System Settings: \(real.map { "\($0.health)%, \($0.cycles)" } ?? "none")", real != nil && real!.health > 0 && real!.cycles > 0); self.finish() }),
        ]
        next()
    }

    /// `--trash`: the Trash button with a pretend Trash, and sleeping and waking at random.
    func bin() {
        let p = a.panel!, t = p.trash, save = pet.save, r = p.raid!
        var xp = 0, was = 0, lengths: Set<Int> = []
        func tidy() { p.overlay.bubble = nil; p.overlay.toast = nil }
        func fresh(_ n: Int, stuck: Int = 0) { save.d.removeObject(forKey: "trashDay"); t.pretend = n; t.stuck = stuck; xp = save.xp; was = save.level }
        let sweep: [(Double, () -> Void)] = [(0.1, { self.slot(6) }), (5.9, {})]
        steps = [
            (2, { p.setClock(.morning); r.rig(in: 9999); p.remindAt = .infinity; self.become(.dog, level: 4); save.xp = 149; p.refreshPet(); self.pet.hold(); self.slot(6) }),
            (0.4, { self.check("an empty Trash is left alone: \(p.overlay.bubble ?? "-")", t.step == .idle && t.swept == 0 && save.xp == 149 && p.overlay.bubble?.contains("空的") == true); t.pretend = 12; p.lookAt = 0 }),
            (4, { tidy(); self.check("the button counts", p.slots[6].badge == 12); self.shot("t01-badge"); p.remindAt = 0; p.lookAt = 0 }),
            (3, { self.check("the pet brings it up: \(p.overlay.bubble ?? "-")", p.overlay.bubble?.contains("12 個") == true); self.shot("t02-reminder"); let d = p.remindAt - Date().timeIntervalSince1970; self.check("and not again for \(Int(d / 60)) minutes", d > 2600 && d < 5401 && save.d.double(forKey: "trashRemind") == p.remindAt); p.lookAt = 0 }),
            (8, { self.check("quiet until then", p.overlay.bubble == nil); self.slot(6) }),
            (0.5, { self.check("one press starts a countdown", t.step == .counting(5) && p.slots[6].alarm && t.swept == 0); self.shot("t03-countdown") }),
            (2, { self.check("\(p.slots[6].title)", p.slots[6].title == "取消 3"); self.slot(6) }),
            (4, { self.check("another press calls it off", t.step == .idle && t.swept == 0 && t.pretend == 12 && save.xp == 149 && p.slots[6].badge == 12 && !p.slots[6].alarm) }), (0.1, { fresh(12); self.slot(6) }),
            (1, { self.a.run(false); self.check("hiding the panel calls it off too", t.step == .idle); self.a.run(true) }), (5, { self.check("nothing was deleted", t.swept == 0 && t.pretend == 12) }),
        ] + sweep + [
            (0.2, { self.shot("t04-done"); self.check("then it is emptied, once", t.swept == 1 && t.pretend == 0 && t.step == .idle && p.slots[6].badge == 0); self.check("and the pet goes up a whole level: \(xp) to \(save.xp)", save.level == 5 && save.xp == 235); self.check("its den too", p.den.level == 5) }),
            (1, { self.shot("t05-after") }), (8, { self.check("the bonus is for once a day", !save.trashBonusWaits); t.pretend = 30; xp = save.xp }),
        ] + sweep + [
            (0.2, { self.check("after that a little experience", save.xp == xp + 20 && t.swept == 2); fresh(25) }),
        ] + sweep + [
            (0.2, { self.check("twenty things: two levels, \(xp) to \(save.xp)", was == 6 && save.level == 8 && t.swept == 3); self.become(.cat, level: 2); fresh(120) }),
        ] + sweep + [
            (0.2, { self.check("a hundred: three levels", save.level == 5 && self.pet.kind == .cat) }), (8, { self.check("grown to match", self.pet.form == save.form && !self.pet.isEvolving); fresh(5, stuck: 5) }),
        ] + sweep + [
            (1.2, { self.check("nothing cleared, nothing earned: \(p.overlay.toast?.title ?? "-")", save.xp == xp && save.trashBonusWaits && t.step == .idle); self.shot("t06-stuck"); fresh(5); t.refuse = true; self.slot(6) }),
            (0.5, { self.check("not allowed: \(p.overlay.toast?.title ?? "-")", t.step == .idle && save.xp == xp && t.pretend == 5); self.shot("t07-refused"); t.refuse = false; self.become(.bear, level: 10); fresh(40) }),
        ] + sweep + [
            (0.2, { self.check("at the top level the day's bonus is not used up", save.level == 10 && save.d.string(forKey: "trashDay") == nil); self.become(.dog, level: 3); p.refreshPet(); fresh(7); r.rig(wave: 1, in: 0.01) }),
            (1.5, { r.hurry() }), (1.5, { self.check("a fight", r.phase == .fight); self.slot(6) }), (0.4, { self.check("no emptying during it: \(p.overlay.bubble ?? "-")", t.step == .idle && r.phase == .fight && t.pretend == 7); for f in r.battle!.foes { f.hp = 1 } }),
            (6, { self.check("the fight is over", r.phase == .quiet); xp = save.xp; was = save.level; r.rig(wave: 2, in: 0.01) }), (1.5, { self.slot(6) }), (1, { r.hurry() }),
            (5, { for f in r.battle?.foes ?? [] { f.hp = f.maxHP }; self.check("emptied while monsters were arriving: the levels wait", t.swept == 7 && save.xp == xp && r.phase == .fight); r.battle?.pet.hp = 999; for f in r.battle?.foes ?? [] { f.hp = 1 } }),
            (6, { self.check("and come after the fight: \(xp) to \(save.xp)", r.phase == .quiet && save.level == was + 1 && save.xp > xp + 40); r.rig(in: 9999); tidy(); t.pretend = 8; p.setCompact(true); p.lookAt = 0 }),
            (3, { p.mouseEntered(with: NSEvent()); tidy(); self.check("the small view has the button as well", !p.minis[6].isHidden && p.minis[6].frame.maxY < p.sceneRect.maxY); self.shot("t08-compact"); p.setCompact(false) }),
            // Sleep.
            (0.5, { tidy(); self.pet.naps = true; for _ in 0..<12 { self.pet.toggleSleep(); lengths.insert(Int(self.pet.wakesIn)); self.check("by day it sleeps \(Int(self.pet.wakesIn)) s", (60...420).contains(self.pet.wakesIn)); self.pet.toggleSleep(); self.check("and stays up \(Int(self.pet.sleepyIn)) s", (180...900).contains(self.pet.sleepyIn)) }; self.check("never the same", lengths.count > 8); self.pet.hold(); self.pet.rig(sleepyIn: 0) }),
            (0.4, { self.check("nods off by itself: \(p.overlay.bubble ?? "-")", self.pet.mode == .sleep); self.shot("t09-sleepy") }),
            (5, { self.check("in its den", self.pet.resting && p.slots[3].title == "起床"); self.pet.rig(wakesIn: 0) }),
            (0.4, { self.check("and wakes by itself: \(p.overlay.bubble ?? "-")", self.pet.mode != .sleep && self.pet.sleepyIn > 100 && p.slots[3].title == "睡覺"); self.slot(3) }),
            (4, { self.check("sent to bed with the button", self.pet.resting); self.pet.rig(wakesIn: 0) }), (0.4, { self.check("it wakes by itself as well", self.pet.mode != .sleep); self.click(self.petPoint()); self.pet.rig(sleepyIn: 0); self.click(self.petPoint()) }),
            (3, { self.check("never while being petted", self.pet.mode != .sleep); p.setClock(.night) }),
            (5, { self.pet.naps = false; if self.pet.mode == .sleep { self.pet.toggleSleep() }; self.pet.hold(); self.pet.toggleSleep(); self.check("by night it sleeps longer: \(Int(self.pet.wakesIn)) s", (480...1500).contains(self.pet.wakesIn)); self.finish() }),
        ]
        next()
    }

    /// `--layer`: the panel among other apps' windows.
    func layers() {
        let w = a.window!, c = a.chatWindow!
        /// The place of each of our windows among all ordinary ones, front to back, and how many there are.
        func places() -> (panel: Int?, chat: Int?, all: Int) {
            let l = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as! [[String: Any]]).filter { $0["kCGWindowLayer"] as? Int == 0 }.map { $0["kCGWindowNumber"] as! Int }
            return (l.firstIndex(of: w.windowNumber), l.firstIndex(of: c.windowNumber), l.count)
        }
        /// Behind every ordinary window, on the desktop, and still drawn there.
        func onDesk(_ x: NSWindow) -> Bool {
            x.level.rawValue < 0 && (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]).contains { $0["kCGWindowNumber"] as? Int == x.windowNumber }
        }
        steps = [
            (1, { self.check("out of the way is the default", self.a.layer == .auto && w.level == .normal); self.a.comeForward() }),
            (0.5, { let q = places(); print("ordinary windows on screen:", q.all); self.check("in front after a click on it", q.panel == 0) ; self.check("with other windows to compare", q.all > 1); self.a.stepBack() }),
            (0.5, { let q = places(); self.check("behind all of them when another is used, resting on the desktop", q.panel == nil && onDesk(w) && w.isVisible); self.check("the menu offers it back", self.a.menu().items[0].title == "叫到最前面"); self.a.comeForward() }),
            (0.5, { self.check("and brings it back", places().panel == 0 && self.a.menu().items[0].title == "隱藏面板"); self.a.openChat(focus: false) }),
            (0.5, { let q = places(); self.check("the chat is in front of it", q.chat == 0 && q.panel == 1); self.a.stepBack() }),
            (0.5, { let q = places(); self.check("both go back", q.chat == nil && q.panel == nil && onDesk(w) && onDesk(c)); self.a.chat.onNeedsUser?() }),
            (0.5, { let q = places(); self.check("a question from Claude brings both forward", q.chat == 0 && q.panel == 1); self.a.closeChat(); self.a.panel.trash.pretend = 3; self.slot(6) }),
            (0.6, { self.check("counting down", self.a.panel.trash.isCounting); self.a.stepBack(); self.check("it stays on top so it can be stopped", w.level == .floating) }),
            (6, { let q = places(); self.check("then goes back", q.panel == nil && onDesk(w) && self.a.panel.trash.swept == 1); self.a.layer = .top; self.a.stepBack() }),
            (0.5, { self.check("always on top, if that is chosen", w.level == .floating && places().panel == nil); self.a.layer = .desk; self.check("or on the desktop", w.level.rawValue < 0); self.a.layer = .auto }),
            (0.5, { self.check("and back to automatic", w.level == .normal && places().panel == 0); self.finish() }),
        ]
        next()
    }

    /// `--den`: all ten dens, moving in, going to bed, and losing it all.
    func dens() {
        let p = a.panel!, save = pet.save
        func tidy() { p.overlay.bubble = nil; p.overlay.toast = nil }
        func inDen() -> Bool { hypot(pet.root.position.x - p.den.bed.x, pet.root.position.z - p.den.bed.y) < 0.1 }
        steps = [(0.5, { p.setClock(.morning) }), (3.5, {})]
        for l in 1...10 { steps += [(0.1, { self.become(.dog, level: l); p.refreshPet(); self.pet.root.position.x = -0.9; self.pet.root.position.z = 0.2; self.pet.hold(); self.check("level \(l): \(Den.name(l))", p.den.level == l) }), (0.9, { tidy(); self.shot(String(format: "d%02d", l)) })] }
        for (i, s) in Species.allCases.enumerated() { for (k, l) in [2, 5, 10].enumerated() { steps += [
            (0.1, { self.become(s, level: l); p.refreshPet(); self.pet.root.position.x = -0.9; self.pet.root.position.z = 0.2; self.pet.hold() }), (0.3, { if k == 1 { self.click({ let v = p.sceneView.projectPoint(SCNVector3(Den.spot.x + 0.45, 1.1, Den.spot.y + 0.3)); return NSPoint(x: p.sceneRect.minX + v.x, y: p.sceneRect.maxY - v.y) }()) } else { self.slot(3) }; self.check("\(s.rawValue) \(l): \(k == 1 ? "a click on the den" : "the button") sends it to bed", self.pet.mode == .sleep && !self.pet.resting) }),
            (4.2, { tidy(); self.check("\(s.rawValue) \(l): and it lies in its den", self.pet.resting && inDen() && self.pet.altitude < 0.05); self.shot("e\(i)\(k)-\(s.rawValue)"); self.slot(3) }), (0.3, { self.check("up again", self.pet.mode == .idle) })] } }
        steps += [
            (0.1, { self.become(.dog, level: 2); p.refreshPet(); tidy(); self.pet.root.position.x = -0.9; self.pet.root.position.z = 0.2; self.pet.hold() }), (0.4, { save.xp = 39; self.click(self.petPoint()) }),
            (0.15, { self.shot("f1-upgrade"); self.check("levelling up improves the den at once", p.den.level == 3) }), (0.15, { self.shot("f2-upgrade") }),
            (4, { self.shot("f3-upgraded"); self.become(.cat, level: 7); p.refreshPet() }), (1, { tidy(); self.check("every pet has its own den", p.den.species == .cat && p.den.level == 7); p.choose(.dog) }),
            (1, { self.check("and goes back to it", p.den.species == .dog && p.den.level == 3); self.become(.dog, level: 10); p.refreshPet(); tidy(); self.pet.die(watched: true) }),
            (0.12, { self.check("a pet that dies loses its den too", p.den.level == 1); self.shot("f4-collapse") }), (0.2, { self.shot("f5-collapse") }), (3.2, { tidy(); self.shot("f6-box-again"); self.check("gear stays", save.best == 10) }),
            (0.1, { self.slot(5); p.bag.tab = 1 }), (0.3, { self.shot("f7-bag"); p.bag.tab = 0; p.closeList(); self.become(.dragon, level: 8); p.refreshPet(); p.setClock(.night) }), (5, { tidy(); self.shot("f8-night"); p.setClock(.morning); self.become(.bear, level: 10); p.refreshPet(); p.setThird(true) }),
            (3.5, { tidy(); self.shot("f9-third"); self.finish() }),
        ]
        next()
    }

    /// `--beasts`: every monster at every stage.
    func beasts() {
        let p = a.panel!
        p.setClock(CommandLine.arguments.contains("night") ? .night : .morning)
        pet.root.isHidden = true
        var shown: [Beast] = []
        func line(_ k: [(Foe, Int, CGFloat)]) {
            shown.forEach { $0.node.removeFromParentNode() }; shown = []
            for (f, t, x) in k { let b = Beast(f, tier: t), g = Fighter(foe: f, level: [1, 3, 6][t], id: 1, among: 3, at: CGPoint(x: x, y: f == .boss ? 0 : 0.6)); g.yaw = 0.35; b.setLight(p.world.light); b.pose(g, 0.1); p.world.scene.rootNode.addChildNode(b.node); shown.append(b) }
        }
        steps = [(4, {})]
        for f in [Foe.shroom, .golem, .wisp] { steps += [(0.1, { line([(f, 0, -1.5), (f, 1, -0.1), (f, 2, 1.4)]) }), (0.5, { p.overlay.bubble = nil; p.overlay.toast = nil; self.shot("b-\(f.rawValue)") })] }
        steps += [(0.1, { line([(.boss, 2, 0), (.shroom, 2, -1.7)]); p.world.omen = 1 }), (0.6, { self.shot("b-boss"); self.finish() })]
        next()
    }

    /// `--skills <species>`: a film of each battle skill as it is used, against monsters that cannot die.
    func skills(_ s: Species) {
        let p = a.panel!, r = p.raid!
        steps = [(0.5, { p.setClock(.morning); self.become(s, level: 10); r.rig(wave: 5, in: 0); r.hurry(); r.rig(in: 0.1) }), (4, {})]
        for k in s.skills where !k.passive { steps += [
            (0.2, { guard let b = r.battle else { return }; p.overlay.bubble = nil; p.overlay.toast = nil
                for f in b.foes { f.hp = f.maxHP; f.stun = 0.2; f.burnT = 0; f.slow = 0 }
                b.pet.hp = b.pet.maxHP * 0.5; b.pet.shield = 0; b.pet.reflect = 0; b.pet.hover = 0; b.pet.dodge = 0; b.pet.stun = 0
                for x in s.skills { b.pet.ready[x.id] = x.id == k.id ? 0 : 99 }; b.pet.pause = 0; b.pet.busy = 0 }),
            (0.22, { self.shot("k-\(s.rawValue)-\(k.level)a") }), (0.16, { self.shot("k-\(s.rawValue)-\(k.level)b") }), (0.2, { self.shot("k-\(s.rawValue)-\(k.level)c") }), (0.3, { self.shot("k-\(s.rawValue)-\(k.level)d") })] }
        steps += [(0, { self.finish() })]
        next()
    }

    func start() {
        pet.naps = false
        if let i = CommandLine.arguments.firstIndex(of: "--idle") {   // sits still for measuring: --idle <seconds> [third]
            if CommandLine.arguments.contains("fight") {   // an endless boss fight, shown or hidden
                let r = a.panel.raid!; become(.dragon, level: 10); a.panel.refreshPet()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { r.rig(wave: 7, in: 0.01) }; DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { r.hurry() }
                Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in for f in r.battle?.foes ?? [] { f.hp = f.maxHP }; if let b = r.battle { b.pet.hp = b.pet.maxHP } }
            }
            if CommandLine.arguments.contains("hidden") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.a.toggleVisible() } }
            if CommandLine.arguments.contains("third") { a.panel.setThird(true) }
            if CommandLine.arguments.contains("walk") { a.panel.setThird(true); a.panel.player.keys = ["w", "a"]; Sound.shared.setUp(a.defaults, silent: false); Sound.shared.volume = 0.011 }
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(CommandLine.arguments[i + 1])!) { self.finish() }; return
        }
        if CommandLine.arguments.contains("--play") { setvbuf(stdout, nil, _IOLBF, 0); play(); return }
        if CommandLine.arguments.contains("--layer") { setvbuf(stdout, nil, _IOLBF, 0); layers(); return }
        if let i = CommandLine.arguments.firstIndex(of: "--task") { setvbuf(stdout, nil, _IOLBF, 0); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.realTask(CommandLine.arguments[i + 1]) }; return }
        if CommandLine.arguments.contains("--history") { setvbuf(stdout, nil, _IOLBF, 0); past(); return }
        if CommandLine.arguments.contains("--talks") { setvbuf(stdout, nil, _IOLBF, 0); talks(); return }
        if CommandLine.arguments.contains("--battery") { setvbuf(stdout, nil, _IOLBF, 0); power(); return }
        if CommandLine.arguments.contains("--trash") { setvbuf(stdout, nil, _IOLBF, 0); bin(); return }
        if CommandLine.arguments.contains("--den") { setvbuf(stdout, nil, _IOLBF, 0); dens(); return }
        if CommandLine.arguments.contains("--raid") { setvbuf(stdout, nil, _IOLBF, 0); raids(); return }
        if CommandLine.arguments.contains("--beasts") { beasts(); return }
        if let i = CommandLine.arguments.firstIndex(of: "--skills") { skills(Species(rawValue: CommandLine.arguments[i + 1])!); return }
        if CommandLine.arguments.contains("--fly") { setvbuf(stdout, nil, _IOLBF, 0); fly(); return }
        if CommandLine.arguments.contains("--hands") { setvbuf(stdout, nil, _IOLBF, 0); hands(); return }
        if CommandLine.arguments.contains("--looks") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.looks() }; return }
        let home = NSHomeDirectory()
        check("home-wide rules are refused", ["/" + home + "/**", home, "~/**", "//**", "/Users/**"].allSatisfy(Brain.coversHome))
        check("narrow rules are kept", !["/" + home + "/Desktop/**", "open -a Calculator", "~/Desktop/**"].contains(where: Brain.coversHome))
        if CommandLine.arguments.contains("--live") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.live() }; return }
        if let i = CommandLine.arguments.firstIndex(of: "--say") { setvbuf(stdout, nil, _IOLBF, 0); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.everyday(Array(CommandLine.arguments[(i + 1)...])) }; return }
        if CommandLine.arguments.contains("--jobs") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.jobs() }; return }
        var xp = 0, full = 0.0, from = SCNVector3Zero
        steps = [
            (2.6, { self.shot("1-idle"); xp = self.pet.save.xp; self.click(self.petPoint()) }),
            (0.35, { self.shot("2-pat"); self.check("clicking the pet pats it", self.pet.mode == .happy && self.pet.save.xp == xp + 1) }),
            (2.0, { full = self.pet.save.fullness; self.slot(1); self.check("feed drops food", self.pet.hasFood && self.pet.mode == .toFood) }),
            (1.6, { self.shot("3-feed") }),
            (3.0, { self.check("eating fills the pet", self.pet.save.fullness > full + 20 && !self.pet.hasFood) }),
            (1.5, { xp = self.pet.save.xp; self.slot(2); self.check("ball is thrown", self.pet.hasBall && self.pet.mode == .chase) }),
            (0.7, { self.shot("4-ball") }),
            (2.2, { self.shot("5-fetch") }),
            (4.5, { self.check("ball is fetched", !self.pet.hasBall && self.pet.save.xp == xp + 5) }),
            (1.0, { self.slot(3); self.check("sleep", self.pet.mode == .sleep) }),
            (3.4, { self.shot("6-sleep"); self.slot(3); self.check("wake", self.pet.mode != .sleep) }),
            (0.5, { self.slot(4); self.check("memory list opens", self.a.panel.overlay.apps?.count == 5) }),
            (0.3, { self.shot("7-list"); self.slot(4); self.check("memory list closes", self.a.panel.overlay.apps == nil) }),
            (0.3, { from = self.pet.root.position; self.click(NSPoint(x: from.x > 0 ? 75 : 245, y: 190)); self.check("clicking grass calls the pet", self.pet.mode == .walk) }),
            (1.0, { self.check("pet moved", abs(self.pet.root.position.x - from.x) > 0.3) }),
            (0.1, { self.pet.save.fullness = 10; var s = Stats(); s.cpu = 0.97; s.memTotal = 8 << 30; s.memUsed = 7_900_000_000; s.pressure = 4; s.diskTotal = 494_000_000_000; s.diskFree = 20_000_000_000
                self.a.monitor.stop(); self.a.panel.update(s); self.a.panel.setClock(.night) }),
            (3.6, { self.shot("8-stressed-night"); self.a.panel.setClock(.morning) }),
            (3.6, { self.shot("9-noon") }),
            (0.1, { UserDefaults().removePersistentDomain(forName: "local.blockpet.selftest"); print(self.failures == 0 ? "ALL PASSED" : "\(self.failures) FAILED"); exit(self.failures == 0 ? 0 : 1) }),
        ]
        next()
    }
    func next() {
        guard !steps.isEmpty else { return }
        let s = steps.removeFirst()
        DispatchQueue.main.asyncAfter(deadline: .now() + s.0) { s.1(); self.next() }
    }
}
