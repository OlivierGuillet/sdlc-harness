import SwiftUI

/// A sample screen above the home screen.
struct HomeDetailView: View {
    var body: some View {
        Text(.homeDetailMessage)
            .navigationTitle(Text(.homeDetailTitle))
    }
}

#Preview {
    NavigationStack {
        HomeDetailView()
    }
}
