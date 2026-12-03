import Foundation
import Supabase

/// Postgres `date` columns are calendar days. They decode as midnight UTC, so they are picked, written and
/// shown in UTC too; otherwise a day would shift in time zones east or west of it.
enum DayDate {
    static let utc: TimeZone = .gmt
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar
    }

    static func string(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func json(_ date: Date?) -> AnyJSON { date.map { .string(string($0)) } ?? .null }

    /// The day it is where the person is, as a `DayDate` value.
    static func today(now: Date = .now, local: Calendar = .current) -> Date {
        let parts = local.dateComponents([.year, .month, .day], from: now)
        return calendar.date(from: parts) ?? now
    }

    static func long(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.month(.wide).day().year()
        style.timeZone = utc
        return date.formatted(style)
    }
}
