import SwiftUI

struct PlayView: View {
    @EnvironmentObject var store: ReceiverStore

    var body: some View {
        ScrollView {
            if !store.current.power {
                PowerOffNotice()
            } else {
                VStack(spacing: 16) {
                    switch store.currentInputType {
                    case "tuner": TunerPanel()
                    case "netusb": NetPanel()
                    default:
                        VStack(spacing: 12) {
                            Image(systemName: store.inputIcon(store.current.input))
                                .font(.system(size: 54)).foregroundStyle(Theme.secondary)
                            Text(store.name(store.current.input)).font(.title2.bold())
                            Text("This input is controlled from its own device. Use the Remote tab for the receiver's on-screen menus.")
                                .font(.subheadline).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                        }
                        .padding(.top, 60)
                    }
                }
                .padding()
            }
        }
        .task { await store.loadPresets() }
    }
}

// MARK: - Tuner

struct TunerPanel: View {
    @EnvironmentObject var store: ReceiverStore
    @State private var showDirect = false
    @State private var directText = ""

    var body: some View {
        let t = store.tuner
        VStack(spacing: 16) {
            VStack(spacing: 12) {
                if store.tunerBands.count > 1 {
                    Picker("Band", selection: Binding(get: { t.band }, set: { store.tunerBand($0) })) {
                        ForEach(store.tunerBands, id: \.self) { Text($0.uppercased()).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Button { directText = ""; showDirect = true } label: {
                    VStack(spacing: 4) {
                        Text(frequencyText(t))
                            .font(.system(size: 48, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text(t.band == "fm" ? "MHz" : t.band == "am" ? "kHz" : "DAB")
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                if !t.rdsName.isEmpty || !t.rdsText.isEmpty {
                    VStack(spacing: 2) {
                        Text(t.rdsName).font(.headline)
                        Text(t.rdsText).font(.caption).foregroundStyle(Theme.secondary).lineLimit(2)
                    }
                }
                if t.presetNumber > 0 {
                    Text("Preset \(t.presetNumber)").font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Theme.accentSoft, in: Capsule())
                }
                HStack(spacing: 18) {
                    RoundButton(systemName: "backward.end.alt.fill", size: 50, label: "Seek") { store.tunerTune("auto_down") }
                    RoundButton(systemName: "chevron.left", size: 50, label: "Step") { store.tunerTune("down") }
                    RoundButton(systemName: "chevron.right", size: 50, label: "Step") { store.tunerTune("up") }
                    RoundButton(systemName: "forward.end.alt.fill", size: 50, label: "Seek") { store.tunerTune("auto_up") }
                }
            }
            .card()

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionTitle(text: "Presets")
                    Button { store.tunerSwitchPreset(next: false) } label: { Image(systemName: "chevron.up") }
                    Button { store.tunerSwitchPreset(next: true) } label: { Image(systemName: "chevron.down") }
                }
                if store.tunerPresets.isEmpty {
                    Text("No presets saved yet.").font(.footnote).foregroundStyle(Theme.secondary)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(store.tunerPresets) { p in
                        Button { store.tunerRecall(p.id) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(p.id)").font(.caption2).foregroundStyle(Theme.secondary)
                                Text(p.title).font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(t.presetNumber == p.id ? Theme.accentSoft : Theme.card,
                                        in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Save current station here") { store.tunerStore(p.id) }
                        }
                    }
                }
                if !store.legacy {
                    Menu {
                        ForEach(1...40, id: \.self) { n in
                            Button("Preset \(n)\(store.tunerPresets.contains { $0.id == n } ? " (replace)" : "")") {
                                store.tunerStore(n)
                            }
                        }
                    } label: {
                        Label("Save this station", systemImage: "star")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                if store.tunerFuncs.contains("fm_auto_preset") {
                    Button {
                        store.tunerAutoPreset()
                    } label: {
                        Label("Auto-preset FM stations", systemImage: "wand.and.stars")
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
            .card()
        }
        .alert("Tune to frequency", isPresented: $showDirect) {
            TextField(t.band == "fm" ? "e.g. 101.1" : "e.g. 1010", text: $directText)
                .keyboardType(.decimalPad)
            Button("Tune") { tuneDirect(band: t.band) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(t.band == "fm" ? "Enter FM frequency in MHz" : "Enter AM frequency in kHz")
        }
    }

    private func frequencyText(_ t: TunerState) -> String {
        switch t.band {
        case "fm": return String(format: "%.2f", Double(t.fmKHz) / 1000)
        case "am": return "\(t.amKHz)"
        default: return t.dabService.isEmpty ? "—" : t.dabService
        }
    }

    private func tuneDirect(band: String) {
        guard let v = Double(directText.replacingOccurrences(of: ",", with: ".")) else { return }
        let khz = band == "fm" ? Int((v * 1000).rounded()) : Int(v)
        store.tunerFrequency(khz)
    }
}

// MARK: - Network / USB

struct NetPanel: View {
    @EnvironmentObject var store: ReceiverStore

    var body: some View {
        let n = store.nowPlaying
        VStack(spacing: 16) {
            VStack(spacing: 14) {
                AsyncImage(url: n.artURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    ZStack {
                        Theme.card
                        Image(systemName: store.inputIcon(store.current.input))
                            .font(.system(size: 60)).foregroundStyle(Theme.secondary)
                    }
                }
                .frame(width: 240, height: 240)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.4), radius: 16, y: 8)

                VStack(spacing: 4) {
                    Text(n.track.isEmpty ? store.name(store.current.input) : n.track)
                        .font(.title3.bold()).multilineTextAlignment(.center)
                    if !n.artist.isEmpty { Text(n.artist).foregroundStyle(Theme.accent) }
                    if !n.album.isEmpty { Text(n.album).font(.caption).foregroundStyle(Theme.secondary) }
                }

                if n.totalTime > 0 {
                    VStack(spacing: 4) {
                        ProgressView(value: Double(min(n.playTime, n.totalTime)), total: Double(n.totalTime))
                        HStack {
                            Text(timeString(n.playTime))
                            Spacer()
                            Text(timeString(n.totalTime))
                        }
                        .font(.caption2.monospacedDigit()).foregroundStyle(Theme.secondary)
                    }
                }

                HStack(spacing: 22) {
                    RoundButton(systemName: "shuffle", size: 44, active: n.shuffle != "off") { store.toggleShuffle() }
                    RoundButton(systemName: "backward.fill", size: 54) { store.playback("previous") }
                    RoundButton(systemName: n.playback == "play" ? "pause.fill" : "play.fill", size: 70, active: true) {
                        store.playback(n.playback == "play" ? "pause" : "play")
                    }
                    RoundButton(systemName: "forward.fill", size: 54) { store.playback("next") }
                    RoundButton(systemName: n.repeatMode == "one" ? "repeat.1" : "repeat", size: 44,
                                active: n.repeatMode != "off") { store.toggleRepeat() }
                }
                Button { store.playback("stop") } label: {
                    Label("Stop", systemImage: "stop.fill").font(.caption.weight(.semibold))
                }
            }
            .frame(maxWidth: .infinity)
            .card()

            if !store.recent.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: "Recently played")
                    ForEach(store.recent.prefix(10)) { p in
                        Button { store.netRecallRecent(p.id) } label: {
                            HStack {
                                Image(systemName: "clock.arrow.circlepath").foregroundStyle(Theme.secondary)
                                VStack(alignment: .leading) {
                                    Text(p.title).lineLimit(1)
                                    Text(p.subtitle).font(.caption).foregroundStyle(Theme.secondary)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .card()
            }

            NavigationLink {
                BrowseView()
            } label: {
                HStack {
                    Image(systemName: "list.bullet").foregroundStyle(Theme.accent)
                    Text("Browse \(store.name(store.current.input))")
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Theme.secondary)
                }
                .card()
            }
            .buttonStyle(.plain)

            if !store.legacy {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(text: "Favorites")
                if store.netPresets.isEmpty {
                    Text("No favorites saved yet. Use \"Save as favorite\" while something is playing.")
                        .font(.footnote).foregroundStyle(Theme.secondary)
                }
                ForEach(store.netPresets) { p in
                    Button { store.netRecall(p.id) } label: {
                        HStack {
                            Text("\(p.id)").font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary).frame(width: 24)
                            VStack(alignment: .leading) {
                                Text(p.title).lineLimit(1)
                                Text(p.subtitle).font(.caption).foregroundStyle(Theme.secondary)
                            }
                            Spacer()
                            Image(systemName: "play.circle").foregroundStyle(Theme.accent)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Menu {
                    ForEach(1...40, id: \.self) { i in
                        Button("Favorite \(i)\(store.netPresets.contains { $0.id == i } ? " (replace)" : "")") { store.netStore(i) }
                    }
                } label: {
                    Label("Save as favorite", systemImage: "star").font(.subheadline.weight(.semibold))
                }
            }
            .card()
            }
        }
    }
}

// MARK: - Browse

struct BrowseView: View {
    @EnvironmentObject var store: ReceiverStore
    @State private var loading = false

    var body: some View {
        List {
            if store.browse.layer > 0 {
                Button {
                    Task { await store.listBack() }
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }
            }
            ForEach(store.browse.items) { item in
                Button {
                    Task { await store.openListItem(item) }
                } label: {
                    HStack {
                        Image(systemName: item.canSelect ? "folder.fill" : "music.note")
                            .foregroundStyle(Theme.accent).frame(width: 24)
                        Text(item.text).foregroundStyle(.white)
                        Spacer()
                        if item.canSelect { Image(systemName: "chevron.right").foregroundStyle(Theme.secondary) }
                    }
                }
                .onAppear {
                    if item.id == store.browse.items.last?.id && store.browse.items.count < store.browse.total && !loading {
                        loading = true
                        Task {
                            await store.loadList(index: store.browse.items.count)
                            loading = false
                        }
                    }
                }
            }
            if store.browse.items.isEmpty {
                Text("Nothing to show here.").foregroundStyle(Theme.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(store.browse.title.isEmpty ? "Browse" : store.browse.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.loadList() }
        .refreshable { await store.loadList() }
    }
}
