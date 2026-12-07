import Foundation

/// Client for the older Yamaha Network Control XML API (YNC).
/// The RX-A3040 still answers it, and it covers things YXC doesn't:
/// on-screen menu navigation (cursor keys, Option, On Screen, Display),
/// scenes on older firmware and Party mode.
struct YNCClient {
    let host: String
    var session: URLSession = .shared

    enum CursorKey: String, CaseIterable {
        case up = "Up", down = "Down", left = "Left", right = "Right"
        case select = "Sel", back = "Return", home = "Return to Home"
    }

    enum MenuKey: String, CaseIterable {
        case onScreen = "On Screen", option = "Option", display = "Display"
    }

    static func zoneTag(_ zone: String) -> String {
        switch zone {
        case "zone2": return "Zone_2"
        case "zone3": return "Zone_3"
        case "zone4": return "Zone_4"
        default: return "Main_Zone"
        }
    }

    @discardableResult
    func send(_ body: String, cmd: String = "PUT") async throws -> String {
        guard let url = URL(string: "http://\(host)/YamahaRemoteControl/ctrl") else { throw ReceiverError.badURL }
        var request = URLRequest(url: url, timeoutInterval: 4)
        request.httpMethod = "POST"
        request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("<?xml version=\"1.0\" encoding=\"utf-8\"?><YAMAHA_AV cmd=\"\(cmd)\">\(body)</YAMAHA_AV>".utf8)
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw ReceiverError.http(http.statusCode)
        }
        let text = String(decoding: data, as: UTF8.self)
        // A non-zero RC means the receiver refused the command.
        if let range = text.range(of: "RC=\""),
           let end = text[range.upperBound...].firstIndex(of: "\""),
           let rc = Int(text[range.upperBound..<end]), rc != 0 {
            throw ReceiverError.responseCode(rc == 4 ? 5 : 3)
        }
        return text
    }

    func cursor(_ key: CursorKey, zone: String) async throws {
        let tag = Self.zoneTag(zone)
        try await send("<\(tag)><Cursor_Control><Cursor>\(key.rawValue)</Cursor></Cursor_Control></\(tag)>")
    }

    func menu(_ key: MenuKey, zone: String) async throws {
        let tag = Self.zoneTag(zone)
        try await send("<\(tag)><Cursor_Control><Menu_Control>\(key.rawValue)</Menu_Control></Cursor_Control></\(tag)>")
    }

    func scene(_ number: Int, zone: String) async throws {
        let tag = Self.zoneTag(zone)
        try await send("<\(tag)><Scene><Scene_Sel>Scene \(number)</Scene_Sel></Scene></\(tag)>")
    }

    func partyMode(_ on: Bool) async throws {
        try await send("<System><Party_Mode><Mode>\(on ? "On" : "Off")</Mode></Party_Mode></System>")
    }

    func partyModeIsOn() async throws -> Bool {
        let xml = try await send("<System><Party_Mode><Mode>GetParam</Mode></Party_Mode></System>", cmd: "GET")
        return xml.contains("<Mode>On</Mode>")
    }
}
