import Foundation

enum CommunityText {
    /// The community RPCs raise short plain messages; this is the one place they become friendly words.
    static func message(_ error: AppError) -> String {
        guard case .conflict(let raw) = error else {
            if error.isNetwork { return "You're offline. Check your connection and try again." }
            return error == .notAllowed ? "That isn't available any more." : "That didn't work. Please try again."
        }
        if raw.contains("duplicate key") { return "You've already reported this one. We have it." }
        switch raw {
        case "publishing is turned off for this account": return "Publishing is turned off for your account. Contact support if you think that's a mistake."
        case "this date was removed from the community": return "This date was removed from the community, so it can't be shared again."
        case "photo is not marked shareable by its author": return "One of those photos hasn't been cleared for sharing by your partner."
        case "photo does not belong to this date": return "One of those photos is no longer part of this date."
        case "only lived dates can be published": return "Only dates you've lived can be shared."
        case "idea not available": return "That date isn't available any more."
        default: return "That didn't work. Please try again."
        }
    }

    static func reason(_ reason: ReportReason) -> String {
        switch reason {
        case .inappropriatePhotos: "Inappropriate photos"
        case .spam: "Spam or advertising"
        case .unsafe: "Unsafe or dangerous"
        case .harassment: "Harassment or hate"
        case .other: "Something else"
        }
    }

    static func distance(_ meters: Double) -> String {
        Measurement(value: meters, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road)) + " away"
    }

    static func subtitle(place: String?, meters: Double?, sharer: String?) -> String {
        [place, meters.map(distance), sharer.map { "shared by \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }

    static func times(_ count: Int, one: String, many: String) -> String { "\(count) \(count == 1 ? one : many)" }
}
