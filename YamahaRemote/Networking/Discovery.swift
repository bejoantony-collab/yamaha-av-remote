import Foundation
import Darwin

/// A receiver found on the network.
struct FoundReceiver: Identifiable, Hashable, Codable {
    var id: String { host }
    let host: String
    let model: String
    let name: String
    /// true when only the older YNC XML API answered (MusicCast/YXC not available).
    var legacyOnly: Bool = false
}

/// What a scan did, for showing the user.
struct ScanReport {
    var found: [FoundReceiver] = []
    var range = ""              // e.g. "192.168.1.1 – 192.168.1.254"
    var phoneAddress = ""
    var noWifi = false
    var localNetworkBlocked = false
}

/// Finds Yamaha receivers by asking every address on the phone's Wi-Fi
/// subnet for its device info, using both Yamaha APIs. (SSDP multicast would
/// need a special Apple entitlement, so a unicast sweep is used instead.)
enum Discovery {

    /// The phone's IPv4 address and netmask on Wi-Fi (en0).
    static func wifiAddress() -> (ip: UInt32, mask: UInt32)? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var result: (ip: UInt32, mask: UInt32)?
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  let maskPtr = ifa.ifa_netmask else { continue }
            let name = String(cString: ifa.ifa_name)
            guard name == "en0" || (result == nil && name.hasPrefix("en")) else { continue }
            let ip = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            let mask = maskPtr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            // Skip link-local 169.254.x.x
            if ip >> 16 == 0xA9FE { continue }
            result = (ip: ip, mask: mask)
            if name == "en0" { break }
        }
        return result
    }

    static func dotted(_ v: UInt32) -> String {
        "\(v >> 24 & 255).\(v >> 16 & 255).\(v >> 8 & 255).\(v & 255)"
    }

    enum ProbeResult {
        case receiver(FoundReceiver)
        case nothing
        case blocked        // iOS refused: Local Network permission not granted
    }

    private static func isLocalNetworkDenied(_ error: Error) -> Bool {
        let ns = error as NSError
        // iOS reports a denied Local Network permission as "not connected" with this reason.
        if ns.code == NSURLErrorNotConnectedToInternet { return true }
        let text = (ns.userInfo.description + ns.localizedDescription).lowercased()
        return text.contains("local network prohibited") || text.contains("policy")
    }

    /// Asks one address whether it is a Yamaha receiver (YXC first, then YNC).
    static func probe(_ host: String, timeout: TimeInterval = 2.5) async -> ProbeResult {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout + 1
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        // 1. Yamaha Extended Control (MusicCast)
        let client = YXCClient(host: host, session: session)
        do {
            let info = try await client.get("system/getDeviceInfo", timeout: timeout)
            let model = info.string("model_name") ?? "Yamaha receiver"
            var name = model
            if let net = try? await client.get("system/getNetworkStatus", timeout: timeout),
               let n = net.string("network_name"), !n.isEmpty {
                name = n
            }
            return .receiver(FoundReceiver(host: host, model: model, name: name))
        } catch let error as ReceiverError {
            // Something answered HTTP but not as YXC: try the older XML API below.
            _ = error
        } catch {
            if isLocalNetworkDenied(error) { return .blocked }
            // Timeouts / refused connections mean nobody is listening here.
            if (error as NSError).code == NSURLErrorTimedOut || (error as NSError).code == NSURLErrorCannotConnectToHost {
                return .nothing
            }
        }

        // 2. Yamaha Network Control (XML) — older firmware
        if let model = await yncModel(host: host, session: session, timeout: timeout) {
            return .receiver(FoundReceiver(host: host, model: model, name: model, legacyOnly: true))
        }
        return .nothing
    }

    /// Returns the model name if the older YNC XML API answers at `host`.
    static func yncModel(host: String, session: URLSession = .shared, timeout: TimeInterval = 2.5) async -> String? {
        guard let url = URL(string: "http://\(host)/YamahaRemoteControl/ctrl") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("<?xml version=\"1.0\" encoding=\"utf-8\"?><YAMAHA_AV cmd=\"GET\"><System><Config>GetParam</Config></System></YAMAHA_AV>".utf8)
        guard let result = try? await session.data(for: request),
              (result.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let text = String(decoding: result.0, as: UTF8.self)
        guard text.contains("YAMAHA_AV") else { return nil }
        if let r = text.range(of: "<Model_Name>"), let e = text.range(of: "</Model_Name>", range: r.upperBound..<text.endIndex) {
            return String(text[r.upperBound..<e.lowerBound])
        }
        return "Yamaha receiver"
    }

    /// Parses "192.168.0" or "192.168.0.x" into a /24 network address.
    static func parsePrefix(_ text: String) -> UInt32? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ".").prefix(3).compactMap { UInt32($0) }
        guard parts.count == 3, parts.allSatisfy({ $0 < 256 }) else { return nil }
        return parts[0] << 24 | parts[1] << 16 | parts[2] << 8
    }

    /// Sweeps the phone's /24 (or `customPrefix`, e.g. "192.168.0"). Calls `progress` with 0...1.
    static func scan(customPrefix: String? = nil, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
        var report = ScanReport()
        let wifi = wifiAddress()
        if wifi == nil && customPrefix == nil {
            report.noWifi = true
            return report
        }
        let ip = wifi?.ip ?? 0
        // Never sweep more than 254 hosts: clamp to a /24.
        var effectiveMask = max(wifi?.mask ?? 0xFFFF_FF00, 0xFFFF_FF00)
        var network = ip & effectiveMask
        if let customPrefix, let custom = parsePrefix(customPrefix) {
            network = custom
            effectiveMask = 0xFFFF_FF00
        }
        let hostCount = Int(~effectiveMask) - 1
        report.phoneAddress = wifi.map { dotted($0.ip) } ?? ""
        guard hostCount > 0 else { return report }
        report.range = "\(dotted(network + 1)) – \(dotted(network + UInt32(hostCount)))"

        // Common router/receiver addresses first, so they get the best chance.
        var hosts = (1...hostCount).map { network + UInt32($0) }.filter { $0 != ip }
        hosts.sort { a, b in (a & 255) < (b & 255) }

        var found: [FoundReceiver] = []
        var blockedCount = 0
        var done = 0
        let batch = 32
        let addresses = hosts.map(dotted)
        for start in stride(from: 0, to: addresses.count, by: batch) {
            let slice = addresses[start..<min(start + batch, addresses.count)]
            await withTaskGroup(of: ProbeResult.self) { group in
                for host in slice { group.addTask { await probe(host) } }
                for await r in group {
                    switch r {
                    case .receiver(let f): found.append(f)
                    case .blocked: blockedCount += 1
                    case .nothing: break
                    }
                }
            }
            done += slice.count
            progress(Double(done) / Double(addresses.count))
            if Task.isCancelled { break }
            // If iOS is refusing everything, stop early and say so.
            if found.isEmpty && blockedCount >= 32 && blockedCount == done { break }
        }
        report.found = found.sorted { $0.host.compare($1.host, options: .numeric) == .orderedAscending }
        report.localNetworkBlocked = found.isEmpty && blockedCount > 0 && blockedCount >= done / 2
        return report
    }
}
