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

/// Oberste Ebene: Regal, darueber Buch, Aufraeumen und Vollbild.
/// Jede Ebene praesentiert nur, was direkt ueber ihr liegt.
struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var store = store
        Group {
            if !store.canRead {
                OnboardingView()
            } else {
                ShelfView()
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .fullScreenCover(item: $store.openBook) { kind in
            BookView(kind: kind)
                .environment(store)
                .presentsCleanup()
                .presentsViewer(when: { store.cleanup == nil })
        }
        .fullScreenCover(item: Binding(
            get: { store.openBook == nil ? store.cleanup : nil },
            set: { store.cleanup = $0 })) { target in
            CleanupView(target: target)
                .environment(store)
                .presentsViewer(when: { true })
        }
        .presentsViewer(when: { store.openBook == nil && store.cleanup == nil })
        .overlay(alignment: .bottom) {
            if let t = store.toast {
                ToastView(text: t)
                    .padding(.bottom, 40)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: t) {
                        try? await Task.sleep(for: .seconds(2))
                        withAnimation { store.toast = nil }
                    }
            }
        }
        .animation(.easeOut(duration: 0.25), value: store.toast)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.refreshAccess() }
        }
    }
}

private struct CleanupHost: ViewModifier {
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        @Bindable var store = store
        content.fullScreenCover(item: $store.cleanup) { target in
            CleanupView(target: target)
                .environment(store)
                .presentsViewer(when: { true })
        }
    }
}

private struct ViewerHost: ViewModifier {
    let when: () -> Bool
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        content.fullScreenCover(item: Binding(
            get: { when() ? store.viewer : nil },
            set: { store.viewer = $0 })) { target in
            PhotoViewer(target: target).environment(store)
        }
    }
}

extension View {
    func presentsCleanup() -> some View { modifier(CleanupHost()) }
    func presentsViewer(when: @escaping () -> Bool) -> some View { modifier(ViewerHost(when: when)) }
}
