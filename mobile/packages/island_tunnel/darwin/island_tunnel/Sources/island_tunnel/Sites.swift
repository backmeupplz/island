#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif
import Foundation
import Network

final class Sites: NSObject, FlutterStreamHandler {
    private var monitor: NWPathMonitor?
    private var sink: FlutterEventSink?
    private let sites = NetworkSites()

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        stop()
        sink = events
        let watching = NWPathMonitor()
        watching.pathUpdateHandler = { [weak self] path in
            self?.sites.followed(path) { self?.sink?($0) }
        }
        monitor = watching
        watching.start(queue: .main)
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        stop()
        return nil
    }

    private func stop() {
        monitor?.cancel()
        monitor = nil
        sink = nil
        sites.reset()
    }
}
