import CryptoKit
import Foundation
import NetworkExtension
import Security
import WireGuardKit

enum IslandError: Error {
    case noConfiguration
    case badEdge
}

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private lazy var adapter = WireGuardAdapter(with: self) { _, _ in }
    private var running: TunnelConfiguration?
    private var pending: TunnelConfiguration?
    private var runningText = ""
    private var pendingText = ""
    private var lastHeard = Date()
    private var watchdog: DispatchSourceTimer?

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        let text = TunnelKeychain.config()
            ?? (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?["config"] as? String
        guard let text, let configuration = WgQuick.configuration(text) else {
            completionHandler(IslandError.noConfiguration)
            return
        }
        guard case .found(let edge?) = TunnelKeychain.read("edge"), !edge.isEmpty, WireGuardAdapter.filterEdge(edge) else {
            completionHandler(IslandError.badEdge)
            return
        }
        adapter.start(tunnelConfiguration: configuration) { error in
            self.running = error == nil ? configuration : nil
            self.runningText = error == nil ? text : ""
            completionHandler(error)
            if error == nil {
                self.watch()
            }
            if error == nil, let waiting = self.pending {
                self.pending = nil
                self.apply(waiting, text: self.pendingText) {}
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        adapter.stop { _ in completionHandler() }
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        lastHeard = Date()
        let message = String(decoding: messageData, as: UTF8.self)
        if message == "running" {
            let digest = SHA256.hash(data: Data(runningText.utf8)).map { String(format: "%02x", $0) }.joined()
            completionHandler?(runningText.isEmpty ? nil : Data(digest.utf8))
        } else if message == "handshakes" {
            adapter.getRuntimeConfiguration { runtime in
                completionHandler?(Data(WgQuick.handshakes(runtime ?? "").utf8))
            }
        } else if let configuration = WgQuick.configuration(message) {
            if case .found(let edge) = TunnelKeychain.read("edge") {
                _ = WireGuardAdapter.filterEdge(edge)
            }
            apply(configuration, text: message) { completionHandler?(nil) }
        } else {
            completionHandler?(nil)
        }
    }
}

extension PacketTunnelProvider {
    private func watch() {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 60, repeating: 60)
        timer.setEventHandler { [weak self] in
            guard let self, let running = self.running, running.peers.count > 2,
                  Date().timeIntervalSince(self.lastHeard) > 300
            else {
                return
            }
            let alone = TunnelConfiguration(name: running.name, interface: running.interface, peers: Array(running.peers.prefix(2)))
            self.update(alone, text: "") {}
        }
        timer.resume()
        watchdog = timer
    }

    private func apply(_ configuration: TunnelConfiguration, text: String, done: @escaping () -> Void) {
        guard running != nil else {
            pending = configuration
            pendingText = text
            done()
            return
        }
        guard let running, let uapi = WgQuick.peersOnly(from: running, to: configuration) else {
            update(configuration, text: text, done: done)
            return
        }
        adapter.updatePeers(tunnelConfiguration: configuration, uapi: uapi) { applied in
            if applied {
                self.running = configuration
                self.runningText = text
                done()
            } else {
                self.update(configuration, text: text, done: done)
            }
        }
    }

    private func update(_ configuration: TunnelConfiguration, text: String, done: @escaping () -> Void) {
        adapter.update(tunnelConfiguration: configuration) { error in
            if error == nil {
                self.running = configuration
                self.runningText = text
            }
            done()
        }
    }
}

enum Kept {
    case found(String?)
    case unreadable
}

enum TunnelKeychain {
    static func config() -> String? {
        guard case .found(let text?) = read("config") else {
            return nil
        }
        return text
    }

    static func read(_ account: String) -> Kept {
        guard let task = SecTaskCreateFromSelf(nil),
              let groups = SecTaskCopyValueForEntitlement(task, "keychain-access-groups" as CFString, nil) as? [String],
              let group = groups.first(where: { $0.hasSuffix(".org.purplenoodlesoop.island.shared") })
        else {
            return .unreadable
        }
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain: true,
            kSecAttrAccessGroup: group,
            kSecAttrService: "org.purplenoodlesoop.island.tunnel",
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound {
            return .found(nil)
        }
        guard status == errSecSuccess, let data = found as? Data, let text = String(data: data, encoding: .utf8) else {
            return .unreadable
        }
        return .found(text)
    }
}

enum WgQuick {
    static func peersOnly(from running: TunnelConfiguration, to wanted: TunnelConfiguration) -> String? {
        guard running.interface == wanted.interface, routes(running) == routes(wanted) else { return nil }
        var lines = ["set=1"]
        for peer in wanted.peers {
            lines.append("public_key=\(peer.publicKey.hexKey)")
            lines.append("preshared_key=\(peer.preSharedKey?.hexKey ?? String(repeating: "0", count: 64))")
            if let endpoint = peer.endpoint {
                if case .name = endpoint.host { return nil }
                lines.append("endpoint=\(endpoint.stringRepresentation)")
            }
            lines.append("persistent_keepalive_interval=\(peer.persistentKeepAlive ?? 0)")
            lines.append("replace_allowed_ips=true")
            lines.append(contentsOf: peer.allowedIPs.map { "allowed_ip=\($0.stringRepresentation)" })
        }
        let kept = Set(wanted.peers.map(\.publicKey))
        for peer in running.peers where !kept.contains(peer.publicKey) {
            lines.append("public_key=\(peer.publicKey.hexKey)")
            lines.append("remove=true")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func routes(_ configuration: TunnelConfiguration) -> Set<String> {
        Set(configuration.peers.flatMap { $0.allowedIPs.map(\.stringRepresentation) })
    }

    static func configuration(_ text: String) -> TunnelConfiguration? {
        var interface: InterfaceConfiguration?
        var peers: [PeerConfiguration] = []
        var section: [String: String] = [:]
        var kind = ""
        func flush() {
            if kind == "Interface", let key = section["PrivateKey"].flatMap(PrivateKey.init(base64Key:)) {
                var made = InterfaceConfiguration(privateKey: key)
                made.addresses = list(section["Address"]).compactMap(IPAddressRange.init(from:))
                made.dns = list(section["DNS"]).compactMap(DNSServer.init(from:))
                interface = made
            } else if kind == "Peer", let key = section["PublicKey"].flatMap(PublicKey.init(base64Key:)) {
                var made = PeerConfiguration(publicKey: key)
                made.preSharedKey = section["PresharedKey"].flatMap(PreSharedKey.init(base64Key:))
                made.allowedIPs = list(section["AllowedIPs"]).compactMap(IPAddressRange.init(from:))
                made.endpoint = section["Endpoint"].flatMap(Endpoint.init(from:))
                made.persistentKeepAlive = section["PersistentKeepalive"].flatMap(UInt16.init)
                peers.append(made)
            }
            section = [:]
        }
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                flush()
                kind = line.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            } else if let equals = line.firstIndex(of: "=") {
                let name = line[..<equals].trimmingCharacters(in: .whitespaces)
                section[name] = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            }
        }
        flush()
        return interface.map { TunnelConfiguration(name: "island", interface: $0, peers: peers) }
    }

    static func handshakes(_ runtime: String) -> String {
        var result: [String: Int] = [:]
        var key: String?
        for line in runtime.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            if parts[0] == "public_key" {
                key = Data(hex: parts[1])?.base64EncodedString()
            } else if parts[0] == "last_handshake_time_sec", let key, let seconds = Int(parts[1]) {
                result[key] = seconds * 1000
            }
        }
        let data = (try? JSONSerialization.data(withJSONObject: result)) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    private static func list(_ value: String?) -> [String] {
        (value ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

extension Data {
    init?(hex: String) {
        guard hex.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self.init(bytes)
    }
}
