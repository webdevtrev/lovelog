import SwiftUI

/// Top-level view. Will route between screens based on session state (P1.2).
struct RootView: View {
    var body: some View {
        #if DEBUG
        ComponentCatalog()
        #else
        Text("Love Log")
        #endif
    }
}

#Preview {
    RootView()
}
