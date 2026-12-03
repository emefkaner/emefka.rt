import SwiftUI

@main
struct DublicatApp: App {
    @State private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .tint(Theme.accent)
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    @Environment(\.scenePhase) private var scenePhase

    /// Aufgeklapptes iPhone Duo (und iPad): in beiden Richtungen "regular".
    private var wide: Bool { hSize == .regular && vSize == .regular }

    var body: some View {
        @Bindable var store = store
        Group {
            if !store.canRead {
                OnboardingView()
            } else if wide {
                WideLayout()
            } else {
                TabLayout()
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .fullScreenCover(item: $store.session) { s in
            SwipeView(session: s).environment(store)
        }
        .fullScreenCover(item: $store.compare) { c in
            CompareView(set: c).environment(store)
        }
        .overlay(alignment: .bottom) {
            if let t = store.toast {
                ToastView(text: t)
                    .padding(.bottom, 90)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: t) {
                        try? await Task.sleep(for: .seconds(2.2))
                        withAnimation { store.toast = nil }
                    }
            }
        }
        .overlay {
            if let p = store.similarProgress {
                VStack(spacing: 12) {
                    ProgressView(value: p)
                    Text("Ähnliche Fotos werden gesucht…").font(.headline)
                }
                .padding(24)
                .frame(maxWidth: 320)
                .card()
            }
        }
        .animation(.easeOut(duration: 0.25), value: store.toast)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.refreshAccess() }
        }
    }
}

/// iPhone (und Duo zugeklappt): unten Tabs.
struct TabLayout: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        TabView(selection: $store.tab) {
            NavigationStack { HomeView() }
                .tabItem { Label("Sortieren", systemImage: "rectangle.stack") }
                .tag(AppTab.sort)
            NavigationStack { ArchiveView() }
                .tabItem { Label("Archiv", systemImage: "archivebox") }
                .badge(store.archived.count)
                .tag(AppTab.archive)
            NavigationStack { FavoritesView() }
                .tabItem { Label("Favoriten", systemImage: "star") }
                .tag(AppTab.favorites)
            NavigationStack { StatsView() }
                .tabItem { Label("Fortschritt", systemImage: "flame") }
                .tag(AppTab.stats)
        }
    }
}

/// iPhone Duo aufgeklappt: links Sortieren, rechts die anderen Bereiche.
/// Die Luecke zwischen den Spalten liegt auf dem Falz.
struct WideLayout: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        HStack(spacing: Theme.foldGap) {
            NavigationStack { HomeView() }
                .frame(maxWidth: .infinity)
            NavigationStack {
                Group {
                    switch store.tab {
                    case .favorites: FavoritesView()
                    case .stats: StatsView()
                    default: ArchiveView()
                    }
                }
                .safeAreaInset(edge: .top) {
                    Picker("Bereich", selection: $store.tab) {
                        Text("Archiv").tag(AppTab.archive)
                        Text("Favoriten").tag(AppTab.favorites)
                        Text("Fortschritt").tag(AppTab.stats)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .onAppear { if store.tab == .sort { store.tab = .archive } }
    }
}
