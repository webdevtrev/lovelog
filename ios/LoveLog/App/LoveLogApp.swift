import SwiftUI

@main
struct LoveLogApp: App {
    init() { TabBadgeStyle.apply() }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
