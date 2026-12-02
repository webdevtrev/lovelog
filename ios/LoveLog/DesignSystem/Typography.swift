import SwiftUI

/// Fraunces speaks (names, timeline, empty states), Inter carries the interface, Plex Mono holds numbers.
/// Every style scales with Dynamic Type through `relativeTo`.
enum AppFont {
    /// Fraunces 600 · 34 · display
    static let display = Font.custom("Fraunces-SemiBold", size: 34, relativeTo: .largeTitle)
    /// Fraunces 500 · 22 · section voice
    static let section = Font.custom("Fraunces-Regular", size: 22, relativeTo: .title2).weight(.medium)
    /// Inter 400 · 17 · body
    static let body = Font.custom("Inter-Regular", size: 17, relativeTo: .body)
    /// Inter 600 · 15 · UI label
    static let label = Font.custom("Inter-Regular_SemiBold", size: 15, relativeTo: .subheadline)
    /// Fraunces 500 · 17 · idea card titles
    static let cardTitle = Font.custom("Fraunces-Regular", size: 17, relativeTo: .headline).weight(.medium)
    /// Inter 400 · 13 · secondary lines
    static let caption = Font.custom("Inter-Regular", size: 13, relativeTo: .footnote)
    /// Inter 600 · 12 · badges
    static let badge = Font.custom("Inter-Regular_SemiBold", size: 12, relativeTo: .caption)
    /// IBM Plex Mono 500 · 12 · data (dates, averages)
    static let data = Font.custom("IBMPlexMono-Medium", size: 12, relativeTo: .caption)
}
