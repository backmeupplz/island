import FlutterMacOS
import Foundation
import Network

final class Sites: NSObject, FlutterStreamHandler {
    static let settle: TimeInterval = 0.3
    private var monitor: NWPathMonitor?
    private var sink: FlutterEventSink?
    private var reported: [String]?
    private var pending: DispatchWorkItem?
    private var present: [String: String] = [:]
    private var generations: [String: Int] = [:]

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        stop()
        sink = events
        let watching = NWPathMonitor()
        watching.pathUpdateHandler = { [weak self] path in self?.followed(path) }
        monitor = watching
        watching.start(queue: .main)
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        stop()
        return nil
    }

    private func stop() {
        pending?.cancel()
        pending = nil
        monitor?.cancel()
        monitor = nil
        sink = nil
        reported = nil
        present = [:]
    }

    private func followed(_ path: NWPath) {
        let gateways = path.gateways.map { "\($0)" }.sorted().joined(separator: ",")
        let now: [String: String] = path.status == .satisfied
            ? Dictionary(path.availableInterfaces.map { ($0.name, gateways) }, uniquingKeysWith: { first, _ in first })
            : [:]
        for (name, before) in present where now[name] != before {
            generations[name, default: 0] += 1
        }
        present = now
        changed()
    }

    private func changed() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.publish() }
        pending = work
        // Clock 6 of docs/reactive.md: a burst of path changes settles once.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settle, execute: work)
    }

    private func publish() {
        let now = Self.addresses().map { site in
            let name = site.split(separator: " ").last.map(String.init) ?? ""
            return "\(site)#\(generations[name, default: 0])"
        }
        guard now != reported else { return }
        reported = now
        sink?(now)
    }

    static func addresses() -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(list) }
        var found = Set<String>()
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(entry.pointee.ifa_flags)
            guard let address = entry.pointee.ifa_addr,
                  flags & IFF_UP != 0,
                  flags & IFF_LOOPBACK == 0,
                  let text = numeric(address),
                  // The tunnel's own, there only while an exit is on.
                  text != "fd69:736c:616e:64::1"
            else {
                continue
            }
            found.insert("\(text) \(String(cString: entry.pointee.ifa_name))")
        }
        return found.sorted()
    }

    private static func numeric(_ address: UnsafeMutablePointer<sockaddr>) -> String? {
        switch Int32(address.pointee.sa_family) {
        case AF_INET:
            return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { inet in
                var raw = inet.pointee.sin_addr
                let first = UInt32(bigEndian: raw.s_addr) >> 16
                return first == 0xA9FE ? nil : text(AF_INET, &raw, Int(INET_ADDRSTRLEN))
            }
        case AF_INET6:
            return address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { inet in
                var raw = inet.pointee.sin6_addr
                let bytes = withUnsafeBytes(of: &raw) { Array($0) }
                return bytes[0] == 0xFE && bytes[1] & 0xC0 == 0x80 ? nil : text(AF_INET6, &raw, Int(INET6_ADDRSTRLEN))
            }
        default:
            return nil
        }
    }

    private static func text(_ family: Int32, _ raw: UnsafeMutableRawPointer, _ size: Int) -> String? {
        var buffer = [CChar](repeating: 0, count: size)
        guard inet_ntop(family, raw, &buffer, socklen_t(size)) != nil else { return nil }
        return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }
}
