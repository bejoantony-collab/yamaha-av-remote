import Foundation
import Darwin

/// A receiver found on the network.
struct FoundReceiver: Identifiable, Hashable, Codable {
    var id: String { host }
    let host: String
    let model: String
    let name: String
}

/// Finds Yamaha receivers by asking every address on the phone's Wi-Fi
/// subnet for its YXC device info. (SSDP multicast would need a special
/// Apple entitlement, so a quick unicast sweep is used instead.)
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
            result = (ip: ip, mask: mask)
            if name == "en0" { break }
        }
        return result
    }

    static func dotted(_ v: UInt32) -> String {
        "\(v >> 24 & 255).\(v >> 16 & 255).\(v >> 8 & 255).\(v & 255)"
    }

    /// Asks one address whether it is a Yamaha receiver.
    static func probe(_ host: String, timeout: TimeInterval = 1.5) async -> FoundReceiver? {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let client = YXCClient(host: host, session: session)
        guard let info = try? await client.get("system/getDeviceInfo", timeout: timeout),
              let model = info.string("model_name") else { return nil }
        var name = model
        if let net = try? await client.get("system/getNetworkStatus", timeout: timeout),
           let n = net.string("network_name"), !n.isEmpty {
            name = n
        }
        return FoundReceiver(host: host, model: model, name: name)
    }

    /// Sweeps the local /24 (or smaller) subnet. Calls `progress` with 0...1.
    static func scan(progress: @escaping @Sendable (Double) -> Void) async -> [FoundReceiver] {
        guard let wifi = wifiAddress() else { return [] }
        let ip = wifi.ip, mask = wifi.mask
        // Never sweep more than 254 hosts: clamp to the /24 around the phone.
        let effectiveMask = max(mask, 0xFFFF_FF00)
        let network = ip & effectiveMask
        let hostCount = Int(~effectiveMask) - 1
        guard hostCount > 0 else { return [] }
        let hosts = (1...hostCount).map { dotted(network + UInt32($0)) }.filter { $0 != dotted(ip) }

        var found: [FoundReceiver] = []
        var done = 0
        let batch = 48
        for start in stride(from: 0, to: hosts.count, by: batch) {
            let slice = hosts[start..<min(start + batch, hosts.count)]
            await withTaskGroup(of: FoundReceiver?.self) { group in
                for host in slice { group.addTask { await probe(host) } }
                for await r in group { if let r { found.append(r) } }
            }
            done += slice.count
            progress(Double(done) / Double(hosts.count))
            if Task.isCancelled { break }
        }
        return found.sorted { $0.host < $1.host }
    }
}
