import SwiftUI

/// On-screen menu navigation, like the cursor ring on the hardware remote.
struct RemoteView: View {
    @EnvironmentObject var store: ReceiverStore

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 18) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 14) {
                        ForEach(menuButtons, id: \.self) { key in
                            let info = ReceiverStore.remoteMenuLabels[key] ?? (label: ReceiverStore.prettify(key), icon: "circle")
                            RoundButton(systemName: info.icon, size: 52, label: info.label) { store.menu(key) }
                        }
                    }
                    DPad()
                        .padding(.vertical, 6)
                    HStack(spacing: 40) {
                        RoundButton(systemName: "arrow.uturn.backward", size: 54, label: "Return") { store.cursor(.back) }
                        if !store.menuKeys.contains("home") {
                            RoundButton(systemName: "house", size: 54, label: "Home") { store.cursor(.home) }
                        }
                    }
                    if !colorKeys.isEmpty {
                        HStack(spacing: 14) {
                            ForEach(colorKeys, id: \.self) { key in
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    store.menu(key)
                                } label: {
                                    Capsule().fill(color(key)).frame(height: 30)
                                        .overlay(Text(key.capitalized).font(.caption2.bold()).foregroundStyle(.black.opacity(0.7)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .card(padding: 20)

                VStack(spacing: 14) {
                    HStack {
                        RoundButton(systemName: "minus", size: 50) { store.stepVolume(up: false) }
                        Spacer()
                        VStack(spacing: 2) {
                            Text(store.current.mute ? "Muted" : store.volumeText)
                                .font(.title3.bold().monospacedDigit())
                            Text("Volume").font(.caption2).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        RoundButton(systemName: "plus", size: 50) { store.stepVolume(up: true) }
                    }
                    HStack {
                        RoundButton(systemName: "power", size: 50, active: store.current.power) { store.togglePower() }
                        Spacer()
                        RoundButton(systemName: store.current.mute ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                    size: 50, active: store.current.mute) { store.toggleMute() }
                    }
                }
                .card()

                SystemSettingsCard()

                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(text: "Whole house")
                    Toggle(isOn: Binding(get: { store.partyMode }, set: { store.setPartyMode($0) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Party mode").font(.body.weight(.medium))
                            Text("Plays the main zone's source in every zone").font(.caption).foregroundStyle(Theme.secondary)
                        }
                    }
                    .tint(Theme.accent)
                    if store.zones.count > 1 {
                        Button(role: .destructive) { store.allZonesOff() } label: {
                            Label("Turn all zones off", systemImage: "power")
                        }
                    }
                }
                .card()
            }
            .padding()
        }
    }
}

extension RemoteView {
    private static let colors = ["red", "green", "yellow", "blue"]
    var menuButtons: [String] { store.menuKeys.filter { !Self.colors.contains($0) } }
    var colorKeys: [String] { store.menuKeys.filter { Self.colors.contains($0) } }
    func color(_ key: String) -> Color {
        switch key {
        case "red": return Color(red: 0.95, green: 0.35, blue: 0.35)
        case "green": return Color(red: 0.35, green: 0.85, blue: 0.45)
        case "yellow": return Color(red: 0.98, green: 0.85, blue: 0.3)
        default: return Color(red: 0.35, green: 0.6, blue: 0.98)
        }
    }
}

/// HDMI outputs, dimmer, speaker pattern and other receiver-wide settings.
struct SystemSettingsCard: View {
    @EnvironmentObject var store: ReceiverStore

    var body: some View {
        let toggles = ReceiverStore.systemToggles.filter { store.systemFuncs.contains($0.id) }
        let hasDimmer = store.systemFuncs.contains("dimmer")
        let hasPattern = store.systemFuncs.contains("speaker_pattern") && store.speakerPatternCount > 1
        if !toggles.isEmpty || hasDimmer || hasPattern {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(text: "Receiver settings")
                ForEach(toggles) { t in
                    Toggle(isOn: Binding(get: { store.system.flags[t.id] ?? false },
                                         set: { store.setSystemFlag(t, $0) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.label).font(.body.weight(.medium))
                            if !t.detail.isEmpty {
                                Text(t.detail).font(.caption).foregroundStyle(Theme.secondary)
                            }
                        }
                    }
                    .tint(Theme.accent)
                }
                if hasDimmer {
                    HStack {
                        Text("Front display")
                        Spacer()
                        Menu {
                            ForEach(Int(store.dimmerRange.min)...Int(store.dimmerRange.max), id: \.self) { v in
                                Button(dimmerLabel(v)) { store.setDimmer(v) }
                            }
                        } label: {
                            Text(dimmerLabel(store.system.dimmer)).fontWeight(.semibold)
                        }
                    }
                }
                if hasPattern {
                    HStack {
                        Text("Speaker pattern")
                        Spacer()
                        Picker("Speaker pattern", selection: Binding(get: { store.system.speakerPattern },
                                                                       set: { store.setSpeakerPattern($0) })) {
                            ForEach(1...store.speakerPatternCount, id: \.self) { Text("Pattern \($0)").tag($0) }
                        }
                    }
                }
            }
            .card()
        }
    }

    private func dimmerLabel(_ v: Int) -> String {
        v < 0 ? "Auto" : v == 0 ? "Darkest" : "Level \(v)"
    }
}

struct DPad: View {
    @EnvironmentObject var store: ReceiverStore
    private let size: CGFloat = 230

    var body: some View {
        ZStack {
            Circle().fill(Theme.card).overlay(Circle().stroke(Theme.cardStroke))
            arrow("chevron.up", .up).offset(y: -size * 0.34)
            arrow("chevron.down", .down).offset(y: size * 0.34)
            arrow("chevron.left", .left).offset(x: -size * 0.34)
            arrow("chevron.right", .right).offset(x: size * 0.34)
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                store.cursor(.select)
            } label: {
                Text("ENTER")
                    .font(.footnote.weight(.bold))
                    .tracking(1)
                    .frame(width: size * 0.38, height: size * 0.38)
                    .background(Theme.accent, in: Circle())
                    .foregroundStyle(.black)
            }
            .buttonStyle(.plain)
        }
        .frame(width: size, height: size)
    }

    private func arrow(_ icon: String, _ key: YNCClient.CursorKey) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            store.cursor(key)
        } label: {
            Image(systemName: icon)
                .font(.title2.weight(.bold))
                .frame(width: 64, height: 64)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
