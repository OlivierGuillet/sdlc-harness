import SwiftUI

/// A sample screen above the home screen.
struct HomeDetailView: View {
    let name: String

    var body: some View {
        Text(verbatim: name)
            .navigationTitle(Text(.homeDetailTitle))
    }
}

#Preview {
    NavigationStack {
        HomeDetailView(name: "sample")
    }
}
