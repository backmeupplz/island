import Foundation
import Network
import NetworkExtension
import Security
import WireGuardKit

/// iOS suspends the app in the background, so there the extension follows home
/// itself: the Go follower (ios/WireGuardGo/follow) reads the app's kept
/// entries from the keychain group both share, pairs, rotates and follows the
/// directory as lib/follow does, and hands this provider every new
/// configuration.
final class Following {
    static let shared = Following()
    // flutter_secure_storage's own service: the app keeps its entries with it.
    static let service = "flutter_secure_storage_service"
    // Clock 6 of docs/reactive.md: a start with no membership to follow fails
    // after this long.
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
        halt()
        self.provider = provider
        whenStarted = completion
        let start = starts
        IslandLog.record(.tunnel, "start asked: following home from the extension")
        islandFollowStart(Self.kept(), { context, kind, first, second in
            guard let context else { return nil }
            let following = Unmanaged<Following>.fromOpaque(context).takeUnretainedValue()
            return following.host(Int(kind), first.map { String(cString: $0) } ?? "", second.map { String(cString: $0) })
        }, Unmanaged.passUnretained(self).toOpaque())
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.startWithin) { [weak self] in
            guard let self, self.starts == start, self.whenStarted != nil else { return }
            IslandLog.record(.tunnel, "start failed: this device holds no membership the follower can use", error: true)
            self.halt()
        }
        let watching = NWPathMonitor()
        watching.pathUpdateHandler = { [weak self] path in
            self?.sites.followed(path) { now in
                guard let text = try? JSONSerialization.data(withJSONObject: now) else { return }
                islandFollowNetwork(String(decoding: text, as: UTF8.self))
            }
        }
        monitor = watching
        watching.start(queue: .main)
    }

    private func halt() {
        // A start that has no configuration yet will not get one now.
        whenStarted?(NSError(domain: IslandLog.subsystem, code: 1, userInfo: [
            NSLocalizedDescriptionKey: "this device holds no membership the tunnel can use",
        ]))
        whenStarted = nil
        applying = false
        queued = nil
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

    /// Hands the follower what the extension's look read from WireGuard.
    func heard(_ runtime: String?) {
        islandFollowHeard(runtime)
    }

    func wake() {
        islandFollowWake()
    }

    private func host(_ kind: Int, _ first: String, _ second: String?) -> UnsafeMutablePointer<CChar>? {
        switch kind {
        case IslandHostKept:
            return strdup(Self.kept())
        case IslandHostKeep:
            Self.keep(first, second)
            // The app reads again what the follower kept.
            DispatchQueue.main.async { self.provider?.tell(["event": "kept", "key": first]) }
        case IslandHostApply:
            DispatchQueue.main.async { self.applied(first, edge: second ?? "") }
        case IslandHostStatus:
            DispatchQueue.main.async { self.provider?.tell(["event": "status", "status": first]) }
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
        guard monitor != nil, let provider else {
            return
        }
        guard let configuration = WgQuick.configuration(text), WireGuardAdapter.filterEdge(edge) else {
            islandFollowApplyFailed("the follower made a configuration the tunnel cannot take")
            return
        }
        applying = true
        let start = starts
        TunnelKeychain.keep(edge, account: "edge")
        if let waiting = whenStarted {
            whenStarted = nil
            provider.begin(configuration, text: text, edge: edge) { error in
                waiting(error)
                if error == nil {
                    self.next(took: true, start)
                } else {
                    self.halt()
                }
            }
        } else {
            provider.follow(configuration, text: text) { self.next(took: $0, start) }
        }
    }

    /// Tells the follower whether the tunnel took the last configuration and
    /// applies the one that waited, which also stands for one not taken.
    private func next(took: Bool, _ start: Int) {
        guard start == starts else { return }
        applying = false
        if took {
            islandFollowApplied()
        }
        if let (text, edge) = queued {
            queued = nil
            applied(text, edge: edge)
        } else if !took {
            islandFollowApplyFailed("the system did not take the tunnel's new configuration")
        }
    }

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

    // The app's entitlements list the shared group first and the extension's
    // list only that one, so both add to it without naming it.
    private static func item(_ name: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: name,
            kSecAttrSynchronizable: false,
        ]
    }

    private static func keep(_ name: String, _ value: String?) {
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
