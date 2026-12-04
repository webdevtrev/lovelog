import SwiftUI

@main
struct LoveLogApp: App {
    init() { TabBadgeStyle.apply()
        Diagnostics.shared.start() }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
