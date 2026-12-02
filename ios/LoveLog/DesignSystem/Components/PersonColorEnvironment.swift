import SwiftUI

private struct PersonColorKey: EnvironmentKey {
    static let defaultValue = PersonColor.rose
}

extension EnvironmentValues {
    /// The signed-in person's color. Primary buttons, links and the active tab use it, so nothing on
    /// the phone reads as belonging to the other partner. (When reviewing as a phone-only partner,
    /// the review form overrides it with that partner's color.)
    var personColor: PersonColor {
        get { self[PersonColorKey.self] }
        set { self[PersonColorKey.self] = newValue }
    }
}

extension View {
    func personColor(_ color: PersonColor) -> some View { environment(\.personColor, color) }
}
