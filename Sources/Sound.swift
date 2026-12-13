import AVFoundation

/// Plays the effects and the background music. All built-in audio is original, rendered by Bake.swift when the app is built.
final class Sound: NSObject, AVAudioPlayerDelegate {
    static let shared = Sound()
    private var d = UserDefaults.standard, silent = false
    private let q = DispatchQueue(label: "blockpet.sound")
    private var effectsByName: [String: [AVAudioPlayer]] = [:]   // used on q only
    private let folder = Bundle.main.resourceURL!.appendingPathComponent("Audio")
    private let own = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("BlockPet/Music")
    private(set) var tune: AVAudioPlayer?, playing = ""
    private var awake = false, rest: Timer?, lastTune = ""
    /// Names of effects asked for, kept only during the self-test.
    private(set) var heard: [String] = []
    var hour = 12.0 { didSet { if mood(hour) != mood(oldValue) { moodChanged() } } }

    var music: Bool { get { d.object(forKey: "music") as? Bool ?? true } set { d.set(newValue, forKey: "music"); newValue ? start() : stop() } }
    var effects: Bool { get { d.object(forKey: "effects") as? Bool ?? true } set { d.set(newValue, forKey: "effects") } }
    var volume: Float { get { d.object(forKey: "volume") as? Float ?? 0.5 } set { d.set(newValue, forKey: "volume"); (march ?? tune)?.setVolume(level, fadeDuration: 0.3) } }
    private var level: Float { silent ? 0 : volume * 0.55 }

    /// 0 silent, 1 effects only, 2 music as well.
    var stage: Int { music ? 2 : effects ? 1 : 0 }
    func cycle() { switch stage { case 2: effects = true; music = false; case 1: effects = false; default: effects = true; music = true } }

    func setUp(_ d: UserDefaults, silent: Bool) { self.d = d; self.silent = silent }

    // MARK: Effects

    func play(_ name: String, _ v: Float = 1) {
        if silent { heard.append(name); if heard.count > 500 { heard.removeFirst(250) } }
        guard effects, !silent, v > 0.01 else { return }
        let vol = min(1, v * volume * 1.3)
        q.async { [self] in
            let set = effectsByName[name] ?? {
                // Variants are numbered: step-1, step-2 and so on.
                let s = (1...4).compactMap { i -> AVAudioPlayer? in try? AVAudioPlayer(contentsOf: folder.appendingPathComponent("\(name)-\(i).wav")) }
                effectsByName[name] = s
                return s
            }()
            guard let p = set.filter({ !$0.isPlaying }).randomElement() ?? set.first else { return }
            p.currentTime = 0; p.volume = vol; p.play()
        }
    }

    // MARK: Music

    private func mood(_ h: Double) -> String { h >= 5.5 && h < 16.5 ? "day" : h >= 16.5 && h < 19.5 ? "dusk" : "night" }
    private func files(_ u: URL) -> [URL] { ((try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? []).filter { !$0.lastPathComponent.hasPrefix(".") }.sorted { $0.path < $1.path } }
    var hasOwn: Bool { !files(own).isEmpty }
    func builtIn(_ mood: String) -> [URL] { files(folder).filter { $0.lastPathComponent.hasPrefix(mood) && $0.pathExtension == "m4a" } }

    func setAwake(_ on: Bool) {
        guard on != awake else { return }
        awake = on
        if on { if !marching.isEmpty { march?.play() } else if let t = tune, music { t.play() } else { start() } } else { tune?.pause(); march?.pause(); rest?.invalidate() }
    }
    private func start() {
        rest?.invalidate()
        guard awake, music, tune == nil, marching.isEmpty else { return }
        let mine = files(own), list = mine.isEmpty ? builtIn(mood(hour)) : mine
        guard let f = list.filter({ $0.lastPathComponent != lastTune }).randomElement() ?? list.first, let p = try? AVAudioPlayer(contentsOf: f) else { return }
        lastTune = f.lastPathComponent; playing = lastTune
        p.delegate = self; p.volume = 0; tune = p
        p.play(); p.setVolume(level, fadeDuration: 2)
    }
    private func stop() {
        rest?.invalidate(); march?.stop(); march = nil
        guard let p = tune else { return }
        tune = nil; playing = ""; p.delegate = nil
        p.setVolume(0, fadeDuration: 1.2)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { p.stop() }
    }
    private func pause(_ range: ClosedRange<Double>) {
        rest?.invalidate()
        rest = Timer.scheduledTimer(withTimeInterval: .random(in: range), repeats: false) { [weak self] _ in self?.start() }
    }
    // MARK: Battle music

    private var march: AVAudioPlayer?
    private(set) var marching = ""
    /// Takes over from the background music for as long as the fight lasts; nil gives it back.
    func fight(_ name: String?) {
        guard marching != name ?? "" else { return }
        if let m = march { march = nil; m.setVolume(0, fadeDuration: 1); DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { m.stop() } }
        marching = name ?? ""
        guard let name else { if awake, music { if let t = tune { t.play(); t.setVolume(level, fadeDuration: 2) } else { pause(2...4) } }; return }
        tune?.setVolume(0, fadeDuration: 0.5); let quiet = tune
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in if self?.marching != "" { quiet?.pause() } }
        guard awake, music, let p = try? AVAudioPlayer(contentsOf: folder.appendingPathComponent("\(name)-1.m4a")) else { return }
        p.numberOfLoops = -1; p.volume = 0; march = p
        p.play(); p.setVolume(level, fadeDuration: 0.4)
    }
    private func moodChanged() { guard tune != nil, !hasOwn, marching.isEmpty else { return }; stop(); pause(2...3) }
    /// A quiet spell between pieces, so it never becomes a loop.
    func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully ok: Bool) { if p === tune { tune = nil; playing = ""; pause(20...60) } }

    /// Copies the chosen files and plays those instead. Returns how many can be played.
    func useOwn(_ urls: [URL]) -> Int {
        let good = urls.filter { (try? AVAudioPlayer(contentsOf: $0)) != nil }
        guard !good.isEmpty else { return 0 }
        useBuiltIn(restart: false)
        try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        for u in good { try? FileManager.default.copyItem(at: u, to: own.appendingPathComponent(u.lastPathComponent)) }
        stop(); music = true
        return files(own).count
    }
    func useBuiltIn(restart: Bool = true) {
        for f in files(own) { try? FileManager.default.removeItem(at: f) }   // only the copies made by useOwn
        if restart { stop(); start() }
    }
}
