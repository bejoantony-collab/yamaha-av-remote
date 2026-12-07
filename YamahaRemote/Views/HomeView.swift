import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: ReceiverStore
    @Binding var tab: Int

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                powerCard
                if store.current.power {
                    VolumeDial()
                        .card()
                    sourceCard
                    if store.zone?.sceneCount ?? 0 > 0 { scenesCard }
                    sleepCard
                }
            }
            .padding()
            .animation(.easeInOut(duration: 0.25), value: store.current.power)
        }
        .refreshable { await store.refreshAll() }
    }

    private var powerCard: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(store.deviceName).font(.title3.bold())
                Text("\(store.model) · \(store.zone?.name ?? "")")
                    .font(.subheadline).foregroundStyle(Theme.secondary)
                Text(store.current.power ? "On" : "Standby")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(store.current.power ? .green : Theme.secondary)
            }
            Spacer()
            RoundButton(systemName: "power", size: 64, active: store.current.power) {
                store.togglePower()
            }
        }
        .card()
    }

    private var sourceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Now")
            Button { tab = 1 } label: {
                row(icon: store.inputIcon(store.current.input), title: "Input", value: store.name(store.current.input))
            }.buttonStyle(.plain)
            if store.zone?.has("sound_program") == true {
                Divider().overlay(Theme.cardStroke)
                Button { tab = 2 } label: {
                    row(icon: "waveform", title: "Sound program", value: store.name(store.current.soundProgram))
                }.buttonStyle(.plain)
            }
            if store.currentInputType != "none" {
                Divider().overlay(Theme.cardStroke)
                Button { tab = 3 } label: {
                    row(icon: "music.note", title: "Playing", value: nowPlayingLine)
                }.buttonStyle(.plain)
            }
        }
        .card()
    }

    private var nowPlayingLine: String {
        switch store.currentInputType {
        case "tuner":
            let t = store.tuner
            if t.band == "fm" { return t.rdsName.isEmpty ? ReceiverStore.formatFrequency(band: "fm", value: t.fmKHz) : t.rdsName }
            if t.band == "am" { return ReceiverStore.formatFrequency(band: "am", value: t.amKHz) }
            return t.dabService
        default:
            let n = store.nowPlaying
            if n.track.isEmpty { return n.playback.capitalized }
            return n.artist.isEmpty ? n.track : "\(n.track) – \(n.artist)"
        }
    }

    private func row(icon: String, title: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).frame(width: 28).foregroundStyle(Theme.accent)
            Text(title).foregroundStyle(Theme.secondary)
            Spacer()
            Text(value).fontWeight(.semibold).lineLimit(1)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.secondary)
        }
        .contentShape(Rectangle())
    }

    private var scenesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Scenes")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(1...(store.zone?.sceneCount ?? 4), id: \.self) { n in
                    Chip(title: "Scene \(n)", selected: false) { store.recallScene(n) }
                }
            }
        }
        .card()
    }

    private var sleepCard: some View {
        HStack {
            Image(systemName: "moon.zzz.fill").foregroundStyle(Theme.accent)
            Text("Sleep timer")
            Spacer()
            Menu {
                ForEach([0, 30, 60, 90, 120], id: \.self) { m in
                    Button(m == 0 ? "Off" : "\(m) min") { store.setSleep(m) }
                }
            } label: {
                Text(store.current.sleep == 0 ? "Off" : "\(store.current.sleep) min")
                    .fontWeight(.semibold)
            }
        }
        .card()
    }
}

/// Circular volume control: drag up/down on the dial, or tap − / +.
struct VolumeDial: View {
    @EnvironmentObject var store: ReceiverStore
    @State private var dragStart: Int?
    @State private var lastHaptic = 0

    private var range: NumericRange { store.zone?.volume ?? NumericRange(min: 0, max: 161, step: 1) }
    private var fraction: Double {
        let r = range
        return r.max > r.min ? (Double(store.current.volume) - r.min) / (r.max - r.min) : 0
    }

    var body: some View {
        VStack(spacing: 16) {
            SectionTitle(text: "Volume")
            ZStack {
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(Color.white.opacity(0.1), style: StrokeStyle(lineWidth: 16, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Circle()
                    .trim(from: 0, to: 0.75 * fraction)
                    .stroke(AngularGradient(colors: [Theme.accent.opacity(0.5), Theme.accent], center: .center,
                                            startAngle: .degrees(0), endAngle: .degrees(270 * max(fraction, 0.01))),
                            style: StrokeStyle(lineWidth: 16, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .animation(.easeOut(duration: 0.15), value: fraction)
                VStack(spacing: 4) {
                    Text(store.current.mute ? "Muted" : store.volumeText)
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(store.current.mute ? Theme.secondary : .white)
                    Text("drag to adjust").font(.caption2).foregroundStyle(Theme.secondary)
                }
            }
            .frame(width: 220, height: 220)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { g in
                        store.isInteracting = true
                        let start = dragStart ?? store.current.volume
                        dragStart = start
                        // 3 points of drag per volume step, upward = louder
                        let delta = Int((-g.translation.height / 3).rounded())
                        let v = clamp(start + delta * Int(range.step))
                        if v != store.current.volume {
                            if abs(v - lastHaptic) >= 4 {
                                UISelectionFeedbackGenerator().selectionChanged()
                                lastHaptic = v
                            }
                            store.setVolume(v)
                        }
                    }
                    .onEnded { _ in
                        store.setVolume(store.current.volume, final: true)
                        dragStart = nil
                        store.isInteracting = false
                    }
            )

            HStack(spacing: 28) {
                RoundButton(systemName: "minus", size: 58) { store.stepVolume(up: false) }
                RoundButton(systemName: store.current.mute ? "speaker.slash.fill" : "speaker.wave.2.fill",
                            size: 58, active: store.current.mute) { store.toggleMute() }
                RoundButton(systemName: "plus", size: 58) { store.stepVolume(up: true) }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func clamp(_ v: Int) -> Int {
        min(max(v, Int(range.min)), Int(range.max))
    }
}
