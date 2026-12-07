import SwiftUI

struct SetupView: View {
    @EnvironmentObject var store: ReceiverStore
    @State private var manualHost = ""
    @State private var scanning = false
    @State private var progress = 0.0
    @State private var found: [FoundReceiver] = []
    @State private var scannedOnce = false
    @State private var report = ScanReport()
    @State private var customRange = ""
    @State private var showAdvanced = false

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
                                    if r.legacyOnly {
                                        Text("Needs a firmware update for MusicCast control")
                                            .font(.caption2).foregroundStyle(.yellow)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Theme.secondary)
                            }
                            .card(padding: 14)
                        }
                        .buttonStyle(.plain)
                    }

                    if scannedOnce && !scanning {
                        if !report.range.isEmpty {
                            Text("Searched \(report.range)" + (report.phoneAddress.isEmpty ? "" : " (this iPhone is \(report.phoneAddress))"))
                                .font(.caption).foregroundStyle(Theme.secondary)
                        }
                        if report.noWifi {
                            Text("This iPhone isn't on Wi-Fi. Join the same Wi-Fi network as the receiver.")
                                .font(.footnote).foregroundStyle(.yellow)
                        } else if report.localNetworkBlocked {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("iPhone is blocking the search. Turn on Local Network for AV Remote, then search again.")
                                    .font(.footnote).foregroundStyle(.yellow)
                                Button("Open Settings") {
                                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                                }
                                .font(.footnote.weight(.semibold))
                            }
                        } else if found.isEmpty {
                            Text("No receiver answered. On the receiver, check Setup › Network › Information for its IP address and enter it below. If it starts with different numbers than this iPhone's address, your Wi-Fi extender is giving it a separate network: search that range under \"Search another address range\", or connect the iPhone to the extender's Wi-Fi. Also make sure Network Standby is on (Setup › Network).")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondary)
                        }
                    }

                    DisclosureGroup("Search another address range", isExpanded: $showAdvanced) {
                        HStack {
                            TextField("e.g. 192.168.0", text: $customRange)
                                .keyboardType(.decimalPad)
                                .padding(10)
                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            Button("Search") { Task { await scan(custom: customRange) } }
                                .buttonStyle(.bordered)
                                .disabled(scanning || Discovery.parsePrefix(customRange) == nil)
                        }
                        .padding(.top, 8)
                    }
                    .font(.footnote)
                    .tint(Theme.accent)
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
                    Text("To find it: on the receiver's front panel or on-screen menu, go to Setup › Network › Information (IP Address). Your router or extender app's device list shows it too.")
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

    private func scan(custom: String? = nil) async {
        scanning = true
        progress = 0
        found = []
        var result = await Discovery.scan(customPrefix: custom) { p in
            Task { @MainActor in progress = p }
        }
        // The very first search is often refused while iOS shows the
        // Local Network prompt. Give the user a moment and try once more.
        if !scannedOnce && result.found.isEmpty && !result.noWifi {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            progress = 0
            result = await Discovery.scan(customPrefix: custom) { p in
                Task { @MainActor in progress = p }
            }
        }
        report = result
        found = result.found
        scanning = false
        scannedOnce = true
        if found.count == 1 && !found[0].legacyOnly {
            await store.connect(to: found[0].host)
        }
    }
}
