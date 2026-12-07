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

// MARK: - Minimal XML tree for YNC replies

final class XMLNode {
    let name: String
    var text = ""
    var children: [XMLNode] = []
    weak var parent: XMLNode?

    init(name: String) { self.name = name }

    func child(_ name: String) -> XMLNode? { children.first { $0.name == name } }

    /// Looks up a slash-separated path, e.g. "Basic_Status/Volume/Lvl/Val".
    func at(_ path: String) -> XMLNode? {
        var node: XMLNode? = self
        for part in path.split(separator: "/") { node = node?.child(String(part)) }
        return node
    }

    func string(_ path: String) -> String? {
        at(path).map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    func int(_ path: String) -> Int? { string(path).flatMap { Int($0) } }

    static func parse(_ data: Data) -> XMLNode? {
        let builder = XMLTreeBuilder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        guard parser.parse() else { return nil }
        return builder.root
    }
}

private final class XMLTreeBuilder: NSObject, XMLParserDelegate {
    var root: XMLNode?
    private var current: XMLNode?

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let node = XMLNode(name: elementName)
        node.parent = current
        current?.children.append(node)
        if root == nil { root = node }
        current = node
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        current?.text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        current = current?.parent
    }
}

extension YNCClient {
    /// Sends a GET command and returns the node under YAMAHA_AV (e.g. the <Main_Zone> element).
    func query(_ body: String) async throws -> XMLNode {
        let text = try await send(body, cmd: "GET")
        guard let root = XMLNode.parse(Data(text.utf8)), let first = root.children.first else {
            throw ReceiverError.invalidResponse
        }
        return first
    }

    /// Wraps `inner` in zone/source tags and sends it as a PUT.
    func put(_ tag: String, _ inner: String) async throws {
        try await send("<\(tag)>\(inner)</\(tag)>")
    }

    static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
