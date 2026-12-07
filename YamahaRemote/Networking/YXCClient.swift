import Foundation

/// Errors raised while talking to the receiver.
enum ReceiverError: LocalizedError {
    case badURL
    case http(Int)
    case notYamaha
    case responseCode(Int)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .badURL: return "The receiver address is not valid."
        case .http(let code): return "The receiver answered with HTTP \(code)."
        case .notYamaha: return "No Yamaha receiver answered at that address."
        case .responseCode(let code): return YXCClient.describe(responseCode: code)
        case .invalidResponse: return "The receiver sent a reply the app could not read."
        }
    }
}

/// A small dictionary wrapper so we can read the receiver's JSON without
/// a rigid Codable model (field sets differ between models and firmware).
struct JSON {
    let raw: [String: Any]

    init(_ raw: [String: Any]) { self.raw = raw }

    subscript(key: String) -> Any? { raw[key] }

    func string(_ key: String) -> String? { raw[key] as? String }
    func int(_ key: String) -> Int? {
        if let i = raw[key] as? Int { return i }
        if let d = raw[key] as? Double { return Int(d) }
        if let s = raw[key] as? String { return Int(s) }
        return nil
    }
    func double(_ key: String) -> Double? {
        if let d = raw[key] as? Double { return d }
        if let i = raw[key] as? Int { return Double(i) }
        return nil
    }
    func bool(_ key: String) -> Bool? { raw[key] as? Bool }
    func object(_ key: String) -> JSON? { (raw[key] as? [String: Any]).map(JSON.init) }
    func objects(_ key: String) -> [JSON] { (raw[key] as? [[String: Any]] ?? []).map(JSON.init) }
    func strings(_ key: String) -> [String] { raw[key] as? [String] ?? [] }
}

/// Client for Yamaha Extended Control (YXC, the "MusicCast" HTTP/JSON API).
/// The RX-A3040 speaks this after its MusicCast firmware update (1.9x).
struct YXCClient {
    let host: String
    var session: URLSession = .shared

    private var base: String { "http://\(host)/YamahaExtendedControl/v1" }

    /// Performs a GET on `path` (e.g. "main/setVolume") with query items.
    @discardableResult
    func get(_ path: String, _ query: [String: String] = [:], timeout: TimeInterval = 4) async throws -> JSON {
        guard var comps = URLComponents(string: "\(base)/\(path)") else { throw ReceiverError.badURL }
        if !query.isEmpty {
            comps.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = comps.url else { throw ReceiverError.badURL }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue("AVRemote", forHTTPHeaderField: "X-AppName")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw ReceiverError.http(http.statusCode)
        }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ReceiverError.invalidResponse
        }
        let json = JSON(obj)
        let code = json.int("response_code") ?? 0
        if code != 0 { throw ReceiverError.responseCode(code) }
        return json
    }

    static func describe(responseCode code: Int) -> String {
        switch code {
        case 1: return "The receiver is still starting up."
        case 2: return "The receiver is busy or that zone is off."
        case 3: return "The receiver did not accept that request."
        case 4: return "The receiver rejected that value."
        case 5: return "That isn't available right now."
        case 6: return "The receiver is busy. Try again."
        case 100...199: return "The streaming service reported an error (\(code))."
        default: return "The receiver reported error \(code)."
        }
    }

    // MARK: System

    func deviceInfo() async throws -> JSON { try await get("system/getDeviceInfo") }
    func features() async throws -> JSON { try await get("system/getFeatures") }
    func nameText() async throws -> JSON { try await get("system/getNameText") }

    // MARK: Zone

    func status(zone: String) async throws -> JSON { try await get("\(zone)/getStatus") }
    func setPower(zone: String, _ value: String) async throws { try await get("\(zone)/setPower", ["power": value]) }
    func setVolume(zone: String, _ value: Int) async throws { try await get("\(zone)/setVolume", ["volume": String(value)]) }
    func stepVolume(zone: String, up: Bool, step: Int = 1) async throws {
        try await get("\(zone)/setVolume", ["volume": up ? "up" : "down", "step": String(step)])
    }
    func setMute(zone: String, _ on: Bool) async throws { try await get("\(zone)/setMute", ["enable": on ? "true" : "false"]) }
    func setInput(zone: String, _ input: String) async throws { try await get("\(zone)/setInput", ["input": input]) }
    func setSoundProgram(zone: String, _ program: String) async throws { try await get("\(zone)/setSoundProgram", ["program": program]) }
    func setSleep(zone: String, minutes: Int) async throws { try await get("\(zone)/setSleep", ["sleep": String(minutes)]) }
    func setFlag(zone: String, _ command: String, _ on: Bool) async throws {
        try await get("\(zone)/\(command)", ["enable": on ? "true" : "false"])
    }
    func setToneControl(zone: String, bass: Int, treble: Int) async throws {
        try await get("\(zone)/setToneControl", ["mode": "manual", "bass": String(bass), "treble": String(treble)])
    }
    func setDialogueLevel(zone: String, _ value: Int) async throws { try await get("\(zone)/setDialogueLevel", ["value": String(value)]) }
    func setSubwooferVolume(zone: String, _ value: Int) async throws { try await get("\(zone)/setSubwooferVolume", ["volume": String(value)]) }
    func recallScene(zone: String, _ number: Int) async throws { try await get("\(zone)/recallScene", ["num": String(number)]) }

    /// Generic zone setter, e.g. zoneSet("main", "setBalance", "value", "3").
    func zoneSet(_ zone: String, _ command: String, _ key: String, _ value: String) async throws {
        try await get("\(zone)/\(command)", [key: value])
    }
    func setEqualizer(zone: String, low: Int, mid: Int, high: Int) async throws {
        try await get("\(zone)/setEqualizer", ["mode": "manual", "low": String(low), "mid": String(mid), "high": String(high)])
    }
    func signalInfo(zone: String) async throws -> JSON { try await get("\(zone)/getSignalInfo") }
    func controlCursor(zone: String, _ key: String) async throws { try await get("\(zone)/controlCursor", ["cursor": key]) }
    func controlMenu(zone: String, _ key: String) async throws { try await get("\(zone)/controlMenu", ["menu": key]) }

    // MARK: System settings

    func funcStatus() async throws -> JSON { try await get("system/getFuncStatus") }
    /// Generic system setter, e.g. systemSet("setHdmiOut1", "enable", "true").
    func systemSet(_ command: String, _ key: String, _ value: String) async throws {
        try await get("system/\(command)", [key: value])
    }

    // MARK: Tuner

    func tunerPlayInfo() async throws -> JSON { try await get("tuner/getPlayInfo") }
    func tunerPresets(band: String = "common") async throws -> JSON { try await get("tuner/getPresetInfo", ["band": band]) }
    func tunerSetBand(_ band: String) async throws { try await get("tuner/setBand", ["band": band]) }
    func tunerTune(band: String, _ tuning: String) async throws { try await get("tuner/setFreq", ["band": band, "tuning": tuning]) }
    func tunerSetFrequency(band: String, khz: Int) async throws {
        try await get("tuner/setFreq", ["band": band, "tuning": "direct", "num": String(khz)])
    }
    func tunerRecallPreset(zone: String, band: String = "common", _ number: Int) async throws {
        try await get("tuner/recallPreset", ["zone": zone, "band": band, "num": String(number)])
    }
    func tunerStorePreset(_ number: Int) async throws { try await get("tuner/storePreset", ["num": String(number)]) }
    func tunerSwitchPreset(next: Bool) async throws { try await get("tuner/switchPreset", ["dir": next ? "next" : "previous"]) }

    func tunerStartAutoPreset() async throws { try await get("tuner/startAutoPreset", ["band": "fm"]) }

    // MARK: Network / USB

    func netRecent() async throws -> JSON { try await get("netusb/getRecentInfo") }
    func netRecallRecent(zone: String, _ number: Int) async throws {
        try await get("netusb/recallRecentItem", ["zone": zone, "num": String(number)])
    }

    func netPlayInfo() async throws -> JSON { try await get("netusb/getPlayInfo") }
    func netPlayback(_ action: String) async throws { try await get("netusb/setPlayback", ["playback": action]) }
    func netToggleRepeat() async throws { try await get("netusb/toggleRepeat") }
    func netToggleShuffle() async throws { try await get("netusb/toggleShuffle") }
    func netPresets() async throws -> JSON { try await get("netusb/getPresetInfo") }
    func netRecallPreset(zone: String, _ number: Int) async throws {
        try await get("netusb/recallPreset", ["zone": zone, "num": String(number)])
    }
    func netStorePreset(_ number: Int) async throws { try await get("netusb/storePreset", ["num": String(number)]) }
    func netListInfo(input: String, index: Int = 0, size: Int = 8) async throws -> JSON {
        try await get("netusb/getListInfo", ["input": input, "index": String(index), "size": String(size), "lang": "en"])
    }
    func netListControl(type: String, index: Int? = nil, zone: String) async throws {
        var q = ["list_id": "main", "type": type, "zone": zone]
        if let index { q["index"] = String(index) }
        try await get("netusb/setListControl", q)
    }

    // MARK: Helpers

    /// Builds an absolute album-art URL (the receiver returns a path).
    func absoluteURL(_ path: String?) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if path.hasPrefix("http") { return URL(string: path) }
        return URL(string: "http://\(host)\(path.hasPrefix("/") ? "" : "/")\(path)")
    }
}
