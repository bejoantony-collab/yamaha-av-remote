import SwiftUI

struct InputsView: View {
    @EnvironmentObject var store: ReceiverStore

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            if !store.current.power {
                PowerOffNotice()
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(groups, id: \.title) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle(text: group.title)
                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(group.ids, id: \.self) { id in
                                    InputTile(id: id)
                                }
                            }
                        }
                    }
                }
                .padding()
            }
        }
    }

    private struct InputGroup { let title: String; let ids: [String] }

    private var groups: [InputGroup] {
        let all = store.zone?.inputs ?? []
        let streaming: Set<String> = ["net_radio", "server", "usb", "bluetooth", "airplay", "spotify", "pandora",
                                      "napster", "siriusxm", "juke", "deezer", "tidal", "qobuz", "mc_link",
                                      "amazon_music", "rhapsody", "alexa"]
        func key(_ id: String) -> String { id.lowercased().replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "-", with: "_") }
        let video = all.filter { key($0).hasPrefix("hdmi") || key($0).hasPrefix("av") || key($0) == "v_aux" }
        let net = all.filter { streaming.contains(key($0)) || store.inputs[$0]?.playInfoType == "netusb" }
        let other = all.filter { !video.contains($0) && !net.contains($0) }
        return [InputGroup(title: "Video & HDMI", ids: video),
                InputGroup(title: "Audio, tuner & sync", ids: other),
                InputGroup(title: "Network & streaming", ids: net)].filter { !$0.ids.isEmpty }
    }
}

struct InputTile: View {
    @EnvironmentObject var store: ReceiverStore
    let id: String

    var body: some View {
        let selected = store.current.input == id
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            store.selectInput(id)
        } label: {
            VStack(spacing: 8) {
                Image(systemName: store.inputIcon(id)).font(.title2)
                Text(store.name(id)).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(selected ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .foregroundStyle(selected ? Color.black : Color.white)
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.cardStroke))
        }
        .buttonStyle(.plain)
    }
}

struct PowerOffNotice: View {
    @EnvironmentObject var store: ReceiverStore
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "power.circle").font(.system(size: 60)).foregroundStyle(Theme.secondary)
            Text("\(store.zone?.name ?? "This zone") is in standby").font(.headline)
            Button("Turn on") { store.togglePower() }.buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }
}
