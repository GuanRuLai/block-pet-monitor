import AppKit

/// One conversation that Claude Code saved for this panel, read back as plain lines. Nothing here writes or deletes.
struct Past {
    enum Kind { case you, pet, step }
    struct Turn { let kind: Kind; let text: String }
    let id: String, date: Date, title: String
}

enum History {
    /// Claude Code keeps every conversation as a file, in a folder named after the working folder.
    static var folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/projects")
        .appendingPathComponent(String(Brain.room.path.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }))

    /// The most recent conversations first, each named by its first request.
    static func list(limit: Int = 40) -> [Past] {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.pathExtension == "jsonl" }
            .map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
            .sorted { $0.1 > $1.1 }
        var out: [Past] = []
        for (url, date) in files where out.count < limit {
            guard let first = turns(url).first(where: { $0.kind == .you }) else { continue }
            out.append(Past(id: url.deletingPathExtension().lastPathComponent, date: date, title: first.text.replacingOccurrences(of: "\n", with: " ")))
        }
        return out
    }
    static func turns(_ id: String) -> [Past.Turn] { turns(folder.appendingPathComponent(id + ".jsonl")) }

    /// What was said and done, without the tools' raw output.
    private static func turns(_ url: URL) -> [Past.Turn] {
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else { return [] }
        var out: [Past.Turn] = []
        func add(_ k: Past.Kind, _ s: String) {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return }
            if k == .pet, let l = out.last, l.kind == .pet { out[out.count - 1] = Past.Turn(kind: .pet, text: l.text + "\n" + t) } else { out.append(Past.Turn(kind: k, text: t)) }
        }
        for line in text.split(separator: "\n") {
            guard let o = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let m = o["message"] as? [String: Any],
                  o["isSidechain"] as? Bool != true, o["isMeta"] as? Bool != true else { continue }
            switch o["type"] as? String {
            case "user":
                var said = ""
                if let s = m["content"] as? String { said = s }
                else if let parts = m["content"] as? [[String: Any]] { said = parts.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(separator: "\n") }
                if let n = tag("command-name", said) { said = [n, tag("command-args", said) ?? ""].joined(separator: " ") }   // a / command the user typed
                else if said.hasPrefix("<") { continue }   // the tool's own notes, not the user's words
                if said.hasPrefix("[Note from the app:"), let r = said.range(of: "]\n\n") { said = String(said[r.upperBound...]) }
                add(.you, said)
            case "assistant":
                for p in m["content"] as? [[String: Any]] ?? [] {
                    if p["type"] as? String == "text", let t = p["text"] as? String { add(.pet, t.replacingOccurrences(of: "**", with: "")) }
                    else if p["type"] as? String == "tool_use" {
                        let i = p["input"] as? [String: Any] ?? [:]
                        add(.step, Brain.describe(p["name"] as? String ?? "", i).1)
                    }
                }
            default: break
            }
        }
        return out
    }

    private static func tag(_ t: String, _ s: String) -> String? {
        guard let a = s.range(of: "<\(t)>"), let b = s.range(of: "</\(t)>", range: a.upperBound..<s.endIndex) else { return nil }
        return String(s[a.upperBound..<b.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Where deleted records go: the Trash, except in the self-test.
    static var discard: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    /// Moves one conversation to the Trash, with the folder Claude Code may keep beside it.
    static func remove(_ id: String) -> Bool {
        let fm = FileManager.default, file = folder.appendingPathComponent(id + ".jsonl"), side = folder.appendingPathComponent(id)
        guard !id.isEmpty, !id.contains("/"), (try? discard(file)) != nil else { return false }
        if fm.fileExists(atPath: side.path) { try? discard(side) }
        return true
    }

    static func when(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_TW")
        f.dateFormat = Calendar.current.isDateInToday(d) ? "今天 HH:mm" : Calendar.current.isDateInYesterday(d) ? "昨天 HH:mm" : "M月d日 HH:mm"
        return f.string(from: d)
    }
}

/// Rows that can be clicked: the one under the cursor lights up and the cursor becomes a pointing hand.
class RowList: NSView {
    var rowHeight: CGFloat { 0 }
    var count: Int { 0 }
    private(set) var hover: Int? { didSet { if hover != oldValue { needsDisplay = true } } }
    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(NSRect(x: 0, y: 0, width: bounds.width, height: CGFloat(count) * rowHeight), cursor: .pointingHand) }
    override func mouseEntered(with e: NSEvent) { point(at: e.locationInWindow) }
    override func mouseMoved(with e: NSEvent) { point(at: e.locationInWindow) }
    override func mouseExited(with e: NSEvent) { leave() }
    override func scrollWheel(with e: NSEvent) { super.scrollWheel(with: e); point(at: e.locationInWindow) }
    private func point(at w: NSPoint) {
        let p = convert(w, from: nil), i = Int((p.y / rowHeight).rounded(.down))
        hover = visibleRect.contains(p) && (0..<count).contains(i) ? i : nil
        (hover == nil ? NSCursor.arrow : .pointingHand).set()
    }
    /// The rows are going away, or the cursor is.
    func leave() { if hover != nil { hover = nil; NSCursor.arrow.set() } }
    /// The rows changed under a cursor that may not have moved.
    func rowsChanged() {
        needsDisplay = true; window?.invalidateCursorRects(for: self)
        if hover != nil, let w = window { point(at: w.mouseLocationOutsideOfEventStream) }
    }
}

/// The list of past conversations shown in place of the chat; a click opens one.
final class HistoryList: RowList {
    static let row: CGFloat = 44
    override var rowHeight: CGFloat { Self.row }
    override var count: Int { items.count }
    var items: [Past] = [] { didSet { armed = nil; rowsChanged() } }
    var onPick: ((Past) -> Void)?, onDelete: ((Past) -> Void)?
    var roleTag: (Past) -> String? = { _ in nil }
    /// What a conversation that is still going on is doing.
    var state: (Past) -> String? = { _ in nil }
    /// The row whose delete button was pressed once; a second press deletes it.
    private(set) var armed: Int? { didSet { needsDisplay = true } }
    static let bin: CGFloat = 50
    override func draw(_ r: NSRect) {
        color(0x1B1C22).setFill(); bounds.fill()
        let small: [NSAttributedString.Key: Any] = [.font: ChatView.font(11), .foregroundColor: color(0xA9B4C9)]
        let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
        let big: [NSAttributedString.Key: Any] = [.font: ChatView.font(13), .foregroundColor: color(0xF4F4F4), .paragraphStyle: p]
        for (i, item) in items.enumerated() {
            let y = CGFloat(i) * Self.row
            if i % 2 == 1 || hover == i { color(hover == i ? 0x363B4A : 0x24262F).setFill(); NSRect(x: 0, y: y, width: bounds.width, height: Self.row).fill() }
            var x: CGFloat = 8
            if let s = state(item) as NSString? {
                let lit: [NSAttributedString.Key: Any] = [.font: ChatView.font(11, bold: true), .foregroundColor: color(s == "做完了" ? 0x8BE36B : 0xFFD83D)]
                s.draw(at: NSPoint(x: x, y: y + 4), withAttributes: lit); x += s.size(withAttributes: lit).width + 8
            }
            ([History.when(item.date), roleTag(item)].compactMap { $0 }.joined(separator: "・") as NSString).draw(at: NSPoint(x: x, y: y + 4), withAttributes: small)
            (item.title as NSString).draw(with: NSRect(x: 8, y: y + 20, width: bounds.width - 16 - Self.bin, height: 20), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: big)
            let b = NSRect(x: bounds.width - Self.bin, y: y + 9, width: Self.bin - 6, height: Self.row - 18), on = armed == i
            color(on ? 0xB5443A : hover == i ? 0x5A6176 : 0x3A3D48).setFill(); b.fill()
            let label: [NSAttributedString.Key: Any] = [.font: ChatView.font(11, bold: on), .foregroundColor: color(on ? 0xFFFFFF : 0xC9CED8)]
            let t = (on ? "確定？" : "刪除") as NSString, sz = t.size(withAttributes: label)
            t.draw(at: NSPoint(x: b.midX - sz.width / 2, y: b.midY - sz.height / 2), withAttributes: label)
        }
    }
    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil), i = Int(p.y / Self.row)
        guard items.indices.contains(i) else { armed = nil; return }
        if p.x >= bounds.width - Self.bin { press(i) } else { armed = nil; onPick?(items[i]) }
    }
    /// The first press asks, the second deletes.
    func press(_ i: Int) {
        guard items.indices.contains(i) else { return }
        if armed == i { armed = nil; onDelete?(items[i]) } else { armed = i }
    }
}

/// Commands offered while the message starts with /; a click picks one.
final class SlashMenu: RowList {
    struct Command { let name: String, info: String, arg: Bool }
    static let row: CGFloat = 26
    override var rowHeight: CGFloat { Self.row }
    override var count: Int { items.count }
    var items: [Command] = [] { didSet { if items.map(\.name) != oldValue.map(\.name) { selected = 0 }; rowsChanged() } }
    var onPick: ((Command) -> Void)?
    /// The row Return picks. The arrow keys move it, and so does the mouse, but only when it really moves.
    private(set) var selected = 0 { didSet { needsDisplay = true } }
    func step(_ n: Int) {
        guard !items.isEmpty else { return }
        selected = (selected + n + items.count) % items.count
        scrollToVisible(NSRect(x: 0, y: CGFloat(selected) * Self.row, width: 1, height: Self.row))
    }
    func pickSelected() { if items.indices.contains(selected) { onPick?(items[selected]) } }
    override func mouseMoved(with e: NSEvent) { super.mouseMoved(with: e); if let h = hover { selected = h } }
    override func draw(_ r: NSRect) {
        color(0x2B2E38).setFill(); bounds.fill()
        let name: [NSAttributedString.Key: Any] = [.font: ChatView.font(13, bold: true), .foregroundColor: color(0xFFD83D)]
        let info: [NSAttributedString.Key: Any] = [.font: ChatView.font(12), .foregroundColor: color(0xC9CED8)]
        for (i, c) in items.enumerated() {
            let y = CGFloat(i) * Self.row
            if selected == i { color(0x4A5A3C).setFill(); NSRect(x: 0, y: y, width: bounds.width, height: Self.row).fill() }
            ("/" + c.name as NSString).draw(at: NSPoint(x: 8, y: y + 4), withAttributes: name)
            (c.info as NSString).draw(with: NSRect(x: 118, y: y + 5, width: bounds.width - 124, height: 18), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: info)
        }
    }
    override func mouseDown(with e: NSEvent) {
        let i = Int(convert(e.locationInWindow, from: nil).y / Self.row)
        if items.indices.contains(i) { onPick?(items[i]) }
    }
}
