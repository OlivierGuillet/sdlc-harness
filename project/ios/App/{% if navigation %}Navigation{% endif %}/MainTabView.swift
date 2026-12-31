import SwiftUI

/// One tab per destination, each with its own navigation stack. Each window restores its own state.
struct MainTabView: View {
    @SceneStorage("navigation") private var savedNavigation: Data?
    @State private var navigation: NavigationState

    /// What the scene stored replaces the content of the given state when the view appears.
    init(navigation: NavigationState = NavigationState(restoring: nil)) {
        _navigation = State(initialValue: navigation)
    }

    var body: some View {
        TabView(selection: $navigation.selected) {
            ForEach(Destination.allCases) { destination in
                Tab(value: destination) {
                    NavigationStack(path: path(of: destination)) {
                        screen(of: destination)
                            .navigationTitle(Text(destination.title))
                    }
                } label: {
                    Label {
                        Text(destination.title)
                    } icon: {
                        Image(systemName: destination.symbol)
                    }
                }
            }
        }
        .onAppear {
            if let savedNavigation { navigation.restore(savedNavigation) }
        }
        .onChange(of: navigation.restorationData) { _, data in
            savedNavigation = data
        }
    }

    private func path(of destination: Destination) -> Binding<[String]> {
        Binding {
            navigation.paths[destination] ?? []
        } set: { path in
            navigation.paths[destination] = path
        }
    }

    @ViewBuilder
    private func screen(of destination: Destination) -> some View {
        switch destination {
        case .home:
            VStack(spacing: 16) {
                Text(.homeGreeting)
                NavigationLink(value: "sample") { Text(.homeDetailLink) }
            }
            .navigationDestination(for: String.self) { _ in HomeDetailView() }
        case .favorites:
            Text(.favoritesMessage)
        case .profile:
            Text(.profileMessage)
        }
    }
}

#Preview {
    MainTabView()
}
