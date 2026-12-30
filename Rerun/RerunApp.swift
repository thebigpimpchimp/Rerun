import SwiftUI

@main
struct RerunApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let kind = ProcessInfo.processInfo.environment["RERUN_BARE"] {
                BareProbe(kind: kind)
            } else {
                RootView().environment(model)
            }
            #else
            RootView()
                .environment(model)
            #endif
        }
    }
}

struct RootView: View {
    private enum Place: Hashable {
        case home, channels, search, account
        case channel(String)
    }

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var place = Place.home

    var body: some View {
        @Bindable var model = model

        TabView(selection: $place) {
            Tab("Home", systemImage: "play.house", value: Place.home) {
                ChannelNavigation { HomeView() }
            }
            Tab("Channels", systemImage: "person.2", value: Place.channels) {
                ChannelNavigation { ChannelsView() }
            }
            Tab("Search", systemImage: "magnifyingglass", value: Place.search, role: .search) {
                // Moves the search field out from under the sidebar's label in the corner.
                ChannelNavigation(topInset: 70) { SearchView() }
            }
            Tab("Account", systemImage: "person.crop.circle", value: Place.account) {
                AccountView()
            }
            TabSection("Subscriptions") {
                ForEach(model.library.subscriptions) { channel in
                    Tab(
                        channel.name,
                        systemImage: channel.stream == nil ? "play.square.stack" : "dot.radiowaves.left.and.right",
                        value: Place.channel(channel.login)
                    ) {
                        ChannelNavigation { ChannelView(channel: channel) }
                    }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .hidesSidebarArrow()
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
        .onChange(of: model.library.subscriptions) { _, subscriptions in
            // Don't leave the sidebar pointing at a channel that's no longer in it.
            if case .channel(let login) = place, !subscriptions.contains(where: { $0.login == login }) {
                place = .home
            }
        }
    }
}

extension EnvironmentValues {
    /// Pushes a channel's page onto whichever tab the view is in.
    @Entry var openChannel: (Channel) -> Void = { _ in }
}

/// A navigation stack whose pages are channels.
struct ChannelNavigation<Root: View>: View {
    /// Space above the first page only.
    var topInset: CGFloat = 0
    @ViewBuilder let root: Root
    @State private var path: [Channel] = []

    var body: some View {
        NavigationStack(path: $path) {
            root.navigationDestination(for: Channel.self) { ChannelView(channel: $0) }
        }
        .padding(.top, path.isEmpty ? topInset : 0)
        .environment(\.openChannel) { path.append($0) }
    }
}
