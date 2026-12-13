import AVFoundation

/// Composes and renders every sound in the app, run once by build.sh. Nothing is sampled from any game.
enum Bake {
    static let rate = 44100.0
    typealias Wave = [Float]
    struct Stereo { var l: Wave, r: Wave; init(_ s: Double) { l = Wave(repeating: 0, count: Int(s * rate)); r = l } }

    static func all(_ dir: String) {
        effects(dir); battle(dir)
        for s in songs { save(compose(s), "\(dir)/\(s.file).m4a", peak: 0.7) }
        for s in marches { save(march(s), "\(dir)/\(s.file).m4a", peak: 0.7) }
    }

    // MARK: Files

    static func save(_ t: Stereo, _ path: String, peak: Float) {
        let m = max(t.l.map(abs).max()!, t.r.map(abs).max()!), k = m > 0 ? peak / m : 1, n = t.l.count
        let f = try! AVAudioFile(forWriting: URL(fileURLWithPath: path), settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 112_000])
        let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(n))!
        b.frameLength = AVAudioFrameCount(n)
        for i in 0..<n { b.floatChannelData![0][i] = t.l[i] * k; b.floatChannelData![1][i] = t.r[i] * k }
        try! f.write(from: b)
    }
    static func wav(_ w: Wave, _ path: String, peak: Float = 0.7) {
        let m = w.map(abs).max()!, k = m > 0 ? peak / m : 1
        let f = try! AVAudioFile(forWriting: URL(fileURLWithPath: path), settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false])
        let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(w.count))!
        b.frameLength = AVAudioFrameCount(w.count)
        for i in w.indices { b.floatChannelData![0][i] = w[i] * k * Float(min(1, Double(w.count - 1 - i) / 200)) }   // no click at the end
        try! f.write(from: b)
    }

    // MARK: Building blocks

    /// Resonant filter whose frequency may move: returns (low, band).
    struct Filter {
        var lo = 0.0, bd = 0.0
        mutating func run(_ x: Double, _ hz: Double, _ q: Double) -> (Double, Double) {
            let g = tan(.pi * min(hz, rate * 0.45) / rate), k = 1 / q, a = 1 / (1 + g * (g + k))
            let v = x - lo, v1 = a * bd + g * a * v, v2 = lo + g * v1
            bd = 2 * v1 - bd; lo = 2 * v2 - lo
            return (v2, v1 * k)
        }
    }
    /// Linear interpolation through points spread evenly over 0...1.
    static func curve(_ p: [Double], _ u: Double) -> Double {
        let x = max(0, min(0.9999, u)) * Double(p.count - 1), i = Int(x)
        return p[i] + (p[i + 1] - p[i]) * (x - Double(i))
    }
    static func make(_ s: Double, _ f: (Double) -> Double) -> Wave { (0..<Int(s * rate)).map { Float(f(Double($0) / rate)) } }
    static func add(_ a: inout Wave, _ b: Wave, at s: Double, _ k: Float = 1) {
        let o = Int(s * rate)
        if a.count < o + b.count { a += Wave(repeating: 0, count: o + b.count - a.count) }
        for i in b.indices { a[o + i] += b[i] * k }
    }

    /// An animal throat: a buzzing source through moving mouth shapes.
    static func throat(_ s: Double, pitch: [Double], f1: [Double], f2: [Double], breath: Double, growl: (Double, Double) = (0, 0), loud: [Double], seed: UInt64) -> Wave {
        var r = RNG(seed), ph = 0.0, a = Filter(), b = Filter(), c = Filter()
        return make(s) { t in
            let u = t / s, hz = curve(pitch, u) * (1 + 0.012 * sin(t * 2 * .pi * 6.5))
            ph = (ph + hz / rate).truncatingRemainder(dividingBy: 1)
            let buzz = (ph < 0.22 ? sin(.pi * ph / 0.22) : 0) * 2.6 - 0.36 + (r.unit() * 2 - 1) * breath
            let rough = 1 - growl.1 * (0.5 + 0.5 * sin(t * 2 * .pi * growl.0))
            let x = a.run(buzz, curve(f1, u), 5).1 + 0.95 * b.run(buzz, curve(f2, u), 7).1 + 0.25 * c.run(buzz, 300, 0.7).0
            return tanh(x * 1.6 * rough) * curve(loud, u)
        }
    }
    static func noise(_ s: Double, _ hz: [Double], q: Double, loud: [Double], seed: UInt64) -> Wave {
        var r = RNG(seed), f = Filter()
        return make(s) { t in f.run(r.unit() * 2 - 1, curve(hz, t / s), q).1 * curve(loud, t / s) }
    }
    static func ping(_ s: Double, _ parts: [(Double, Double, Double)]) -> Wave {   // frequency, strength, decay time
        make(s) { t in parts.reduce(0) { $0 + $1.1 * sin(2 * .pi * $1.0 * t) * exp(-t / $1.2) } * min(1, t / 0.002) }
    }
    static func bell(_ midi: Double, _ s: Double = 1.2) -> Wave {
        let f = 440 * pow(2, (midi - 69) / 12)
        return ping(s, [(f, 1, s * 0.32), (f * 2.0, 0.35, s * 0.18), (f * 3.01, 0.22, s * 0.1), (f * 5.4, 0.08, s * 0.04)])
    }

    /// A room made of echoes that feed each other.
    static func room(_ x: Wave, _ y: Wave, size: Double, wet: Float, tail: Double) -> Stereo {
        var out = Stereo(Double(x.count) / rate + tail)
        let n = out.l.count
        func side(_ spread: Int) -> Wave {
            var sum = Wave(repeating: 0, count: n)
            for len in [1423, 1559, 1693, 1811, 1949, 2083, 2207, 2341] {
                var buf = Wave(repeating: 0, count: len + spread), i = 0, damp: Float = 0
                let fb = Float(size)
                for k in 0..<n {
                    let o = buf[i]; damp = o * 0.62 + damp * 0.38
                    buf[i] = (k < x.count ? (x[k] + y[k]) * 0.5 : 0) + damp * fb
                    i = i + 1 == buf.count ? 0 : i + 1
                    sum[k] += o * 0.125
                }
            }
            for len in [557, 443, 337, 229] {
                var buf = Wave(repeating: 0, count: len + spread), i = 0
                for k in 0..<n { let o = buf[i], v = sum[k] + o * 0.5; buf[i] = v; sum[k] = o - v * 0.5; i = i + 1 == buf.count ? 0 : i + 1 }
            }
            return sum
        }
        let a = side(0), b = side(29)
        for k in 0..<n { out.l[k] = (k < x.count ? x[k] : 0) + a[k] * wet; out.r[k] = (k < y.count ? y[k] : 0) + b[k] * wet }
        return out
    }
    static func echo(_ w: Wave, _ wet: Float = 0.6, tail: Double = 0.7) -> Wave { let s = room(w, w, size: 0.78, wet: wet, tail: tail); return zip(s.l, s.r).map { ($0 + $1) / 2 } }

    // MARK: Effects

    static func effects(_ dir: String) {
        func out(_ n: String, _ w: [Wave], _ peak: Float = 0.7) { for (i, x) in w.enumerated() { wav(x, "\(dir)/\(n)-\(i + 1).wav", peak: peak) } }
        let bite = [0, 1, 0.85, 0.5, 0.15, 0]
        func bark(_ k: Double, _ s: Double, _ seed: UInt64, _ growl: Double) -> Wave {
            throat(s, pitch: [300 * k, 560 * k, 500 * k, 330 * k], f1: [500 * k, 1050 * k, 900 * k, 500 * k], f2: [1500 * k, 2100 * k, 1700 * k, 1200 * k], breath: 0.35, growl: (31, growl), loud: bite, seed: seed)
        }
        func twice(_ a: Wave, _ b: Wave, _ gap: Double) -> Wave { var w = a; add(&w, b, at: gap, 0.85); return w }
        out("dog", [twice(bark(1, 0.15, 1, 0), bark(1.06, 0.14, 2, 0), 0.2), bark(1.1, 0.17, 3, 0), twice(bark(0.95, 0.15, 4, 0), bark(1, 0.18, 5, 0), 0.19)])
        out("big-dog", [twice(bark(0.42, 0.3, 6, 0.4), bark(0.4, 0.34, 7, 0.4), 0.36), bark(0.38, 0.42, 8, 0.5)].map { echo($0, 0.4) })
        func meow(_ k: Double, _ s: Double, _ seed: UInt64) -> Wave {
            throat(s, pitch: [430 * k, 640 * k, 690 * k, 600 * k, 430 * k], f1: [320, 620, 980, 820, 430], f2: [2400, 2100, 1600, 1150, 850], breath: 0.06, loud: [0, 0.7, 1, 0.9, 0.5, 0], seed: seed)
        }
        out("cat", [meow(1, 0.5, 11), meow(1.14, 0.38, 12), meow(0.92, 0.62, 13)])
        let roar = [0, 0.8, 1, 0.95, 0.6, 0.25, 0]
        out("big-cat", [(1.0, 0.9), (0.88, 1.1)].enumerated().map { i, v in
            echo(throat(v.1, pitch: [110 * v.0, 165 * v.0, 150 * v.0, 85 * v.0], f1: [420, 760, 640, 360], f2: [1300, 1700, 1400, 900], breath: 0.7, growl: (27, 0.65), loud: roar, seed: UInt64(14 + i)), 0.4) })
        out("dragon", [(1.0, 0.3), (1.15, 0.22), (0.9, 0.4)].enumerated().map { i, v in
            throat(v.1, pitch: [520 * v.0, 980 * v.0, 860 * v.0, 560 * v.0], f1: [800, 1500, 1300, 800], f2: [2300, 2900, 2500, 1900], breath: 0.25, growl: (38, 0.45), loud: bite, seed: UInt64(17 + i)) })
        out("big-dragon", [(1.0, 1.3), (0.85, 1.6)].enumerated().map { i, v in
            var w = throat(v.1, pitch: [80 * v.0, 140 * v.0, 125 * v.0, 100 * v.0, 58 * v.0], f1: [380, 720, 640, 480, 300], f2: [1000, 1500, 1300, 1000, 700], breath: 1.1, growl: (22, 0.6), loud: roar, seed: UInt64(20 + i))
            add(&w, noise(v.1, [300, 1400, 900, 300], q: 0.8, loud: roar, seed: 22), at: 0, 0.25)
            return echo(w, 0.6, tail: 1) })
        out("bear", [(1.0, 0.34), (1.1, 0.26), (0.9, 0.44)].enumerated().map { i, v in
            throat(v.1, pitch: [210 * v.0, 260 * v.0, 235 * v.0, 170 * v.0], f1: [350, 620, 540, 360], f2: [900, 1150, 1000, 800], breath: 0.2, growl: (24, 0.35), loud: bite, seed: UInt64(23 + i)) })
        out("big-bear", [(1.0, 1.0), (0.9, 1.2)].enumerated().map { i, v in
            echo(throat(v.1, pitch: [72 * v.0, 112 * v.0, 100 * v.0, 60 * v.0], f1: [300, 560, 500, 280], f2: [850, 1200, 1050, 700], breath: 0.8, growl: (19, 0.65), loud: roar, seed: UInt64(26 + i)), 0.45) })

        func rustle(_ seed: UInt64) -> Wave {   // grass: a handful of tiny crackles
            var r = RNG(seed), w = noise(0.11, [700, 1300, 800], q: 0.9, loud: [0, 1, 0.5, 0.2, 0], seed: seed)
            for _ in 0..<7 { add(&w, noise(0.02, [1800 + 2200 * r.unit(), 1500], q: 2, loud: [1, 0.3, 0], seed: r.next()), at: r.unit() * 0.08, Float(0.3 + 0.5 * r.unit())) }
            return w
        }
        out("step", (31...34).map { rustle($0) }, 0.5)
        var eat = Wave(); for i in 0..<9 { let t = Double(i) * 0.175; add(&eat, noise(0.07, [1500, 900, 600], q: 1.1, loud: [1, 0.6, 0.2, 0], seed: UInt64(40 + i)), at: t); add(&eat, noise(0.03, [3200, 2400], q: 2, loud: [1, 0.2, 0], seed: UInt64(50 + i)), at: t + 0.03, 0.6) }
        out("eat", [eat], 0.55)
        out("click", [ping(0.07, [(1150, 1, 0.012), (2300, 0.4, 0.006), (420, 0.5, 0.015)])], 0.5)
        out("pop", [0.9, 1.0, 1.15].map { k in var p = 0.0; return make(0.09) { t in p += (320 + 900 * t / 0.09) * k / rate; return sin(2 * .pi * p) * sin(.pi * min(1, t / 0.09)) } }, 0.55)
        out("throw", [noise(0.28, [350, 1500, 500], q: 1.4, loud: [0, 1, 0.5, 0], seed: 61)], 0.45)
        out("flap", (81...83).map { noise(0.22, [180, 520, 260, 140], q: 0.9, loud: [0, 0.6, 1, 0.4, 0.1, 0], seed: $0) }, 0.6)
        out("bounce", [1.0, 1.12].map { k in var p = 0.0; return make(0.12) { t in p += (210 - 900 * t) * k / rate; return sin(2 * .pi * p) * exp(-t / 0.035) * min(1, t / 0.002) } }, 0.7)
        out("dig", [62, 63, 64].map { (s: Int) -> Wave in var w = noise(0.13, [1400, 700, 400], q: 0.8, loud: [1, 0.5, 0.2, 0], seed: UInt64(s)); add(&w, ping(0.1, [(330 + Double(s - 62) * 25, 0.5, 0.02), (870, 0.3, 0.01)]), at: 0); return w }, 0.6)
        out("tap", [0.92, 1.0, 1.08].map { k in ping(0.12, [(520 * k, 1, 0.022), (1330 * k, 0.5, 0.01), (2500 * k, 0.2, 0.004)]) }, 0.6)
        out("equip", [1.0, 1.07].enumerated().map { i, k in var w = noise(0.12, [900, 1800, 900], q: 0.8, loud: [0, 1, 0.3, 0], seed: UInt64(70 + i)); add(&w, ping(0.6, [(1260 * k, 0.5, 0.12), (1890 * k, 0.4, 0.09), (2950 * k, 0.3, 0.07), (4230 * k, 0.15, 0.04)]), at: 0.07); return w }, 0.5)
        out("no", [{ var w = ping(0.12, [(196, 1, 0.04), (392, 0.3, 0.02)]); add(&w, ping(0.16, [(165, 1, 0.05), (330, 0.3, 0.02)]), at: 0.11); return w }()], 0.6)
        func tune(_ n: [(Double, Double)], tail: Double = 1) -> Wave { var w = Wave(); for (t, m) in n { add(&w, bell(m), at: t) }; return echo(w, 0.7, tail: tail) }
        out("levelup", [tune([(0, 72), (0.09, 76), (0.18, 79), (0.27, 83), (0.38, 86), (0.38, 79)])], 0.6)
        out("done", [tune([(0, 79), (0.13, 84), (0.13, 76)])], 0.55)
        out("ask", [tune([(0, 76), (0.16, 81)], tail: 0.6)], 0.5)
        var ev = [(Double, Double)](), t = 0.0, gap = 0.2, i = 0
        while t < 1.5 { ev.append((t, [60, 64, 67, 71, 74][i % 5] + Double(i / 5) * 12)); t += gap; gap = max(0.07, gap * 0.9); i += 1 }
        out("evolve", [tune(ev + [60, 67, 72, 76, 79, 83].map { (1.6, $0) }, tail: 1.4)], 0.65)
    }

    // MARK: Battle

    static func battle(_ dir: String) {
        func out(_ n: String, _ w: [Wave], _ peak: Float = 0.7) { for (i, x) in w.enumerated() { wav(x, "\(dir)/\(n)-\(i + 1).wav", peak: peak) } }
        func sweep(_ s: Double, _ a: Double, _ b: Double, fall: Double) -> Wave { var p = 0.0; return make(s) { t in p += (b + (a - b) * exp(-t / (s * 0.18))) / rate; return sin(2 * .pi * p) * exp(-t / fall) * min(1, t / 0.002) } }
        func layer(_ w: [(Wave, Double, Float)]) -> Wave { var o = Wave(); for (x, t, k) in w { add(&o, x, at: t, k) }; return o }
        out("swing", (201...203).map { noise(0.2, [500, 2400, 900], q: 1.2, loud: [0, 1, 0.4, 0], seed: $0) }, 0.45)
        out("hit", (204...206).enumerated().map { i, s in layer([(sweep(0.14, 260 + Double(i) * 30, 90, fall: 0.05), 0, 1), (noise(0.08, [1800, 700], q: 0.8, loud: [1, 0.3, 0], seed: UInt64(s)), 0, 0.7)]) }, 0.65)
        out("crit", (207...208).map { s in layer([(sweep(0.26, 330, 60, fall: 0.09), 0, 1), (noise(0.16, [3200, 900], q: 0.7, loud: [1, 0.4, 0], seed: s), 0, 0.8), (ping(0.3, [(1480, 0.5, 0.06), (2217, 0.3, 0.04)]), 0.01, 0.35)]) }, 0.75)
        // The adventurer's grunt: short, low and clearly not serious.
        out("hurt", [(1.0, 0.2), (1.12, 0.17), (0.92, 0.22)].enumerated().map { i, v in throat(v.1, pitch: [190 * v.0, 235 * v.0, 150 * v.0], f1: [520, 700, 430], f2: [1150, 1250, 900], breath: 0.12, loud: [0, 1, 0.8, 0.3, 0], seed: UInt64(210 + i)) }, 0.6)
        out("vine", (213...214).map { (s: UInt64) -> Wave in var r = RNG(s), w = noise(0.5, [260, 520, 340], q: 1, loud: [0, 1, 0.7, 0.3, 0], seed: s); for _ in 0..<14 { add(&w, noise(0.03, [900 + 1500 * r.unit(), 600], q: 3, loud: [1, 0.3, 0], seed: r.next()), at: r.unit() * 0.4, 0.8) }; return w }, 0.55)
        out("shield", [echo(ping(0.7, [(523, 0.7, 0.2), (784, 0.5, 0.18), (1568, 0.3, 0.1), (2349, 0.15, 0.06)]), 0.4, tail: 0.4)], 0.5)
        out("mend", [{ var w = Wave(); for (i, m) in [76.0, 79, 83, 88].enumerated() { add(&w, bell(m, 0.8), at: Double(i) * 0.07, 0.8) }; return echo(w, 0.6, tail: 0.5) }()], 0.5)
        out("fire", (220...221).map { noise(0.6, [400, 1300, 900, 350], q: 0.6, loud: [0, 1, 0.8, 0.5, 0.2, 0], seed: $0) }, 0.6)
        out("boom", (222...223).map { s in layer([(sweep(0.8, 120, 34, fall: 0.28), 0, 1), (noise(0.7, [900, 260, 120], q: 0.6, loud: [1, 0.6, 0.3, 0.1, 0], seed: s), 0, 0.8)]) }, 0.8)
        out("ice", [0, 1].map { k in var r = RNG(UInt64(225 + k)), w = noise(0.45, [5200, 3000, 4200], q: 1.4, loud: [0, 0.6, 0.4, 0], seed: UInt64(227 + k)); for i in 0..<9 { add(&w, ping(0.3, [(1900 + 2400 * r.unit(), 0.7, 0.05), (4100 + 900 * r.unit(), 0.3, 0.02)]), at: Double(i) * 0.035, 0.6) }; return echo(w, 0.35, tail: 0.3) }, 0.5)
        out("dark", [0.0, 1.0].map { k in var p = 0.0; return echo(make(0.55) { t in p += (150 - 110 * t + 14 * sin(t * 60)) * (1 + 0.12 * k) / rate; return tanh(2.4 * sin(2 * .pi * p) * sin(2 * .pi * p * 1.51)) * sin(.pi * min(1, t / 0.55)) }, 0.5, tail: 0.4) }, 0.5)
        out("poison", [0, 1].map { k in var w = Wave(), r = RNG(UInt64(230 + k)); for i in 0..<8 { let f = 240 + 420 * r.unit(); var p = 0.0; add(&w, make(0.07) { t in p += f * (1 + t * 9) / rate; return sin(2 * .pi * p) * sin(.pi * t / 0.07) }, at: Double(i) * 0.045 + r.unit() * 0.02) }; add(&w, noise(0.4, [2600, 1400], q: 0.8, loud: [0, 0.5, 0.2, 0], seed: UInt64(232 + k)), at: 0, 0.4); return w }, 0.5)
        out("soul", [1.0, 1.19].map { k in var p = 0.0; return echo(make(0.45) { t in p += (620 + 180 * sin(t * 21) - 500 * t) * k / rate; return (sin(2 * .pi * p) + 0.3 * sin(4 * .pi * p)) * sin(.pi * min(1, t / 0.45)) }, 0.7, tail: 0.5) }, 0.45)
        // Monsters.
        out("shroom", [1.0, 1.15].enumerated().map { i, k in throat(0.28, pitch: [300 * k, 180 * k, 240 * k, 130 * k], f1: [400, 700, 350], f2: [1000, 800, 900], breath: 0.35, growl: (44, 0.6), loud: [0, 1, 0.7, 0.8, 0], seed: UInt64(240 + i)) }, 0.55)
        out("golem", [1.0, 0.9].enumerated().map { i, k in layer([(throat(0.6, pitch: [62 * k, 80 * k, 50 * k], f1: [240, 380, 220], f2: [600, 720, 520], breath: 0.9, growl: (15, 0.8), loud: [0, 1, 0.8, 0.4, 0], seed: UInt64(242 + i)), 0, 1), (noise(0.5, [500, 260], q: 0.7, loud: [0.6, 1, 0.3, 0], seed: UInt64(244 + i)), 0, 0.6)]) }, 0.65)
        out("wisp", [1.0, 1.25].map { k in var p = 0.0; return echo(make(0.6) { t in p += (430 + 240 * sin(t * 8.5) + 30 * sin(t * 47)) * k / rate; return sin(2 * .pi * p) * sin(.pi * min(1, t / 0.6)) }, 0.9, tail: 0.6) }, 0.45)
        out("boss", [1.0, 0.86].enumerated().map { i, k in
            var w = throat(1.5, pitch: [52 * k, 84 * k, 92 * k, 70 * k, 38 * k], f1: [300, 620, 700, 480, 260], f2: [820, 1250, 1300, 900, 600], breath: 1.2, growl: (18, 0.7), loud: [0, 0.8, 1, 1, 0.6, 0.2, 0], seed: UInt64(246 + i))
            add(&w, throat(1.5, pitch: [78 * k, 126 * k, 138 * k, 105 * k, 57 * k], f1: [340, 660, 600, 300], f2: [900, 1400, 1000], breath: 0.6, growl: (23, 0.6), loud: [0, 0.8, 1, 0.8, 0.3, 0], seed: UInt64(248 + i)), at: 0.03, 0.6)
            return echo(w, 0.7, tail: 1.1) }, 0.75)
        // A horn call for the warning, and how it ended.
        func horn(_ m: Double, _ s: Double) -> Wave { let f = 440 * pow(2, (m - 69) / 12); return make(s) { t in let e = min(1, t / 0.05) * min(1, (s - t) / 0.12), b = 1 + 2.2 * min(1, t / 0.12); return (1...7).reduce(0) { $0 + sin(2 * .pi * f * Double($1) * t + 0.02 * sin(34 * t)) / pow(Double($1), 2.6 - 0.45 * b) } * e } }
        func call(_ n: [(Double, Double, Double)], tail: Double) -> Wave { var w = Wave(); for (t, m, s) in n { add(&w, horn(m, s), at: t) }; return echo(w, 0.7, tail: tail) }
        out("alarm", [call([(0, 57, 0.22), (0.26, 57, 0.22), (0.52, 64, 0.8), (0.52, 60, 0.8), (1.5, 57, 0.22), (1.76, 57, 0.22), (2.02, 65, 1.0), (2.02, 60, 1.0)], tail: 1.2)], 0.6)
        out("win", [call([(0, 67, 0.16), (0.17, 67, 0.16), (0.34, 67, 0.16), (0.51, 72, 0.4), (0.51, 64, 0.4), (0.95, 70, 0.22), (1.2, 74, 0.9), (1.2, 70, 0.9), (1.2, 65, 0.9)], tail: 1.2)], 0.6)
        out("lose", [call([(0, 62, 0.4), (0.42, 61, 0.4), (0.84, 60, 0.4), (1.26, 55, 1.2), (1.26, 51, 1.2)], tail: 1.4)], 0.5)
        out("reborn", [{ var w = Wave(); for (i, m) in [60.0, 67, 72, 76, 79, 84, 88].enumerated() { add(&w, bell(m, 1.4), at: Double(i) * 0.1, 0.8) }; return echo(w, 0.9, tail: 1.2) }()], 0.5)
    }

    /// A driving loop: drums, bass and a lead. Bars are written as in `Song`; drums are "kick snare hat" hits in eighths.
    struct March { let file: String, bpm: Double, heavy: Bool, seed: UInt64, a: [String], b: [String] }
    static let marches: [March] = [
        March(file: "battle-1", bpm: 148, heavy: false, seed: 301,
              a: ["A2 : A3 C4 E4 | 0 A4, 0.5 E5, 1 D5, 1.5 C5, 2 D5, 3 E5", "F2 : A3 C4 F4 | 0 C5, 0.5 A4, 1 C5, 2 F5, 3 E5", "G2 : B3 D4 G4 | 0 D5, 0.5 B4, 1 D5, 1.5 G5, 2.5 F5, 3 E5", "E2 : G#3 B3 E4 | 0 E5, 1 D5, 1.5 B4, 2 G#4, 3 B4",
                  "A2 : A3 C4 E4 | 0 A4, 0.5 E5, 1 A5, 2 G5, 2.5 E5, 3 D5", "D2 : A3 D4 F4 | 0 F5, 0.5 E5, 1 D5, 2 A4, 3 D5", "E2 : B3 E4 G#4 | 0 E5, 0.5 F5, 1 E5, 1.5 D5, 2 B4, 3 G#4", "A2 : A3 C4 E4 | 0 A4, 1.5 E4, 2 A4"],
              b: ["D2 : D4 F4 A4 | 0 A5, 1 F5, 1.5 E5, 2 D5, 3 F5", "A2 : C4 E4 A4 | 0 E5, 1 C5, 1.5 D5, 2 E5", "Bb2 : D4 F4 Bb4 | 0 F5, 1 D5, 1.5 F5, 2 Bb5, 3 A5", "F2 : C4 F4 A4 | 0 A5, 1.5 G5, 2 F5, 3 C5",
                  "D2 : D4 F4 A4 | 0 D5, 0.5 E5, 1 F5, 1.5 G5, 2 A5, 3 D6", "G2 : B3 D4 G4 | 0 B5, 1 G5, 2 D5, 3 G5", "E2 : B3 E4 G#4 | 0 G#5, 0.5 A5, 1 B5, 2 E5, 3 G#5", "E2 : B3 D4 G#4 | 0 B5, 1 A5, 2 G#5, 3 E5"]),
        March(file: "boss-1", bpm: 126, heavy: true, seed: 302,
              a: ["C2 : C4 Eb4 G4 | 0 G4, 1.5 Ab4, 2 G4, 3 Eb4", "C2 : C4 Eb4 F#4 | 0 F#4, 1.5 G4, 2 F#4, 3 C4", "Ab1 : C4 Eb4 Ab4 | 0 C5, 1 Bb4, 1.5 Ab4, 2 Eb5", "G1 : B3 D4 G4 | 0 D5, 1 C5, 2 B4, 3 Ab4",
                  "C2 : C4 Eb4 G4 | 0 C5, 0.5 D5, 1 Eb5, 2 G5, 3 F#5", "Db2 : Db4 F4 Ab4 | 0 F5, 1.5 Eb5, 2 Db5, 3 Ab4", "F1 : C4 F4 Ab4 | 0 C5, 1 Db5, 1.5 C5, 2 Ab4, 3 F4", "G1 : B3 F4 G4 | 0 G4, 1 B4, 2 D5, 3 F5"],
              b: ["F2 : C4 F4 Ab4 | 0 Ab5, 1.5 G5, 2 F5, 3 C5", "Bb1 : D4 F4 Bb4 | 0 D5, 1 F5, 2 Bb5", "Eb2 : Bb3 Eb4 G4 | 0 G5, 1.5 F5, 2 Eb5, 3 Bb4", "Ab1 : C4 Eb4 Ab4 | 0 C5, 1 Eb5, 2 Ab5",
                  "D2 : C4 F4 Ab4 | 0 Ab5, 1 F5, 2 D5, 3 C5", "G1 : B3 D4 G4 | 0 B4, 1 D5, 2 G5", "Db2 : Db4 F4 Ab4 | 0 Ab5, 0.5 G5, 1 F5, 2 Db5", "G1 : B3 F4 G4 | 0 B5, 1 Ab5, 2 F5, 3 D5"]),
    ]
    static func march(_ s: March) -> Stereo {
        let beat = 60 / s.bpm, bar = beat * 4
        var plan: [(String, Int)] = s.a.prefix(2).map { ($0, 0) }
        for (part, role) in [(s.a, 1), (s.a, 2), (s.b, 3), (s.a, 2)] { plan += part.map { ($0, role) } }
        let long = bar * Double(plan.count)
        var dry = Stereo(long + 1), r = RNG(s.seed)
        func tone(_ at: Double, _ m: Double, _ len: Double, _ vel: Double, parts: Int, odd: Bool, pan: Double, fall: Double) {
            let f = 440 * pow(2, (m - 69) / 12), start = Int(at * rate), n = min(dry.l.count - start, Int(len * rate))
            guard n > 0 else { return }
            let gl = Float(sqrt(1 - pan)), gr = Float(sqrt(pan))
            for i in 0..<n {
                let t = Double(i) / rate, v = 1 + 0.004 * sin(t * 36) * min(1, t * 5), bright = exp(-t * 5)
                var x = 0.0, h = 1.0
                for k in 1...parts { if !(odd && k % 2 == 0) { x += sin(2 * .pi * f * h * t * v) / h * (k < 3 ? 1 : 0.35 + 0.65 * bright) }; h += 1 }
                let e = min(1, t / 0.004) * min(1, Double(n - i) / 500) * exp(-t / fall) * vel
                dry.l[start + i] += Float(x * e) * gl; dry.r[start + i] += Float(x * e) * gr
            }
        }
        func drum(_ w: Wave, _ at: Double, _ k: Float, _ pan: Float = 0.5) { let o = Int(at * rate); for i in w.indices where o + i < dry.l.count { dry.l[o + i] += w[i] * k * (1.3 - pan * 0.6); dry.r[o + i] += w[i] * k * (0.7 + pan * 0.6) } }
        func thump(_ a: Double, _ b: Double, _ s: Double) -> Wave { var p = 0.0; return make(s) { t in p += (b + (a - b) * exp(-t / 0.03)) / rate; return sin(2 * .pi * p) * exp(-t / (s * 0.35)) } }
        let kick = thump(170, s.heavy ? 42 : 50, 0.28), tom = thump(190, 82, 0.34)
        var snare = noise(0.2, [2200, 1500], q: 0.5, loud: [1, 0.5, 0.2, 0.05, 0], seed: 311); add(&snare, thump(260, 170, 0.12), at: 0, 0.6)
        let hat = noise(0.05, [9000, 8000], q: 0.8, loud: [1, 0.3, 0], seed: 312)
        for (i, (text, role)) in plan.enumerated() {
            let t0 = Double(i) * bar, halves = text.components(separatedBy: " | "), lh = halves[0].components(separatedBy: " : "), root = midi(lh[0]), chord = lh[1].split(separator: " ").map { midi(String($0)) }
            for e in 0..<8 {
                let t = t0 + Double(e) * beat / 2, m = [0.0, 0, 12, 0, 0, 12, 7, 12][e] + root
                tone(t, m, beat * 0.46, 0.15, parts: 5, odd: false, pan: 0.5, fall: 0.3)
                if role > 0 { drum(hat, t, e % 2 == 0 ? 0.05 : 0.09, 0.7) }
                if s.heavy ? [0, 3, 4].contains(e) : [0, 4, 5].contains(e) { drum(kick, t, 0.5) }
                if role > 0, e == 2 || e == 6 { drum(snare, t, 0.26) }
                if i % 8 == 1, e >= 4 { drum(tom, t, 0.3, Float(e - 4) / 3); drum(snare, t, 0.12) }   // a fill into every eighth bar
                if role >= 2 { tone(t + (s.heavy ? 0 : beat / 4), chord[(e + i) % chord.count] + 12, beat * 0.2, 0.026, parts: 4, odd: true, pan: e % 2 == 0 ? 0.2 : 0.8, fall: 0.12) }
            }
            for (k, c) in chord.enumerated() { pad(&dry, at: t0, bar - 1.2, c - (s.heavy ? 12 : 0), s.heavy ? 0.03 : 0.018); if s.heavy, role > 0 { tone(t0, c - 12, beat * 1.3, 0.035, parts: 8, odd: false, pan: 0.3 + 0.2 * Double(k), fall: 0.5) } }
            guard role > 0 else { continue }
            let notes = halves[1].components(separatedBy: ", ").map { $0.split(separator: " ") }
            for (k, n) in notes.enumerated() {
                let at = Double(n[0])!, until = k + 1 < notes.count ? Double(notes[k + 1][0])! : 4, m = midi(String(n[1])), len = (until - at) * beat * 0.92
                tone(t0 + at * beat, m, len, 0.085 + 0.01 * r.unit(), parts: 9, odd: true, pan: 0.45, fall: 0.9)
                if role == 2 || role == 3 { tone(t0 + at * beat, m - 12, len, 0.04, parts: 7, odd: false, pan: 0.62, fall: 0.8) }
            }
        }
        // The last echoes run over into the beginning, so the loop has no seam.
        let wet = room(dry.l, dry.r, size: 0.62, wet: 0.22, tail: 1), n = Int(long * rate)
        var out = Stereo(long)
        for i in 0..<min(n, out.l.count) { out.l[i] = tanh(wet.l[i] * 1.5); out.r[i] = tanh(wet.r[i] * 1.5) }
        for i in n..<wet.l.count where i - n < out.l.count { out.l[i - n] += wet.l[i]; out.r[i - n] += wet.r[i] }
        return out
    }

    // MARK: Music

    /// One bar: "bass : chord tones | beat note, beat note ...".
    struct Song { let file: String, bpm: Double, beats: Int, box: Bool, seed: UInt64, a: [String], b: [String] }

    static let songs: [Song] = [
        Song(file: "day-1", bpm: 72, beats: 4, box: false, seed: 101,
             a: ["F2 : A3 C4 E4 G4 | 1 A4, 2 C5, 3 E5", "E2 : G3 C4 D4 G4 | 0 D5, 2.5 C5", "D2 : F3 A3 C4 E4 | 1 A4, 2 C5, 3 F5", "Bb1 : F3 A3 D4 | 0 E5, 1.5 D5, 3 A4",
                 "A2 : F3 C4 G4 | 1 C5, 2.5 G5", "Bb2 : F3 A3 C4 D4 | 0 F5, 1 D5, 3 C5", "G2 : F3 A3 Bb3 D4 | 1 Bb4, 2 D5, 3 A4", "C2 : F3 Bb3 D4 | 0 G4"],
             b: ["D2 : F3 A3 E4 | 0 F5, 1.5 E5, 3 C5", "A2 : G3 C4 E4 | 1 E5, 2 D5", "Bb1 : F3 A3 D4 | 0 D5, 1 F5, 2.5 A5", "A2 : F3 A3 C4 | 0 G5, 2 F5",
                 "G2 : Bb3 D4 A4 | 1 D5, 2 F5, 3 E5", "A2 : G3 C4 E4 | 0 C5, 2.5 E5", "Bb2 : F3 C4 D4 | 0 D5, 1.5 C5, 3 A4", "C2 : G3 Bb3 E4 | 1 G4, 2 C5"]),
        Song(file: "day-2", bpm: 92, beats: 3, box: false, seed: 102,
             a: ["G2 : B3 D4 F#4 | 0 D5, 2 B4", "B2 : A3 D4 F#4 | 0 F#5, 1.5 E5", "C2 : G3 B3 E4 | 0 D5, 1 E5, 2 G5", "B2 : G3 D4 | 0 F#5",
                 "A2 : G3 C4 E4 B4 | 0 E5, 2 C5", "D2 : G3 C4 E4 | 0 D5, 1.5 A4", "E2 : G3 B3 D4 | 0 B4, 1 D5, 2 E5", "C2 : G3 B3 D4 | 0 D5",
                 "A2 : G3 C4 E4 | 1 C5, 2 E5", "B2 : A3 D4 F#4 | 0 F#5, 2 D5", "C2 : G3 B3 E4 | 0 G5, 1.5 E5", "D2 : A3 C4 E4 | 0 D5, 2 A4"],
             b: ["E2 : G3 B3 F#4 | 0 G5, 1 F#5, 2 E5", "D2 : G3 B3 E4 | 0 B4", "C2 : G3 B3 E4 | 0 E5, 1 D5, 2 B4", "B2 : G3 D4 | 0 G4",
                 "A2 : C4 E4 G4 | 0 A4, 1 C5, 2 E5", "B2 : D4 F#4 A4 | 0 F#5, 1.5 A5", "C2 : G3 E4 B4 | 0 G5, 2 E5", "D2 : A3 C4 F#4 | 0 F#5",
                 "G2 : B3 D4 F#4 | 0 D5, 2 G5", "E2 : G3 B3 D4 | 0 E5, 1.5 D5", "C2 : G3 B3 D4 | 0 B4, 2 A4", "D2 : G3 C4 E4 | 0 A4"]),
        Song(file: "day-3", bpm: 64, beats: 4, box: false, seed: 103,
             a: ["C2 : G3 B3 D4 E4 | 0.5 G4, 1.5 B4, 3 D5", "C2 : A3 D4 F#4 | 0 F#5, 2 E5", "B1 : A3 D4 F#4 | 1 D5, 2 A4", "E2 : G3 B3 F#4 | 0 B4, 2.5 G4",
                 "A2 : G3 C4 B4 | 0.5 C5, 1.5 E5, 3 G5", "F2 : A3 C4 E4 | 0 E5, 2 C5", "G2 : C4 E4 G4 | 1 D5, 2.5 E5", "G1 : F3 C4 D4 | 0 D5"],
             b: ["A1 : E3 C4 G4 | 0 E5, 1 G5, 2.5 A5", "E2 : G3 B3 D4 | 0 G5, 2 D5", "F2 : A3 C4 G4 | 0 C5, 1.5 A4", "C2 : G3 E4 | 0 G4, 2 C5",
                 "D2 : A3 C4 F#4 | 0.5 D5, 2 F#5, 3 A5", "G2 : B3 D4 F#4 | 0 G5, 1.5 D5", "F2 : A3 C4 E4 | 0 E5, 2 C5", "G1 : C4 D4 | 0 D5, 2 G4"]),
        Song(file: "dusk-1", bpm: 58, beats: 4, box: false, seed: 104,
             a: ["Eb2 : G3 Bb3 D4 F4 | 1 Bb4, 2 D5, 3 G5", "G2 : F3 Bb3 D4 | 0 F5, 2 D5", "C2 : G3 Bb3 D4 Eb4 | 1 Eb5, 2.5 D5", "Ab1 : G3 C4 Eb4 | 0 C5, 2 G4",
                 "F2 : Ab3 C4 Eb4 G4 | 1 Ab4, 2 C5, 3 Eb5", "Bb1 : Ab3 Eb4 F4 | 0 G5, 1.5 F5", "Ab2 : Eb3 C4 G4 | 0 Eb5, 2 C5", "Bb1 : Ab3 D4 F4 | 0 Bb4"],
             b: ["C2 : Eb3 Bb3 G4 | 0 G5, 1.5 F5, 3 Eb5", "Bb1 : F3 D4 | 0 D5, 2 Bb4", "Ab1 : Eb3 C4 G4 | 1 C5, 2 Eb5", "Eb2 : G3 Bb3 D4 | 0 G5, 2 Bb5",
                 "F2 : Ab3 C4 Eb4 | 0 Ab5, 1 G5, 3 Eb5", "G2 : F3 Bb3 D4 | 0 D5, 2 F5", "Ab2 : C4 Eb4 G4 | 0 Eb5, 2 C5", "Bb1 : F3 Ab3 D4 | 0 D5"]),
        Song(file: "night-1", bpm: 54, beats: 4, box: true, seed: 105,
             a: ["A1 : E3 G3 B3 C4 | 1 E5, 2 B5", "F2 : A3 C4 E4 | 0 A5, 2.5 E5", "C2 : G3 B3 D4 E4 | 1 G5, 2 D5", "E2 : G3 B3 D4 | 0 B4",
                 "D2 : F3 A3 C4 E4 | 1 F5, 2 A5, 3 E5", "F2 : A3 C4 G4 | 0 C6, 2 G5", "E2 : G3 D4 | 0.5 B5, 2 D5", "A1 : E3 B3 C4 | 0 E5"],
             b: ["F2 : A3 C4 G4 | 0 A5, 1 C6, 2.5 E6", "G2 : B3 D4 | 0 D6, 2 B5", "A2 : C4 E4 G4 | 0 C6, 1.5 G5", "E2 : G3 B3 | 0 E5",
                 "F2 : A3 E4 | 1 C6, 2 A5", "C2 : G3 E4 | 0 G5, 2.5 E5", "D2 : A3 C4 F4 | 0 F5, 1.5 E5", "E2 : A3 B3 D4 | 0 B4"]),
        Song(file: "night-2", bpm: 50, beats: 4, box: true, seed: 106,
             a: ["E2 : G#3 B3 D#4 F#4 | 0.5 G#5, 2 B5", "C#2 : G#3 B3 D#4 E4 | 0 D#6, 1.5 B5", "A1 : E3 G#3 C#4 | 1 C#6, 2.5 E5", "F#2 : E3 A3 B3 | 0 A5",
                 "C#2 : E3 B3 G#4 | 0.5 G#5, 2 E5", "A1 : E3 B3 C#4 | 0 B5, 2 C#6", "B1 : E3 A3 C#4 | 0 F#5, 1.5 A5", "B1 : D#3 A3 F#4 | 0 F#5"],
             b: ["A1 : E3 G#3 C#4 | 0 E6, 1.5 C#6", "E2 : G#3 B3 | 0 B5, 2 G#5", "F#2 : A3 C#4 E4 | 1 A5, 2.5 C#6", "C#2 : G#3 E4 | 0 G#5",
                 "A1 : E3 B3 C#4 | 0.5 C#6, 2 B5", "G#2 : B3 E4 | 0 E5, 2 G#5", "F#2 : A3 C#4 | 0 A5, 1.5 F#5", "B1 : E3 A3 | 0 E5"]),
    ]
    static func midi(_ s: String) -> Double {
        let c = Array(s), base = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11][String(c[0])]!, bend = c[1] == "#" ? 1 : c[1] == "b" ? -1 : 0
        return Double(base + bend + 12 * (Int(String(c.last!))! + 1))
    }
    /// A soft, felt-damped piano, or a music box.
    static func note(_ o: inout Stereo, at s: Double, _ m: Double, _ vel: Double, box: Bool, _ r: inout RNG) {
        let f = 440 * pow(2, (m - 69) / 12), ring = box ? 3.2 : min(7, 3.4 * pow(220 / f, 0.45) + 1.2), start = max(0, Int(s * rate)), pan = min(0.75, max(0.25, 0.5 + (m - 62) / 90))
        let n = min(o.l.count - start, Int(ring * rate))
        guard n > 0 else { return }
        let parts: [Double] = box ? [1, 0, 0.16, 0.22, 0, 0.05] : [1, 0.42, 0.2, 0.1, 0.05, 0.025, 0.012]
        for (k, amp) in parts.enumerated() where amp > 0 {
            let h = Double(k + 1), hz = f * h * (1 + (box ? 0.0012 : 0.00035) * h * h)
            guard hz < 12000 else { continue }
            let w = 2 * .pi * hz / rate, cs = cos(w), sn = sin(w), fall = exp(-1 / (rate * ring * (box ? 0.2 : 0.24) / pow(h, box ? 0.5 : 0.75)))
            let a0 = r.unit() * 6.28
            var re = cos(a0), im = sin(a0), g = vel * amp * pow(vel, 0.35 * Double(k)) * 0.2 * (box ? 1 : min(1, pow(hz / 170, 0.9)))   // small speakers waste very low notes
            let gl = sqrt(1 - pan), gr = sqrt(pan), soft = box ? 0.002 : 0.009
            for i in 0..<n {
                let t = Double(i) / rate, e = min(1, t / soft) * min(1, Double(n - i) / 4000), v = im * g * e
                o.l[start + i] += Float(v * gl); o.r[start + i] += Float(v * gr)
                (re, im) = (re * cs - im * sn, im * cs + re * sn); g *= fall
            }
        }
    }
    static func pad(_ o: inout Stereo, at s: Double, _ len: Double, _ m: Double, _ vel: Double) {
        let f = 440 * pow(2, (m - 69) / 12), start = Int(s * rate), n = min(o.l.count - start, Int((len + 2.2) * rate))
        guard n > 0 else { return }
        for i in 0..<n {
            let t = Double(i) / rate, e = min(1, t / 1.6) * min(1, max(0, (len + 2.2 - t) / 2.2)), w = 2 * .pi * f * t
            let body = { (d: Double) in sin(w * (1 + d)) + 0.3 * sin(2 * w * (1 - d)) + 0.1 * sin(3 * w) }
            o.l[start + i] += Float(body(0.0016) * e * e * vel); o.r[start + i] += Float(body(-0.0016) * e * e * vel)
        }
    }
    static func compose(_ s: Song) -> Stereo {
        // Opening chords, the first tune, the second, the first again an octave apart, and a held ending.
        var plan: [(String, Int)] = []
        for x in s.a.prefix(s.beats == 3 ? 4 : 2) { plan.append((x, 0)) }
        for x in s.a + s.b { plan.append((x, 1)) }
        for x in s.a { plan.append((x, 2)) }
        plan.append((s.a[0], 3))
        let beat = 60 / s.bpm, bar = beat * Double(s.beats)
        var dry = Stereo(bar * Double(plan.count) + 5), r = RNG(s.seed)
        for (i, (text, role)) in plan.enumerated() {
            let t0 = Double(i) * bar + 0.3, halves = text.components(separatedBy: " | "), lh = halves[0].components(separatedBy: " : ")
            let bass = midi(lh[0]), chord = lh[1].split(separator: " ").map { midi(String($0)) }
            func human() -> Double { (r.unit() - 0.5) * 0.03 }
            note(&dry, at: t0 + human(), bass, 0.6, box: false, &r)
            if role == 3 { for (k, c) in chord.enumerated() { note(&dry, at: t0 + Double(k) * 0.12, c, 0.45, box: false, &r) } }
            else {   // a broken chord, its order changing from bar to bar
                let steps = s.beats == 3 ? [1.0, 2.0] : [1.0, 1.5, 2.0, 3.0]
                for (k, b) in steps.enumerated() where !(role != 0 && r.unit() < 0.2) {
                    note(&dry, at: t0 + b * beat + human(), chord[(k + (i % 2)) % chord.count], 0.3 + 0.1 * r.unit(), box: false, &r)
                }
            }
            for c in chord.prefix(3) { pad(&dry, at: t0, bar, c, role == 0 ? 0.011 : 0.014) }
            guard role == 1 || role == 2, halves.count > 1 else { continue }
            for n in halves[1].components(separatedBy: ", ") {
                let p = n.split(separator: " "), at = t0 + Double(p[0])! * beat + human(), m = midi(String(p[1]))
                note(&dry, at: at, m, 0.68 + 0.14 * r.unit(), box: s.box, &r)
                if role == 2, r.unit() < 0.55 { note(&dry, at: at + 0.02, m + 12, 0.26, box: true, &r) }
            }
        }
        return room(dry.l, dry.r, size: s.box ? 0.9 : 0.86, wet: s.box ? 1.0 : 0.75, tail: 3)
    }
}
