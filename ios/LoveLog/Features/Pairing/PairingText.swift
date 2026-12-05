import Foundation

/// The pairing RPCs raise short plain messages; this is the one place they become friendly words.
enum PairingText {
    static func message(_ error: AppError, handle: String? = nil) -> String {
        guard case .conflict(let raw) = error else {
            return error.isNetwork ? "You're offline. Check your connection and try again." : "That didn't work. Please try again."
        }
        switch raw {
        case "already paired": return "You're already paired. Unpair first from the Us tab."
        case "recipient already paired": return handle.map { "@\($0) is already paired." } ?? "They're already paired with someone."
        case "sender already paired": return "They've paired with someone else since asking."
        case "request already sent": return "You've already sent them a request."
        case "they already asked you": return "They've already sent you a request. Accept theirs instead."
        case "recipient not found": return "We couldn't find that person."
        case "not your offline partner": return "That partner is no longer on this phone."
        case "no such pending request": return "That request is no longer waiting."
        case "cannot pair with yourself": return "That's you."
        default: return "That didn't work. Please try again."
        }
    }

    static func stage(_ raw: String?) -> String? {
        switch raw {
        case "dating": "Dating"
        case "engaged": "Engaged"
        case "married": "Married"
        default: nil
        }
    }

    static func dates(_ couple: Couple) -> String? {
        let parts = [couple.datingSince.map { "Together since \(DayDate.long($0))" },
                     couple.engagedOn.map { "engaged \(DayDate.long($0))" },
                     couple.marriedOn.map { "married \(DayDate.long($0))" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "1 yr", "3 mo", "12 days": a plain fact, never a countdown.
    static func together(since: Date, now: Date = DayDate.today()) -> String {
        let parts = DayDate.calendar.dateComponents([.year, .month, .day], from: since, to: now)
        if let years = parts.year, years > 0 { return "\(years) yr" }
        if let months = parts.month, months > 0 { return "\(months) mo" }
        let days = max(0, parts.day ?? 0)
        return days == 1 ? "1 day" : "\(days) days"
    }
}
