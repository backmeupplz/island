import Foundation
import Network
import NetworkExtension
import Security
import WireGuardKit

/// On iOS the app is suspended in the background, so the extension follows
/// home itself: the Go follower (ios/WireGuardGo/follow) reads the app's kept
/// entries from the shared keychain, pairs, rotates and follows the
/// directory, and hands this provider every new configuration.
final class Following {
    static let shared = Following()
    static let service = "org.purplenoodlesoop.island.keeper"
    static let startWithin: TimeInterval = 15

    private weak var provider: PacketTunnelProvider?
    private var whenStarted: ((Error?) -> Void)?
    private var starts = 0
    private var monitor: NWPathMonitor?
    private let sites = NetworkSites()
    // One configuration reaches the tunnel at a time, each worked out from
    // the one before: the newest waits here while another is applied.
    private var applying = false
    private var queued: (text: String, edge: String)?
    private var restartWanted: String?

    // Network Extension calls start and stop on its own queue; every other
    // touch of this state is on main.
    func start(_ provider: PacketTunnelProvider, _ completion: @escaping (Error?) -> Void) {
        DispatchQueue.main.async { self.follow(provider, completion) }
    }

    func stop() {
        if Thread.isMainThread {
            halt()
        } else {
            DispatchQueue.main.sync { halt() }
        }
    }

    private func follow(_ provider: PacketTunnelProvider, _ completion: @escaping (Error?) -> Void) {
        self.provider = provider
        whenStarted = completion
        starts += 1
        let start = starts
        IslandLog.record(.tunnel, "start asked: following home from the extension")
        islandFollowStart(Self.kept(), { context, kind, first, second in
            guard let context else { return nil }
            let following = Unmanaged<Following>.fromOpaque(context).takeUnretainedValue()
            return following.host(Int(kind), first.map { String(cString: $0) } ?? "", second.map { String(cString: $0) })
        }, Unmanaged.passUnretained(self).toOpaque())
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.startWithin) { [weak self] in
            guard let self, self.starts == start, let waiting = self.whenStarted else { return }
            IslandLog.record(.tunnel, "start failed: this device holds no membership the follower can use", error: true)
            self.stop()
            waiting(IslandError.noConfiguration)
        }
        let watching = NWPathMonitor()
        watching.pathUpdateHandler = { [weak self] path in
            self?.sites.followed(path) { now in
                guard let text = try? JSONSerialization.data(withJSONObject: now) else { return }
                String(decoding: text, as: UTF8.self).withCString { islandFollowNetwork($0) }
            }
        }
        monitor = watching
        watching.start(queue: .main)
    }

    private func halt() {
        whenStarted = nil
        applying = false
        queued = nil
        restartWanted = nil
        starts += 1
        monitor?.cancel()
        monitor = nil
        sites.reset()
        islandFollowStop()
    }

    /// Answers the app's messages that only the follower can; false for the rest.
    func answer(_ message: String, _ reply: ((Data?) -> Void)?) -> Bool {
        switch message {
        case "status":
            guard let text = islandFollowStatus() else {
                reply?(nil)
                return true
            }
            defer { free(text) }
            reply?(Data(String(cString: text).utf8))
        case "reload":
            islandFollowReload()
            reply?(nil)
        default:
            return false
        }
        return true
    }

    /// Hands the follower the tunnel's handshakes, every five seconds.
    func heard(_ runtime: String?) {
        if let runtime {
            runtime.withCString { islandFollowHeard($0) }
        } else {
            islandFollowHeard(nil)
        }
    }

    func wake() {
        islandFollowWake()
    }

    /// Tells the follower the tunnel did not take its last configuration.
    func applyFailed(_ why: String) {
        why.withCString { islandFollowApplyFailed($0) }
    }

    private func host(_ kind: Int, _ first: String, _ second: String?) -> UnsafeMutablePointer<CChar>? {
        switch kind {
        case IslandHostKept:
            return strdup(Self.kept())
        case IslandHostKeep:
            Self.keep(first, second)
        case IslandHostApply:
            DispatchQueue.main.async { self.applied(first, edge: second ?? "") }
        case IslandHostRestart:
            DispatchQueue.main.async { self.restart(first) }
        case IslandHostLogError:
            IslandLog.record(IslandLog.Category(rawValue: first) ?? .follow, second ?? "", error: true)
        default:
            IslandLog.record(IslandLog.Category(rawValue: first) ?? .follow, second ?? "")
        }
        return nil
    }

    private func applied(_ text: String, edge: String) {
        guard !applying else {
            queued = (text, edge)
            return
        }
        guard let provider, let configuration = WgQuick.configuration(text) else {
            IslandLog.record(.follow, "the follower made a configuration the tunnel cannot read", error: true)
            return
        }
        applying = true
        let start = starts
        TunnelKeychain.keep(edge.isEmpty ? nil : edge, account: "edge")
        _ = WireGuardAdapter.filterEdge(edge)
        if let waiting = whenStarted {
            whenStarted = nil
            provider.begin(configuration, text: text, edge: edge) { error in
                waiting(error)
                self.next(took: true, start)
            }
        } else {
            provider.follow(configuration, text: text) { self.next(took: $0, start) }
        }
    }

    private func restart(_ why: String) {
        guard !applying else {
            restartWanted = why
            return
        }
        guard let provider else { return }
        applying = true
        let start = starts
        provider.restart(why: why) { self.next(took: true, start) }
    }

    /// Applies the configuration that waited, or, when none did, tells the
    /// follower whether the tunnel took the last one and runs a restart the
    /// watchdog asked for meanwhile. A stopped tunnel has nothing to wait for.
    private func next(took: Bool, _ start: Int) {
        guard start == starts else { return }
        applying = false
        if let (text, edge) = queued {
            queued = nil
            applied(text, edge: edge)
            return
        }
        if !took {
            applyFailed("the system did not take the tunnel's new configuration")
        }
        if let why = restartWanted {
            restartWanted = nil
            restart(why)
        }
    }

    // The app keeps these through its own plugin (secretWrite) in the same
    // shared keychain group, which both entitlements list first.
    static func kept() -> String {
        guard let listed = islandFollowKept() else { return "{}" }
        defer { free(listed) }
        let names = (try? JSONSerialization.jsonObject(with: Data(String(cString: listed).utf8))) as? [String] ?? []
        var found: [String: String] = [:]
        for name in names {
            var query = item(name)
            query[kSecReturnData] = true
            query[kSecMatchLimit] = kSecMatchLimitOne
            var value: CFTypeRef?
            if SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess, let data = value as? Data {
                found[name] = String(decoding: data, as: UTF8.self)
            }
        }
        let text = (try? JSONSerialization.data(withJSONObject: found)) ?? Data("{}".utf8)
        return String(decoding: text, as: UTF8.self)
    }

    static func item(_ name: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain: true,
            kSecAttrService: service,
            kSecAttrAccount: name,
            kSecAttrSynchronizable: false,
        ]
    }

    static func keep(_ name: String, _ value: String?) {
        guard let value else {
            SecItemDelete(item(name) as CFDictionary)
            return
        }
        let update: [CFString: Any] = [
            kSecValueData: Data(value.utf8),
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(item(name) as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(item(name).merging(update) { $1 } as CFDictionary, nil)
        }
        if status != errSecSuccess {
            IslandLog.record(.follow, "could not keep \(name): keychain status \(status)", error: true)
        }
    }
}
