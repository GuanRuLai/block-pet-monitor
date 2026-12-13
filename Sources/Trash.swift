import AppKit

/// The Mac's Trash. How many things are in it can be seen without any permission. Emptying it is left to Finder,
/// so macOS asks once whether this app may control Finder.
final class Trash {
    enum Step: Equatable { case idle, asking, counting(Int), sweeping }
    enum News { case empty, refused, failed, soon(Int), kept, done(items: Int, bytes: Int64) }
    /// Seconds to change one's mind: what Finder empties is gone for good.
    static let grace = 5
    private(set) var step = Step.idle { didSet { if step != oldValue { onStep?() } } }
    var onStep: (() -> Void)?, onNews: ((News) -> Void)?
    var isCounting: Bool { if case .counting = step { return true }; return false }
    private let live: Bool
    /// Stands in for the real Trash during the self-test, which must never touch it.
    var pretend = 0, refuse = false, stuck = 0, swept = 0
    private var timer: Timer?, found = 0, room: Int64 = 0
    init(live: Bool) { self.live = live }

    /// The number of things in the user's Trash, from the folder's own link count.
    var items: Int {
        guard live else { return pretend }
        let p = NSHomeDirectory() + "/.Trash"
        var s = stat()
        guard lstat(p, &s) == 0 else { return 0 }
        let n = Int(s.st_nlink) - 2
        return max(0, lstat(p + "/.DS_Store", &s) == 0 ? n - 1 : n)
    }

    /// Starts the countdown, or calls it off.
    func press() {
        switch step {
        case .idle:
            step = .asking
            finder("tell application \"Finder\" to return count items of trash") { [weak self] r in
                guard let self, self.step == .asking else { return }
                switch r {
                case .failure(let e): self.step = .idle; self.onNews?(e.refused ? .refused : .failed)
                case .success(0): self.step = .idle; self.onNews?(.empty)
                case .success(let n): self.found = n; self.step = .counting(Self.grace); self.onNews?(.soon(n)); self.countDown()
                }
            }
        case .counting: cancel()
        case .asking, .sweeping: break
        }
    }
    /// Also called when the panel goes out of sight: nothing is deleted that nobody could have stopped.
    func cancel() {
        guard case .counting = step else { if step == .asking { step = .idle }; return }
        timer?.invalidate(); step = .idle; onNews?(.kept)
    }
    private func countDown() {
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] t in
            guard let self, case .counting(let k) = self.step else { t.invalidate(); return }
            if k > 1 { self.step = .counting(k - 1) } else { t.invalidate(); self.sweep() }
        }
        timer = t; RunLoop.main.add(t, forMode: .common)
    }
    private func sweep() {
        step = .sweeping; room = free()
        // Finder's own "are you sure?" is skipped this once, since the countdown has asked already, and then put back as it was.
        finder("""
        with timeout of 3600 seconds
        tell application "Finder"
        set w to warns before emptying of trash
        set warns before emptying of trash to false
        try
        empty trash
        on error m number n
        set warns before emptying of trash to w
        error m number n
        end try
        set warns before emptying of trash to w
        return count items of trash
        end tell
        end timeout
        """, clears: true) { [weak self] r in
            switch r { case .failure(let e): self?.finish(nil, e.refused); case .success(let n): self?.follow(n, 0) }
        }
    }
    /// Finder may still be at work when it answers, so look until nothing more disappears.
    private func follow(_ n: Int, _ still: Int) {
        guard n > 0, still < 5 else { finish(n, false); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + (live ? 1 : 0.05)) { [weak self] in
            self?.finder("tell application \"Finder\" to return count items of trash") { r in
                if case .success(let m) = r { self?.follow(m, m < n ? 0 : still + 1) } else { self?.finish(n, false) }
            }
        }
    }
    private func finish(_ left: Int?, _ refused: Bool) {
        step = .idle
        guard let left, left < found else { onNews?(refused ? .refused : .failed); return }
        onNews?(.done(items: found - left, bytes: max(0, free() - room)))
    }
    private func free() -> Int64 {
        guard live, let v = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())[.systemFreeSize] as? NSNumber else { return 0 }
        return v.int64Value
    }

    private struct Trouble: Error { let refused: Bool }
    private func finder(_ script: String, clears: Bool = false, _ then: @escaping (Result<Int, Trouble>) -> Void) {
        guard live else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
                if refuse { then(.failure(Trouble(refused: true))); return }
                if clears { swept += 1; pretend = min(pretend, stuck) }
                then(.success(pretend))
            }
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process(), out = Pipe(), err = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = ["-e", script]; p.standardOutput = out; p.standardError = err
            var r = Result<Int, Trouble>.failure(Trouble(refused: false))
            if (try? p.run()) != nil {
                let o = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), e = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                p.waitUntilExit()
                if p.terminationStatus == 0, let n = Int(o.trimmingCharacters(in: .whitespacesAndNewlines)) { r = .success(n) }
                else { NSLog("BlockPet trash: %@", e); r = .failure(Trouble(refused: e.contains("-1743"))) }
            }
            DispatchQueue.main.async { then(r) }
        }
    }
}

extension PetSave {
    /// How many levels emptying the Trash is worth: the first time each day whole levels, more for a bigger clean-up.
    func trashLevels(items: Int, bytes: Int64) -> Int {
        guard level < Self.topLevel, d.string(forKey: "trashDay") != Self.today else { return 0 }
        return items >= 100 || bytes >= 5_000_000_000 ? 3 : items >= 20 || bytes >= 1_000_000_000 ? 2 : 1
    }
    func markTrash() { d.set(Self.today, forKey: "trashDay") }
    var trashBonusWaits: Bool { level < Self.topLevel && d.string(forKey: "trashDay") != Self.today }
    private static var today: String { let c = Calendar.current.dateComponents([.year, .month, .day], from: Date()); return "\(c.year!)-\(c.month!)-\(c.day!)" }
    /// The experience that takes the pet up whole levels, as far into the new one as it was into the old.
    func xp(up n: Int) -> Int {
        let l = level, to = min(Self.topLevel, l + n), a = Self.xp(forLevel: l), b = Self.xp(forLevel: to)
        guard to > l else { return 0 }
        let part = Double(xp - a) / Double(Self.xp(forLevel: l + 1) - a)
        return b + (to == Self.topLevel ? 0 : Int(part * Double(Self.xp(forLevel: to + 1) - b))) - xp
    }
}
