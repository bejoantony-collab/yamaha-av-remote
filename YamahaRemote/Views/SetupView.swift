import SwiftUI

struct SetupView: View {
    @EnvironmentObject var store: ReceiverStore
    @State private var manualHost = ""
    @State private var scanning = false
    @State private var progress = 0.0
    @State private var found: [FoundReceiver] = []
    @State private var scannedOnce = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    Image(systemName: "hifispeaker.2.fill")
                        .font(.system(size: 54))
                        .foregroundStyle(Theme.accent)
                        .padding(.top, 40)
                    Text("AV Remote").font(.largeTitle.bold())
                    Text("Control your Yamaha receiver over Wi-Fi. Your iPhone and the receiver need to be on the same network.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                        .multilineTextAlignment(.center)
                }

                if store.connecting {
                    ProgressView("Connecting to \(store.host)…").padding()
                }

                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(text: "Find on network")
                    Button {
                        Task { await scan() }
                    } label: {
                        HStack {
                            Image(systemName: "dot.radiowaves.left.and.right")
                            Text(scanning ? "Searching…" : "Search for receivers")
                            Spacer()
                            if scanning { ProgressView(value: progress).frame(width: 80) }
                        }
                        .font(.headline)
                        .padding()
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.black)
                    }
                    .disabled(scanning)

                    ForEach(found) { r in
                        Button {
                            Task { await store.connect(to: r.host) }
                        } label: {
                            HStack {
                                Image(systemName: "hifireceiver")
                                    .font(.title2)
                                    .foregroundStyle(Theme.accent)
                                VStack(alignment: .leading) {
                                    Text(r.name).font(.headline)
                                    Text("\(r.model) · \(r.host)").font(.caption).foregroundStyle(Theme.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Theme.secondary)
                            }
                            .card(padding: 14)
                        }
                        .buttonStyle(.plain)
                    }

                    if scannedOnce && !scanning && found.isEmpty {
                        Text("No receiver answered. Make sure the receiver's Network Standby is on (Setup › Network) and that you allowed Local Network access for this app in iPhone Settings, then try again or enter the IP address below.")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .card()

                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(text: "Enter IP address")
                    TextField("e.g. 192.168.1.50", text: $manualHost)
                        .keyboardType(.decimalPad)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    Button("Connect") {
                        Task { await store.connect(to: manualHost) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(manualHost.isEmpty || store.connecting)
                    Text("Find the address on the receiver's front panel under Setup › Network › Information, or in your router's device list.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
                .card()
            }
            .padding()
        }
        .task {
            manualHost = store.host
            if !store.host.isEmpty && !store.connected {
                await store.connect()
            }
        }
    }

    private func scan() async {
        scanning = true
        progress = 0
        found = []
        let results = await Discovery.scan { p in
            Task { @MainActor in progress = p }
        }
        found = results
        scanning = false
        scannedOnce = true
        if results.count == 1 {
            await store.connect(to: results[0].host)
        }
    }
}
