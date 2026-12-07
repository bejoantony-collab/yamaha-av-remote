import Foundation
import SwiftUI

// MARK: - Models

struct NumericRange: Equatable {
    var min: Double
    var max: Double
    var step: Double
}

struct ZoneInfo: Identifiable, Equatable {
    let id: String               // "main", "zone2", ...
    var name: String
    var inputs: [String]
    var soundPrograms: [String]
    var functions: Set<String>
    var volume = NumericRange(min: 0, max: 161, step: 1)
    var tone = NumericRange(min: -12, max: 12, step: 1)
    var dialogue = NumericRange(min: 0, max: 3, step: 1)
    var subwoofer = NumericRange(min: -12, max: 12, step: 1)
    var balance = NumericRange(min: -10, max: 10, step: 1)
    var dialogueLift = NumericRange(min: 0, max: 5, step: 1)
    var equalizer = NumericRange(min: -12, max: 12, step: 1)
    var sceneCount = 4
    var decoderTypes: [String] = []
    var audioSelects: [String] = []
    var linkControls: [String] = []
    var linkDelays: [String] = []
    var linkQualities: [String] = []
    var cursorKeys: [String] = []
    var menuKeys: [String] = []

    func has(_ f: String) -> Bool { functions.contains(f) }
}

struct ZoneStatus: Equatable {
    var power = false
    var volume = 0
    var actualVolume: Double?
    var actualUnit: String?
    var mute = false
    var input = ""
    var soundProgram = ""
    var sleep = 0
    var flags: [String: Bool] = [:]
    var bass = 0
    var treble = 0
    var dialogue = 0
    var subwoofer = 0
    var dialogueLift = 0
    var balance = 0
    var eqLow = 0
    var eqMid = 0
    var eqHigh = 0
    var decoderType = ""
    var audioSelect = ""
    var linkControl = ""
    var linkDelay = ""
    var linkQuality = ""
    var maxVolume: Int?
}

/// System-wide settings from /system/getFuncStatus.
struct SystemStatus: Equatable {
    var flags: [String: Bool] = [:]
    var dimmer = 0
    var speakerPattern = 1
}

struct SystemToggle: Identifiable {
    let id: String          // func_list id and getFuncStatus key
    let command: String
    let label: String
    let detail: String
}

struct SignalInfo: Equatable {
    var format = ""
    var sampleRate = ""
}

struct InputSource: Identifiable, Equatable {
    let id: String
    var playInfoType: String     // none, tuner, netusb, cd
}

struct SoundToggle: Identifiable {
    let id: String          // func_list id + status key
    let command: String
    let label: String
    let detail: String
}

struct NowPlaying: Equatable {
    var input = ""
    var playback = "stop"
    var repeatMode = "off"
    var shuffle = "off"
    var playTime = 0
    var totalTime = 0
    var artist = ""
    var album = ""
    var track = ""
    var artURL: URL?
}

struct TunerState: Equatable {
    var band = "fm"
    var fmKHz = 0
    var amKHz = 0
    var dabService = ""
    var presetNumber = 0
    var rdsName = ""
    var rdsText = ""
}

struct Preset: Identifiable, Equatable {
    let id: Int           // 1-based number
    var title: String
    var subtitle: String
}

struct ListItem: Identifiable, Equatable {
    let id: Int           // absolute index
    var text: String
    var attribute: Int
    var canSelect: Bool { attribute & 0x2 != 0 }
    var canPlay: Bool { attribute & 0x4 != 0 }
}

struct BrowseState: Equatable {
    var input = ""
    var title = ""
    var layer = 0
    var total = 0
    var items: [ListItem] = []
}

// MARK: - Store

@MainActor
final class ReceiverStore: ObservableObject {

    // Connection
    @Published var host: String = UserDefaults.standard.string(forKey: "host") ?? ""
    @Published var connected = false
    @Published var connecting = false
    @Published var model = ""
    @Published var deviceName = ""
    @Published var errorMessage: String?

    // Capabilities
    @Published var zones: [ZoneInfo] = []
    @Published var inputs: [String: InputSource] = [:]
    @Published var names: [String: String] = [:]
    @Published var tunerBands: [String] = ["fm", "am"]
    @Published var tunerRanges: [String: NumericRange] = [:]
    @Published var tunerPresetType = "common"

    // State
    @Published var zoneID = "main"
    @Published var status: [String: ZoneStatus] = [:]
    @Published var nowPlaying = NowPlaying()
    @Published var tuner = TunerState()
    @Published var tunerPresets: [Preset] = []
    @Published var netPresets: [Preset] = []
    @Published var browse = BrowseState()
    @Published var partyMode = false
    @Published var systemFuncs: Set<String> = []
    @Published var system = SystemStatus()
    @Published var dimmerRange = NumericRange(min: -1, max: 4, step: 1)
    @Published var speakerPatternCount = 0
    @Published var signal = SignalInfo()
    @Published var recent: [Preset] = []
    @Published var tunerFuncs: Set<String> = []

    /// true when the receiver only speaks the older YNC XML API (no MusicCast).
    @Published var legacy = false
    /// YNC source tag for each input that has playback info (e.g. "NET RADIO" → "NET_RADIO").
    var legacySources: [String: String] = [:]

    /// While the user drags a slider we stop overwriting it from polls.
    var isInteracting = false

    private var pollTask: Task<Void, Never>?
    var lastVolumeSend = Date.distantPast

    var yxc: YXCClient { YXCClient(host: host) }
    var ync: YNCClient { YNCClient(host: host) }

    var zone: ZoneInfo? { zones.first { $0.id == zoneID } }
    var current: ZoneStatus { status[zoneID] ?? ZoneStatus() }
    var currentInputType: String { inputs[current.input]?.playInfoType ?? "none" }

    static let toggles: [SoundToggle] = [
        .init(id: "pure_direct", command: "setPureDirect", label: "Pure Direct", detail: "Bypasses all processing for the cleanest signal path"),
        .init(id: "direct", command: "setDirect", label: "Direct", detail: "Skips DSP and tone controls"),
        .init(id: "enhancer", command: "setEnhancer", label: "Compressed Music Enhancer", detail: "Restores detail lost in compressed audio"),
        .init(id: "surround_3d", command: "set3dSurround", label: "Cinema DSP 3D", detail: "Adds height to sound programs"),
        .init(id: "extra_bass", command: "setExtraBass", label: "Extra Bass", detail: "Fuller low end from smaller speakers"),
        .init(id: "adaptive_drc", command: "setAdaptiveDrc", label: "Adaptive DRC", detail: "Evens out loud and quiet passages"),
        .init(id: "clear_voice", command: "setClearVoice", label: "Clear Voice", detail: "Makes dialogue easier to hear"),
        .init(id: "bass_extension", command: "setBassExtension", label: "Bass Extension", detail: "Deeper bass from the front speakers"),
        .init(id: "surround_ai", command: "setSurroundAi", label: "Surround:AI", detail: "Automatically optimizes the sound field (RX-A80 series and later)"),
    ]

    static let systemToggles: [SystemToggle] = [
        .init(id: "hdmi_out_1", command: "setHdmiOut1", label: "HDMI OUT 1", detail: "Send video to the first HDMI output"),
        .init(id: "hdmi_out_2", command: "setHdmiOut2", label: "HDMI OUT 2", detail: "Send video to the second HDMI output"),
        .init(id: "hdmi_out_3", command: "setHdmiOut3", label: "HDMI OUT 3", detail: "Send video to the third HDMI output"),
        .init(id: "speaker_a", command: "setSpeakerA", label: "Speakers A", detail: ""),
        .init(id: "speaker_b", command: "setSpeakerB", label: "Speakers B", detail: ""),
        .init(id: "zone_b_volume_sync", command: "setZoneBVolumeSync", label: "Zone B follows main volume", detail: ""),
        .init(id: "auto_power_standby", command: "setAutoPowerStandby", label: "Auto Power Standby", detail: "Turns off after a long time without use"),
        .init(id: "ir_sensor", command: "setIrSensor", label: "Front panel IR sensor", detail: "Lets the hardware remote work"),
    ]

    static let remoteMenuLabels: [String: (label: String, icon: String)] = [
        "on_screen": ("On Screen", "rectangle.on.rectangle"),
        "top_menu": ("Top Menu", "list.bullet.rectangle"),
        "menu": ("Menu", "line.3.horizontal"),
        "option": ("Option", "slider.horizontal.3"),
        "display": ("Display", "info.circle"),
        "help": ("Help", "questionmark.circle"),
        "home": ("Home", "house"),
        "mode": ("Mode", "switch.2"),
    ]

    // MARK: Names

    func name(_ id: String) -> String {
        if let n = names[id], !n.isEmpty { return n }
        return Self.prettify(id)
    }

    nonisolated static func prettify(_ id: String) -> String {
        let known: [String: String] = [
            "hdmi1": "HDMI 1", "hdmi2": "HDMI 2", "hdmi3": "HDMI 3", "hdmi4": "HDMI 4",
            "hdmi5": "HDMI 5", "hdmi6": "HDMI 6", "hdmi7": "HDMI 7", "hdmi8": "HDMI 8",
            "av1": "AV 1", "av2": "AV 2", "av3": "AV 3", "av4": "AV 4", "av5": "AV 5", "av6": "AV 6", "av7": "AV 7",
            "audio1": "Audio 1", "audio2": "Audio 2", "audio3": "Audio 3", "audio4": "Audio 4",
            "v_aux": "V-AUX", "aux": "AUX", "phono": "Phono", "tuner": "Tuner", "usb": "USB",
            "net_radio": "Net Radio", "server": "Media Server", "bluetooth": "Bluetooth",
            "airplay": "AirPlay", "spotify": "Spotify", "pandora": "Pandora", "napster": "Napster",
            "siriusxm": "SiriusXM", "juke": "JUKE", "deezer": "Deezer", "tidal": "TIDAL",
            "qobuz": "Qobuz", "mc_link": "MusicCast Link", "main_sync": "Main Zone Sync",
            "multi_ch": "Multi Ch", "optical": "Optical", "coaxial": "Coaxial",
            "main": "Main Zone", "zone2": "Zone 2", "zone3": "Zone 3", "zone4": "Zone 4",
            "straight": "Straight", "surr_decoder": "Surround Decoder", "2ch_stereo": "2ch Stereo",
            "7ch_stereo": "7ch Stereo", "9ch_stereo": "9ch Stereo", "11ch_stereo": "11ch Stereo",
            "all_ch_stereo": "All-Ch Stereo",
        ]
        if let k = known[id] { return k }
        return id.split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    func inputIcon(_ rawID: String) -> String {
        let id = rawID.lowercased().replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "net_radio", with: "net_radio")
        switch id {
        case let s where s.hasPrefix("hdmi"): return "tv"
        case let s where s.hasPrefix("av"): return "rectangle.connected.to.line.below"
        case let s where s.hasPrefix("audio"): return "cable.connector"
        case "optical", "coaxial": return "cable.connector"
        case "tuner": return "dot.radiowaves.left.and.right"
        case "net_radio": return "radio"
        case "usb": return "externaldrive"
        case "server": return "server.rack"
        case "bluetooth": return "wave.3.right"
        case "airplay": return "airplayaudio"
        case "phono": return "opticaldisc"
        case "v_aux", "aux": return "cable.connector.horizontal"
        case "mc_link": return "link"
        case "main_sync": return "arrow.triangle.2.circlepath"
        default: return "music.note"
        }
    }

    // MARK: Connection

    func connect(to newHost: String? = nil) async {
        if let newHost { host = newHost.trimmingCharacters(in: .whitespaces) }
        guard !host.isEmpty else { return }
        connecting = true
        defer { connecting = false }
        do {
            legacy = false
            legacySources = [:]
            do {
                let info = try await yxc.deviceInfo()
                model = info.string("model_name") ?? "Yamaha"
                let features = try await yxc.features()
                parseFeatures(features)
                if let text = try? await yxc.nameText() { parseNames(text) }
                if let net = try? await yxc.get("system/getNetworkStatus"), let n = net.string("network_name") {
                    deviceName = n
                } else {
                    deviceName = model
                }
            } catch let yxcError {
                // No MusicCast (YXC) API: fall back to the older XML API.
                do { try await legacyConnect() } catch { throw yxcError }
            }
            UserDefaults.standard.set(host, forKey: "host")
            connected = true
            if zone == nil { zoneID = zones.first?.id ?? "main" }
            await refreshAll()
            startPolling()
        } catch {
            connected = false
            if (error as NSError).code == NSURLErrorNotConnectedToInternet {
                errorMessage = "iPhone blocked the connection. Turn on Settings › Privacy & Security › Local Network › AV Remote, then try again."
            } else if (error as NSError).code == NSURLErrorTimedOut || (error as NSError).code == NSURLErrorCannotConnectToHost {
                errorMessage = "Nothing answered at \(host). Check the address, that the receiver is plugged into the network, and that Network Standby is on."
            } else {
                errorMessage = "Couldn't reach \(host). \(error.localizedDescription)"
            }
        }
    }

    func disconnect() {
        pollTask?.cancel()
        connected = false
    }

    private func parseFeatures(_ f: JSON) {
        var parsedInputs: [String: InputSource] = [:]
        if let system = f.object("system") {
            for i in system.objects("input_list") {
                guard let id = i.string("id") else { continue }
                parsedInputs[id] = InputSource(id: id, playInfoType: i.string("play_info_type") ?? "none")
            }
        }
        inputs = parsedInputs
        if let system = f.object("system") {
            systemFuncs = Set(system.strings("func_list"))
            for r in system.objects("range_step") where r.string("id") == "dimmer" {
                dimmerRange = NumericRange(min: r.double("min") ?? -1, max: r.double("max") ?? 4, step: r.double("step") ?? 1)
            }
            speakerPatternCount = system.int("speaker_pattern_num") ?? 0
        }

        zones = f.objects("zone").compactMap { (z: JSON) -> ZoneInfo? in
            guard let id = z.string("id") else { return nil }
            var info = ZoneInfo(id: id,
                                name: Self.prettify(id),
                                inputs: z.strings("input_list"),
                                soundPrograms: z.strings("sound_program_list"),
                                functions: Set(z.strings("func_list")))
            for r in z.objects("range_step") {
                guard let rid = r.string("id"), let mn = r.double("min"), let mx = r.double("max") else { continue }
                let range = NumericRange(min: mn, max: mx, step: r.double("step") ?? 1)
                switch rid {
                case "volume": info.volume = range
                case "tone_control": info.tone = range
                case "dialogue_level": info.dialogue = range
                case "subwoofer_volume": info.subwoofer = range
                case "balance": info.balance = range
                case "dialogue_lift": info.dialogueLift = range
                case "equalizer": info.equalizer = range
                default: break
                }
            }
            info.decoderTypes = z.strings("surr_decoder_type_list").filter { $0 != "toggle" }
            info.audioSelects = z.strings("audio_select_list").filter { $0 != "unavailable" }
            info.linkControls = z.strings("link_control_list")
            info.linkDelays = z.strings("link_audio_delay_list")
            info.linkQualities = z.strings("link_audio_quality_list")
            info.cursorKeys = z.strings("cursor_list")
            info.menuKeys = z.strings("menu_list")
            if let n = z.int("scene_num"), n > 0 { info.sceneCount = n }
            else if !info.has("scene") && id != "main" { info.sceneCount = 0 }
            return info
        }

        if let t = f.object("tuner") {
            let funcs = t.strings("func_list")
            tunerFuncs = Set(funcs)
            let bands = ["fm", "am", "dab"].filter { funcs.contains($0) }
            if !bands.isEmpty { tunerBands = bands }
            var ranges: [String: NumericRange] = [:]
            for r in t.objects("range_step") {
                if let id = r.string("id"), let mn = r.double("min"), let mx = r.double("max") {
                    ranges[id] = NumericRange(min: mn, max: mx, step: r.double("step") ?? 1)
                }
            }
            tunerRanges = ranges
            tunerPresetType = t.object("preset")?.string("type") ?? "common"
        }
    }

    private func parseNames(_ j: JSON) {
        var map: [String: String] = [:]
        for key in ["zone_list", "input_list", "sound_program_list"] {
            for item in j.objects(key) {
                if let id = item.string("id"), let text = item.string("text") { map[id] = text }
            }
        }
        names = map
        for i in zones.indices {
            if let n = map[zones[i].id], !n.isEmpty { zones[i].name = n }
        }
    }

    // MARK: Polling

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard let self, self.connected else { continue }
                await self.refreshLive()
            }
        }
    }

    func stopPolling() { pollTask?.cancel() }

    func refreshAll() async {
        for z in zones { await refreshStatus(z.id) }
        await refreshPlayback()
        await loadPresets()
        await refreshSystem()
    }

    func refreshSystem() async {
        if legacy { await legacyRefreshSystem(); return }
        if let j = try? await yxc.funcStatus() {
            var st = SystemStatus()
            for key in Self.systemToggles.map(\.id) + ["party_mode"] {
                if let b = j.bool(key) { st.flags[key] = b }
            }
            st.dimmer = j.int("dimmer") ?? 0
            st.speakerPattern = j.int("speaker_pattern") ?? 1
            system = st
            if let p = st.flags["party_mode"] { partyMode = p; return }
        }
        if let on = try? await ync.partyModeIsOn() { partyMode = on }
    }

    func refreshLive() async {
        if !isInteracting { await refreshStatus(zoneID) }
        await refreshPlayback()
        if zone?.has("signal_info") == true, let j = try? await yxc.signalInfo(zone: zoneID) {
            let a = j.object("audio")
            let sig = SignalInfo(format: a?.string("format") ?? "", sampleRate: a?.string("fs") ?? "")
            if sig != signal { signal = sig }
        }
    }

    func refreshStatus(_ id: String) async {
        if legacy { await legacyRefreshStatus(id); return }
        guard let s = try? await yxc.status(zone: id) else { return }
        var st = status[id] ?? ZoneStatus()
        st.power = s.string("power") == "on"
        st.volume = s.int("volume") ?? st.volume
        if let av = s.object("actual_volume") {
            st.actualVolume = av.double("value")
            st.actualUnit = av.string("unit")
        }
        st.mute = s.bool("mute") ?? false
        st.input = s.string("input") ?? st.input
        st.soundProgram = s.string("sound_program") ?? st.soundProgram
        st.sleep = s.int("sleep") ?? 0
        for t in Self.toggles { if let b = s.bool(t.id) { st.flags[t.id] = b } }
        if let tone = s.object("tone_control") {
            st.bass = tone.int("bass") ?? st.bass
            st.treble = tone.int("treble") ?? st.treble
        }
        st.dialogue = s.int("dialogue_level") ?? st.dialogue
        st.subwoofer = s.int("subwoofer_volume") ?? st.subwoofer
        st.dialogueLift = s.int("dialogue_lift") ?? st.dialogueLift
        st.balance = s.int("balance") ?? st.balance
        if let eq = s.object("equalizer") {
            st.eqLow = eq.int("low") ?? st.eqLow
            st.eqMid = eq.int("mid") ?? st.eqMid
            st.eqHigh = eq.int("high") ?? st.eqHigh
        }
        st.decoderType = s.string("surr_decoder_type") ?? st.decoderType
        st.audioSelect = s.string("audio_select") ?? st.audioSelect
        st.linkControl = s.string("link_control") ?? st.linkControl
        st.linkDelay = s.string("link_audio_delay") ?? st.linkDelay
        st.linkQuality = s.string("link_audio_quality") ?? st.linkQuality
        st.maxVolume = s.int("max_volume")
        if status[id] != st { status[id] = st }
    }

    func refreshPlayback() async {
        if legacy {
            switch currentInputType {
            case "tuner": await legacyRefreshTuner()
            case "netusb": await legacyRefreshNet()
            default: break
            }
            return
        }
        switch currentInputType {
        case "tuner":
            guard let t = try? await yxc.tunerPlayInfo() else { return }
            var ts = TunerState()
            ts.band = t.string("band") ?? "fm"
            ts.fmKHz = t.object("fm")?.int("freq") ?? 0
            ts.amKHz = t.object("am")?.int("freq") ?? 0
            ts.presetNumber = t.object(ts.band)?.int("preset") ?? 0
            ts.rdsName = t.object("rds")?.string("program_service") ?? ""
            ts.rdsText = t.object("rds")?.string("radio_text_a") ?? t.object("rds")?.string("radio_text") ?? ""
            ts.dabService = t.object("dab")?.string("service_label") ?? ""
            if tuner != ts { tuner = ts }
        case "netusb":
            guard let p = try? await yxc.netPlayInfo() else { return }
            var np = NowPlaying()
            np.input = p.string("input") ?? ""
            np.playback = p.string("playback") ?? "stop"
            np.repeatMode = p.string("repeat") ?? "off"
            np.shuffle = p.string("shuffle") ?? "off"
            np.playTime = p.int("play_time") ?? 0
            np.totalTime = p.int("total_time") ?? 0
            np.artist = p.string("artist") ?? ""
            np.album = p.string("album") ?? ""
            np.track = p.string("track") ?? ""
            np.artURL = yxc.absoluteURL(p.string("albumart_url"))
            if nowPlaying != np { nowPlaying = np }
        default:
            break
        }
    }

    func loadPresets() async {
        if legacy { await legacyLoadTunerPresets(); return }
        if let j = try? await yxc.tunerPresets(band: tunerPresetType == "common" ? "common" : tuner.band) {
            tunerPresets = j.objects("preset_info").enumerated().compactMap { (idx: Int, p: JSON) -> Preset? in
                let band = p.string("band") ?? tuner.band
                let num = p.int("number") ?? 0
                guard num > 0 else { return nil }
                return Preset(id: idx + 1, title: Self.formatFrequency(band: band, value: num), subtitle: band.uppercased())
            }
        }
        if let j = try? await yxc.netPresets() {
            netPresets = j.objects("preset_info").enumerated().compactMap { (idx: Int, p: JSON) -> Preset? in
                let text = p.string("text") ?? ""
                guard !text.isEmpty else { return nil }
                return Preset(id: idx + 1, title: text, subtitle: name(p.string("input") ?? ""))
            }
        }
        if let j = try? await yxc.netRecent() {
            recent = j.objects("recent_info").enumerated().compactMap { (idx: Int, p: JSON) -> Preset? in
                let text = p.string("text") ?? ""
                guard !text.isEmpty else { return nil }
                return Preset(id: idx + 1, title: text, subtitle: name(p.string("input") ?? ""))
            }
        }
    }

    static func formatFrequency(band: String, value: Int) -> String {
        switch band {
        case "fm": return String(format: "%.2f MHz", Double(value) / 1000)
        case "am": return "\(value) kHz"
        default: return "\(value)"
        }
    }

    // MARK: Actions

    /// Runs a receiver command, shows any error, then refreshes state.
    func run(_ action: @escaping () async throws -> Void, refresh: Bool = true) {
        Task {
            do {
                try await action()
                if refresh {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    await refreshStatus(zoneID)
                    await refreshPlayback()
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func mutate(_ change: (inout ZoneStatus) -> Void) {
        var s = current
        change(&s)
        status[zoneID] = s
    }

    func togglePower() {
        let z = zoneID, on = !current.power
        mutate { $0.power = on }
        if legacy { legacyPower(on); return }
        run { try await self.yxc.setPower(zone: z, on ? "on" : "standby") }
    }

    func allZonesOff() {
        if legacy { legacyAllOff(); return }
        let ids = zones.map(\.id)
        run {
            for id in ids { try await self.yxc.setPower(zone: id, "standby") }
            for id in ids { await self.refreshStatus(id) }
        }
    }

    func stepVolume(up: Bool) {
        if legacy {
            let v = min(max(current.volume + (up ? 1 : -1), 0), Int(zone?.volume.max ?? 194))
            mutate { $0.volume = v; $0.actualVolume = nil }
            legacySetVolume(index: v, refresh: true)
            return
        }
        let z = zoneID
        run { try await self.yxc.stepVolume(zone: z, up: up) }
    }

    /// Called continuously while dragging; throttled to ~8 requests/second.
    func setVolume(_ value: Int, final: Bool = false) {
        mutate { $0.volume = value; $0.actualVolume = nil }
        let now = Date()
        guard final || now.timeIntervalSince(lastVolumeSend) > 0.12 else { return }
        lastVolumeSend = now
        if legacy { legacySetVolume(index: value, refresh: final); return }
        let z = zoneID
        run({ try await self.yxc.setVolume(zone: z, value) }, refresh: final)
    }

    func toggleMute() {
        let z = zoneID, m = !current.mute
        mutate { $0.mute = m }
        if legacy { legacyMute(m); return }
        run { try await self.yxc.setMute(zone: z, m) }
    }

    func selectInput(_ id: String) {
        let z = zoneID
        mutate { $0.input = id }
        if legacy {
            legacyInput(id)
            Task { try? await Task.sleep(nanoseconds: 800_000_000); await self.loadPresets(); await self.refreshPlayback() }
            return
        }
        run {
            try await self.yxc.setInput(zone: z, id)
            await self.loadPresets()
        }
    }

    func selectSoundProgram(_ id: String) {
        let z = zoneID
        mutate { $0.soundProgram = id }
        if legacy { legacyProgram(id); return }
        run { try await self.yxc.setSoundProgram(zone: z, id) }
    }

    func setFlag(_ toggle: SoundToggle, _ on: Bool) {
        let z = zoneID
        mutate { $0.flags[toggle.id] = on }
        if legacy { legacyFlag(toggle.id, on); return }
        run { try await self.yxc.setFlag(zone: z, toggle.command, on) }
    }

    func setTone(bass: Int, treble: Int) {
        let z = zoneID
        mutate { $0.bass = bass; $0.treble = treble }
        if legacy { legacyTone(bass: bass, treble: treble); return }
        run { try await self.yxc.setToneControl(zone: z, bass: bass, treble: treble) }
    }

    func setDialogue(_ v: Int) {
        let z = zoneID
        mutate { $0.dialogue = v }
        if legacy { legacyDialogue(level: v); return }
        run { try await self.yxc.setDialogueLevel(zone: z, v) }
    }

    func setSubwoofer(_ v: Int) {
        let z = zoneID
        mutate { $0.subwoofer = v }
        run { try await self.yxc.setSubwooferVolume(zone: z, v) }
    }

    func setSleep(_ minutes: Int) {
        let z = zoneID
        mutate { $0.sleep = minutes }
        if legacy { legacySleep(minutes); return }
        run { try await self.yxc.setSleep(zone: z, minutes: minutes) }
    }

    func recallScene(_ n: Int) {
        let z = zoneID
        run {
            do { try await self.yxc.recallScene(zone: z, n) }
            catch { try await self.ync.scene(n, zone: z) }   // older firmware path
        }
    }

    func setPartyMode(_ on: Bool) {
        partyMode = on
        let viaYXC = systemFuncs.contains("party_mode")
        run({
            if viaYXC { try await self.yxc.systemSet("setPartyMode", "enable", on ? "true" : "false") }
            else { try await self.ync.partyMode(on) }
        }, refresh: false)
    }

    // MARK: Audio settings

    private func zoneSet(_ command: String, _ key: String, _ value: String, _ change: (inout ZoneStatus) -> Void) {
        let z = zoneID
        mutate(change)
        run { try await self.yxc.zoneSet(z, command, key, value) }
    }

    func setDecoderType(_ v: String) { zoneSet("setSurroundDecoderType", "type", v) { $0.decoderType = v } }
    func setAudioSelect(_ v: String) { zoneSet("setAudioSelect", "type", v) { $0.audioSelect = v } }
    func setLinkControl(_ v: String) { zoneSet("setLinkControl", "control", v) { $0.linkControl = v } }
    func setLinkDelay(_ v: String) { zoneSet("setLinkAudioDelay", "delay", v) { $0.linkDelay = v } }
    func setLinkQuality(_ v: String) { zoneSet("setLinkAudioQuality", "mode", v) { $0.linkQuality = v } }
    func setBalance(_ v: Int) { zoneSet("setBalance", "value", String(v)) { $0.balance = v } }
    func setDialogueLift(_ v: Int) {
        if legacy { mutate { $0.dialogueLift = v }; legacyDialogue(lift: v); return }
        zoneSet("setDialogueLift", "value", String(v)) { $0.dialogueLift = v } }
    func setEqualizer(low: Int, mid: Int, high: Int) {
        let z = zoneID
        mutate { $0.eqLow = low; $0.eqMid = mid; $0.eqHigh = high }
        run { try await self.yxc.setEqualizer(zone: z, low: low, mid: mid, high: high) }
    }

    // MARK: System settings

    func setSystemFlag(_ t: SystemToggle, _ on: Bool) {
        system.flags[t.id] = on
        if legacy { legacyHdmiOut(t.id, on); return }
        run({
            try await self.yxc.systemSet(t.command, "enable", on ? "true" : "false")
            await self.refreshSystem()
        }, refresh: false)
    }

    func setDimmer(_ v: Int) {
        system.dimmer = v
        run({ try await self.yxc.systemSet("setDimmer", "value", String(v)) }, refresh: false)
    }

    func setSpeakerPattern(_ n: Int) {
        system.speakerPattern = n
        run({ try await self.yxc.systemSet("setSpeakerPattern", "num", String(n)) }, refresh: false)
    }

    // MARK: Menu / cursor
    // Uses YXC controlCursor/controlMenu where the receiver offers it, else the YNC XML commands.

    func cursor(_ key: YNCClient.CursorKey) {
        let z = zoneID
        let yxcKey: String? = {
            switch key {
            case .up: return "up"
            case .down: return "down"
            case .left: return "left"
            case .right: return "right"
            case .select: return "select"
            case .back: return "return"
            case .home: return nil
            }
        }()
        if key == .home, zone?.menuKeys.contains("home") == true {
            run({ try await self.yxc.controlMenu(zone: z, "home") }, refresh: false)
        } else if let k = yxcKey, zone?.cursorKeys.contains(k) == true {
            run({ try await self.yxc.controlCursor(zone: z, k) }, refresh: false)
        } else {
            run({ try await self.ync.cursor(key, zone: z) }, refresh: false)
        }
    }

    /// Menu keys by YXC id: on_screen, top_menu, menu, option, display, help, home, mode, red, green, yellow, blue.
    func menu(_ key: String) {
        let z = zoneID
        if zone?.menuKeys.contains(key) == true {
            run({ try await self.yxc.controlMenu(zone: z, key) }, refresh: false)
            return
        }
        let fallbackMap: [String: YNCClient.MenuKey] = ["on_screen": .onScreen, "option": .option, "display": .display]
        let fallback = fallbackMap[key]
        if let m = fallback {
            run({ try await self.ync.menu(m, zone: z) }, refresh: false)
        } else if key == "home" {
            run({ try await self.ync.cursor(.home, zone: z) }, refresh: false)
        } else {
            errorMessage = "Your receiver doesn't offer that key over the network."
        }
    }

    /// Menu keys to show: what the receiver lists, or the YNC basics.
    var menuKeys: [String] {
        let listed = zone?.menuKeys ?? []
        return listed.isEmpty ? ["on_screen", "option", "display"] : listed
    }

    // Tuner
    func tunerBand(_ band: String) { if legacy { legacyTunerBand(band); return }; run { try await self.yxc.tunerSetBand(band) } }
    func tunerTune(_ dir: String) { if legacy { legacyTunerTune(dir); return }; let b = tuner.band; run { try await self.yxc.tunerTune(band: b, dir) } }
    func tunerFrequency(_ khz: Int) { if legacy { legacyTunerFrequency(khz); return }; let b = tuner.band; run { try await self.yxc.tunerSetFrequency(band: b, khz: khz) } }
    func tunerRecall(_ n: Int) {
        if legacy { legacyTunerPreset(n); return }
        let z = zoneID, band = tunerPresetType == "common" ? "common" : tuner.band
        run { try await self.yxc.tunerRecallPreset(zone: z, band: band, n) }
    }
    func tunerStore(_ n: Int) { run { try await self.yxc.tunerStorePreset(n); await self.loadPresets() } }
    func tunerAutoPreset() { run { try await self.yxc.tunerStartAutoPreset() } }
    func tunerSwitchPreset(next: Bool) { if legacy { legacyTunerStepPreset(next: next); return }; run { try await self.yxc.tunerSwitchPreset(next: next) } }

    // Net / USB
    func playback(_ action: String) { if legacy { legacyPlayback(action); return }; run { try await self.yxc.netPlayback(action) } }
    func toggleRepeat() { if legacy { legacyToggleRepeat(); return }; run { try await self.yxc.netToggleRepeat() } }
    func toggleShuffle() { if legacy { legacyToggleShuffle(); return }; run { try await self.yxc.netToggleShuffle() } }
    func netRecall(_ n: Int) { let z = zoneID; run { try await self.yxc.netRecallPreset(zone: z, n) } }
    func netRecallRecent(_ n: Int) { let z = zoneID; run { try await self.yxc.netRecallRecent(zone: z, n) } }
    func netStore(_ n: Int) { run { try await self.yxc.netStorePreset(n); await self.loadPresets() } }

    // Browsing
    func loadList(index: Int = 0) async {
        if legacy { await legacyLoadList(index: index); return }
        let input = current.input
        do {
            let j = try await yxc.netListInfo(input: input, index: index, size: 8)
            var b = (browse.input == input && index > 0) ? browse : BrowseState()
            b.input = input
            b.title = j.string("menu_name") ?? name(input)
            b.layer = j.int("menu_layer") ?? 0
            b.total = j.int("max_line") ?? 0
            let start = j.int("index") ?? index
            let newItems = j.objects("list_info").enumerated().map { off, item in
                ListItem(id: start + off, text: item.string("text") ?? "", attribute: item.int("attribute") ?? 0)
            }
            if index == 0 { b.items = newItems } else {
                b.items.append(contentsOf: newItems.filter { n in !b.items.contains { $0.id == n.id } })
            }
            browse = b
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func openListItem(_ item: ListItem) async {
        if legacy { await legacyOpenListItem(item); return }
        let z = zoneID
        do {
            if item.canSelect {
                try await yxc.netListControl(type: "select", index: item.id, zone: z)
                try? await Task.sleep(nanoseconds: 300_000_000)
                await loadList()
            } else {
                try await yxc.netListControl(type: "play", index: item.id, zone: z)
                await refreshPlayback()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func listBack() async {
        if legacy { await legacyListBack(); return }
        let z = zoneID
        do {
            try await yxc.netListControl(type: "return", zone: z)
            try? await Task.sleep(nanoseconds: 300_000_000)
            await loadList()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Display helpers

    var volumeText: String {
        let s = current
        if let v = s.actualVolume {
            if s.actualUnit == "dB" { return String(format: "%.1f dB", v) }
            return String(format: "%g", v)
        }
        // RX-A series: 0...161 maps to -80.5 ... +16.5 dB in 0.5 dB steps.
        if legacy || zone?.volume.max == 161 {
            return String(format: "%.1f dB", -80.5 + Double(s.volume) * 0.5)
        }
        return "\(s.volume)"
    }
}
