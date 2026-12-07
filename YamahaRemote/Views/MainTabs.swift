import SwiftUI

struct MainTabs: View {
    @EnvironmentObject var store: ReceiverStore
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            screen(HomeView(tab: $tab), title: "Home")
                .tabItem { Label("Home", systemImage: "house.fill") }.tag(0)
            screen(InputsView(), title: "Inputs")
                .tabItem { Label("Inputs", systemImage: "square.grid.2x2.fill") }.tag(1)
            screen(SoundView(), title: "Sound")
                .tabItem { Label("Sound", systemImage: "waveform") }.tag(2)
            screen(PlayView(), title: "Playing")
                .tabItem { Label("Playing", systemImage: "play.circle.fill") }.tag(3)
            screen(RemoteView(), title: "Remote")
                .tabItem { Label("Remote", systemImage: "dpad.fill") }.tag(4)
        }
    }

    private func screen<V: View>(_ content: V, title: String) -> some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                content
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { ZoneMenu() }
                ToolbarItem(placement: .topBarTrailing) { SettingsButton() }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
    }
}

/// Lets the user pick which zone every screen controls.
struct ZoneMenu: View {
    @EnvironmentObject var store: ReceiverStore

    var body: some View {
        Menu {
            Picker("Zone", selection: $store.zoneID) {
                ForEach(store.zones) { z in
                    Label(z.name, systemImage: store.status[z.id]?.power == true ? "speaker.wave.2.fill" : "speaker.slash")
                        .tag(z.id)
                }
            }
            if store.zones.count > 1 {
                Divider()
                Button(role: .destructive) { store.allZonesOff() } label: {
                    Label("Turn all zones off", systemImage: "power")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(store.current.power ? Color.green : Color.gray)
                    .frame(width: 8, height: 8)
                Text(store.zone?.name ?? "Zone").font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.down").font(.caption2.bold())
            }
            .foregroundStyle(.white)
        }
        .onChange(of: store.zoneID) { _, _ in
            Task { await store.refreshStatus(store.zoneID); await store.refreshPlayback() }
        }
    }
}

struct SettingsButton: View {
    @State private var show = false
    var body: some View {
        Button { show = true } label: { Image(systemName: "gearshape") }
            .sheet(isPresented: $show) { SettingsView() }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: ReceiverStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Receiver") {
                    LabeledContent("Name", value: store.deviceName)
                    LabeledContent("Model", value: store.model)
                    LabeledContent("IP address", value: store.host)
                    LabeledContent("Zones", value: store.zones.map(\.name).joined(separator: ", "))
                }
                Section {
                    Button("Refresh everything") { Task { await store.refreshAll() } }
                    Button("Use a different receiver", role: .destructive) {
                        store.disconnect()
                        dismiss()
                    }
                }
                Section("About") {
                    Text("Talks to the receiver directly over your Wi-Fi using Yamaha's network control interfaces. Nothing leaves your home network.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}
