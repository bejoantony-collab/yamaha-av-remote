import SwiftUI

struct SoundView: View {
    @EnvironmentObject var store: ReceiverStore

    var body: some View {
        ScrollView {
            if !store.current.power {
                PowerOffNotice()
            } else if let zone = store.zone {
                VStack(spacing: 16) {
                    if !store.signal.format.isEmpty && store.signal.format != "---" {
                        HStack {
                            Image(systemName: "waveform.badge.magnifyingglass").foregroundStyle(Theme.accent)
                            Text("Incoming signal")
                            Spacer()
                            Text([store.signal.format, store.signal.sampleRate].filter { !$0.isEmpty }.joined(separator: " · "))
                                .fontWeight(.semibold)
                        }
                        .card(padding: 14)
                    }
                    if zone.has("sound_program") && !zone.soundPrograms.isEmpty {
                        programs(zone)
                    }
                    if zone.has("surr_decoder_type") && !zone.decoderTypes.isEmpty {
                        OptionCard(title: "Surround decoder",
                                   note: "Used when the sound program is Surround Decoder, or with Cinema DSP on 2-channel sources.",
                                   options: zone.decoderTypes, selected: store.current.decoderType,
                                   label: SoundView.decoderName) { store.setDecoderType($0) }
                    }
                    let toggles = ReceiverStore.toggles.filter { zone.has($0.id) }
                    if !toggles.isEmpty { processing(toggles) }
                    if zone.has("tone_control") {
                        ToneCard(range: zone.tone)
                    }
                    if zone.has("equalizer") {
                        EqualizerCard(range: zone.equalizer)
                    }
                    if ["dialogue_level", "dialogue_lift", "subwoofer_volume", "balance"].contains(where: zone.has) {
                        levels(zone)
                    }
                    if zone.has("audio_select") && !zone.audioSelects.isEmpty {
                        OptionCard(title: "Audio input", note: "Which connection the receiver takes sound from for this input.",
                                   options: zone.audioSelects, selected: store.current.audioSelect,
                                   label: SoundView.audioSelectName) { store.setAudioSelect($0) }
                    }
                    if zone.has("link_audio_delay") && !zone.linkDelays.isEmpty {
                        OptionCard(title: "MusicCast link delay", note: "Lip sync favors video; audio sync keeps linked speakers together.",
                                   options: zone.linkDelays, selected: store.current.linkDelay,
                                   label: ReceiverStore.prettify) { store.setLinkDelay($0) }
                    }
                    if zone.has("link_control") && !zone.linkControls.isEmpty {
                        OptionCard(title: "MusicCast link control", note: "How the receiver shares audio with other MusicCast devices.",
                                   options: zone.linkControls, selected: store.current.linkControl,
                                   label: ReceiverStore.prettify) { store.setLinkControl($0) }
                    }
                    if zone.has("link_audio_quality") && !zone.linkQualities.isEmpty {
                        OptionCard(title: "MusicCast link quality", note: nil,
                                   options: zone.linkQualities, selected: store.current.linkQuality,
                                   label: ReceiverStore.prettify) { store.setLinkQuality($0) }
                    }
                }
                .padding()
            }
        }
    }

    private func programs(_ zone: ZoneInfo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Sound program")
            Text(store.name(store.current.soundProgram))
                .font(.title2.bold())
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(zone.soundPrograms, id: \.self) { p in
                    Chip(title: store.name(p), selected: store.current.soundProgram == p) {
                        store.selectSoundProgram(p)
                    }
                }
            }
        }
        .card()
    }

    private func processing(_ toggles: [SoundToggle]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Processing")
            ForEach(toggles) { t in
                Toggle(isOn: Binding(
                    get: { store.current.flags[t.id] ?? false },
                    set: { store.setFlag(t, $0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.label).font(.body.weight(.medium))
                        Text(t.detail).font(.caption).foregroundStyle(Theme.secondary)
                    }
                }
                .tint(Theme.accent)
            }
        }
        .card()
    }

    private func levels(_ zone: ZoneInfo) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(text: "Levels")
            if zone.has("dialogue_level") {
                LevelSlider(title: "Dialogue level", range: zone.dialogue, value: store.current.dialogue,
                            format: { "\($0)" }) { store.setDialogue($0) }
            }
            if zone.has("dialogue_lift") {
                LevelSlider(title: "Dialogue lift (height)", range: zone.dialogueLift, value: store.current.dialogueLift,
                            format: { "\($0)" }) { store.setDialogueLift($0) }
            }
            if zone.has("balance") {
                LevelSlider(title: "Balance", range: zone.balance, value: store.current.balance,
                            format: { $0 == 0 ? "Center" : $0 < 0 ? "L \(-$0)" : "R \($0)" }) { store.setBalance($0) }
            }
            if zone.has("subwoofer_volume") {
                LevelSlider(title: "Subwoofer trim", range: zone.subwoofer, value: store.current.subwoofer,
                            format: { String(format: "%+.1f dB", Double($0) * 0.5) }) { store.setSubwoofer($0) }
            }
        }
        .card()
    }
}

struct ToneCard: View {
    @EnvironmentObject var store: ReceiverStore
    let range: NumericRange

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                SectionTitle(text: "Tone")
                Button("Reset") { store.setTone(bass: 0, treble: 0) }
                    .font(.caption.weight(.semibold))
            }
            LevelSlider(title: "Bass", range: range, value: store.current.bass,
                        format: { String(format: "%+.1f dB", Double($0) * stepDB) }) {
                store.setTone(bass: $0, treble: store.current.treble)
            }
            LevelSlider(title: "Treble", range: range, value: store.current.treble,
                        format: { String(format: "%+.1f dB", Double($0) * stepDB) }) {
                store.setTone(bass: store.current.bass, treble: $0)
            }
        }
        .card()
    }

    /// YXC reports tone in 0.5 dB units on most receivers (range ±12 → ±6 dB).
    private let stepDB = 0.5
}

/// A slider that shows its value live and sends it to the receiver on release.
struct LevelSlider: View {
    let title: String
    let range: NumericRange
    let value: Int
    let format: (Int) -> String
    let commit: (Int) -> Void

    @State private var local: Double?
    @EnvironmentObject var store: ReceiverStore

    var body: some View {
        let shown = Int(local ?? Double(value))
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(format(shown)).monospacedDigit().foregroundStyle(Theme.secondary)
            }
            HStack(spacing: 12) {
                Button { commit(clamp(value - Int(range.step))) } label: { Image(systemName: "minus.circle") }
                Slider(value: Binding(get: { local ?? Double(value) }, set: { local = $0 }),
                       in: range.min...max(range.max, range.min + 1), step: range.step) { editing in
                    store.isInteracting = editing
                    if !editing, let l = local {
                        commit(Int(l))
                        local = nil
                    }
                }
                Button { commit(clamp(value + Int(range.step))) } label: { Image(systemName: "plus.circle") }
            }
            .buttonStyle(.plain)
            .font(.title3)
        }
    }

    private func clamp(_ v: Int) -> Int { min(max(v, Int(range.min)), Int(range.max)) }
}


extension SoundView {
    static func decoderName(_ id: String) -> String {
        let names = [
            "auto": "Auto", "dolby_pl": "Dolby Pro Logic", "dolby_pl2x_movie": "Dolby PLIIx Movie",
            "dolby_pl2x_music": "Dolby PLIIx Music", "dolby_pl2x_game": "Dolby PLIIx Game",
            "dolby_surround": "Dolby Surround", "dts_neural_x": "DTS Neural:X",
            "dts_neo6_cinema": "DTS Neo:6 Cinema", "dts_neo6_music": "DTS Neo:6 Music",
        ]
        return names[id] ?? ReceiverStore.prettify(id)
    }

    static func audioSelectName(_ id: String) -> String {
        ["auto": "Auto", "hdmi": "HDMI", "coax_opt": "Coaxial / Optical", "analog": "Analog"][id] ?? ReceiverStore.prettify(id)
    }
}

/// A card that picks one value from a short list.
struct OptionCard: View {
    let title: String
    let note: String?
    let options: [String]
    let selected: String
    let label: (String) -> String
    let choose: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: title)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(options, id: \.self) { o in
                    Chip(title: label(o), selected: selected == o) { choose(o) }
                }
            }
            if let note {
                Text(note).font(.caption).foregroundStyle(Theme.secondary)
            }
        }
        .card()
    }
}

struct EqualizerCard: View {
    @EnvironmentObject var store: ReceiverStore
    let range: NumericRange

    var body: some View {
        let s = store.current
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                SectionTitle(text: "Equalizer")
                Button("Flat") { store.setEqualizer(low: 0, mid: 0, high: 0) }
                    .font(.caption.weight(.semibold))
            }
            LevelSlider(title: "Low", range: range, value: s.eqLow, format: { String(format: "%+d", $0) }) {
                store.setEqualizer(low: $0, mid: store.current.eqMid, high: store.current.eqHigh)
            }
            LevelSlider(title: "Mid", range: range, value: s.eqMid, format: { String(format: "%+d", $0) }) {
                store.setEqualizer(low: store.current.eqLow, mid: $0, high: store.current.eqHigh)
            }
            LevelSlider(title: "High", range: range, value: s.eqHigh, format: { String(format: "%+d", $0) }) {
                store.setEqualizer(low: store.current.eqLow, mid: store.current.eqMid, high: $0)
            }
        }
        .card()
    }
}
