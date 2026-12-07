import SwiftUI

@main
struct AVRemoteApp: App {
    @StateObject private var store = ReceiverStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: ReceiverStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack(alignment: .top) {
            Theme.background.ignoresSafeArea()
            if store.connected {
                MainTabs()
            } else {
                SetupView()
            }
            if let message = store.errorMessage {
                ErrorBanner(message: message) { store.errorMessage = nil }
                    .padding(.horizontal)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(1)
            }
        }
        .animation(.spring(duration: 0.3), value: store.errorMessage)
        .onChange(of: scenePhase) { _, phase in
            guard store.connected else { return }
            switch phase {
            case .active:
                store.startPolling()
                Task { await store.refreshAll() }
            case .background:
                store.stopPolling()
            default: break
            }
        }
    }
}

struct ErrorBanner: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(message).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            Button(action: dismiss) { Image(systemName: "xmark").font(.footnote.bold()) }
                .buttonStyle(.plain)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .task(id: message) {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            dismiss()
        }
    }
}
