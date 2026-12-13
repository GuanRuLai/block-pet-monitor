import AppKit

/// How the pet can be asked to improve this very app. The source lives in a folder of its own; a finished version is left there
/// as "ready", and the app changes over by itself once the conversation's turn has ended, because quitting also ends the conversation.
/// tools/swap.sh does the change from outside and puts the old version back if the new one does not come up.
enum Upkeep {
    static let usual = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("BlockPet/Project")
    /// Another folder can be set for trials.
    static var folder = UserDefaults.standard.string(forKey: "projectFolder").map { URL(fileURLWithPath: $0) } ?? usual
    private static var update: URL { folder.appendingPathComponent("Update") }
    private static func lines(_ f: String) -> [String]? { (try? String(contentsOf: update.appendingPathComponent(f), encoding: .utf8))?.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) }
    private static func put(_ f: String, _ l: [String]) { try? (l.joined(separator: "\n") + "\n").write(to: update.appendingPathComponent(f), atomically: true, encoding: .utf8) }
    private static func drop(_ f: String) { try? FileManager.default.removeItem(at: update.appendingPathComponent(f)) }
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }

    // MARK: Changing over

    struct Next { let app: URL, version: String }
    /// A version built by tools/install.sh, of this same app, waiting to be put in place.
    static var ready: Next? {
        guard let l = lines("ready"), l.count >= 2 else { return nil }
        let app = URL(fileURLWithPath: l[0]).standardizedFileURL, build = folder.appendingPathComponent("Build").standardizedFileURL.path + "/"
        guard app.path.hasPrefix(build), let b = Bundle(url: app), b.bundleIdentifier == Bundle.main.bundleIdentifier, b.infoDictionary?["CFBundleShortVersionString"] as? String == l[1] else { return nil }
        return Next(app: app, version: l[1])
    }
    /// Hands over to the script outside; the caller then quits. False if it could not even start.
    static func change(to n: Next, conversation: String?) -> Bool {
        drop("ready"); drop("result"); drop("alive"); put("after", [conversation ?? ""])
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = [folder.appendingPathComponent("tools/swap.sh").path, "\(getpid())", Bundle.main.bundlePath, n.app.path, n.version]
        p.environment = ["HOME": NSHomeDirectory(), "USER": NSUserName(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "zh_TW.UTF-8"]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run(); return true } catch { drop("after"); return false }
    }

    // MARK: After launch

    struct Outcome { let ok: Bool, version: String, why: String, conversation: String }
    /// Tells the script that this version runs, notes where the app is for the tools, and reports how a change that was under way ended.
    static func started(_ then: @escaping (Outcome) -> Void) {
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("tools").path) else { return }
        try? FileManager.default.createDirectory(at: update, withIntermediateDirectories: true)
        // After a few seconds of the main loop turning, not merely after being launched.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { put("alive", [version]); put("installed", [Bundle.main.bundlePath, version]) }
        guard let after = lines("after") else { return }
        var tries = 0
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { t in
            tries += 1
            if let r = lines("result"), r.count >= 2 {
                t.invalidate(); drop("result"); drop("after")
                then(Outcome(ok: r[0] == "ok", version: r[1], why: r.count > 2 ? r[2] : "", conversation: after.first ?? ""))
            } else if tries > 60 { t.invalidate(); drop("after") }
        }
    }

    // MARK: What the user is told before saying yes

    /// Getting a new version ready leads to a change of the app, so it is asked about every time.
    static func changesApp(_ c: String) -> Bool { c.range(of: #"tools/(install|swap)\.sh|Update/ready"#, options: .regularExpression) != nil }
    /// The files that hold the rules about asking first and about changing over.
    static func guarded(_ path: String) -> Bool { ["Brain.swift", "Upkeep.swift", "install.sh", "swap.sh"].contains((path as NSString).lastPathComponent) && path.contains("/Project/") }
}
