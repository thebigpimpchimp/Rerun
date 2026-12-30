import SwiftUI

@main
struct RerunApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
    }
}

struct RootView: View {
    private enum Place: Hashable {
        case home, library, search, settings
    }

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var place = Place.home

    var body: some View {
        @Bindable var model = model

        TabView(selection: $place) {
            Tab("Home", systemImage: "house", value: Place.home) {
                ChannelNavigation { HomeView() }
            }
            Tab("Library", systemImage: "square.stack.fill", value: Place.library) {
                ChannelNavigation { LibraryView() }
            }
            Tab("Search", systemImage: "magnifyingglass", value: Place.search) {
                ChannelNavigation { SearchView() }
            }
            Tab("Settings", systemImage: "gearshape", value: Place.settings) {
                SettingsView()
            }
        }
        .tabViewStyle(.tabBarOnly)
        .raisesMenu()
        .fullScreenCover(item: $model.nowPlaying) { item in
            PlayerScreen(opening: item)
        }
        .fullScreenCover(isPresented: $model.isSigningIn) {
            SignInView()
        }
        .task(id: model.api.token) {
            await model.refresh()
        }
        .onAppear {
            if !model.isSignedIn, !Library.isDemo { model.isSigningIn = true }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refreshIfStale() } }
        }
    }
}

extension EnvironmentValues {
    /// Pushes a channel's page onto whichever tab the view is in.
    @Entry var openChannel: (Channel) -> Void = { _ in }
}

/// A navigation stack whose pages are channels.
struct ChannelNavigation<Root: View>: View {
    @ViewBuilder let root: Root
    @State private var path: [Channel] = []

    var body: some View {
        NavigationStack(path: $path) {
            root.navigationDestination(for: Channel.self) { ChannelView(channel: $0) }
        }
        .environment(\.openChannel) { path.append($0) }
    }
}
