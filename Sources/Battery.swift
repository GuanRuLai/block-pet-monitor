import Foundation

/// A healthy battery, week after week, is worth levels: the reading at the start of each week against the one a week before.
extension PetSave {
    enum BatteryNews: Equatable { case first, same, kept(levels: Int), dropped(from: Int, to: Int) }
    /// Levels for one week the battery held up.
    static let batteryLevels = 2

    /// Called with each reading; at the turn of a week it compares and starts the next week from today's reading.
    func check(_ b: BatteryHealth, now: Date = Date()) -> BatteryNews {
        let week = Self.week(now), last = d.integer(forKey: "batteryWeek"), base = d.integer(forKey: "batteryBase")
        guard last != week || base == 0 else { return .same }
        d.set(week, forKey: "batteryWeek"); d.set(b.health, forKey: "batteryBase")
        if base == 0 { return .first }
        return b.health >= base ? .kept(levels: min(Self.batteryLevels, Self.topLevel - level)) : .dropped(from: base, to: b.health)
    }
    /// The health the coming week has to keep, if a week has started.
    var batteryBase: Int? { let b = d.integer(forKey: "batteryBase"); return b > 0 ? b : nil }
    /// Weeks begin on Monday, the same for everyone in one place.
    static func week(_ date: Date) -> Int {
        var c = Calendar(identifier: .iso8601); c.timeZone = .current
        let k = c.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return k.yearForWeekOfYear! * 100 + k.weekOfYear!
    }
}
