import Foundation
import Network

/// Reports connectivity with `NWPathMonitor` and emits `network:changed` whenever it changes.
final class NetworkPlugin: WefterPlugin {

    /// Starts monitoring on first use and emits every path change.
    private lazy var monitor: NWPathMonitor = {
        let m = NWPathMonitor()
        m.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            self.currentPath = path
            self.waiting.forEach { self.resolve($0, data: self.statusDict(for: path)) }
            self.waiting = []
            let status = self.statusDict(for: path)
            self.emit("network:changed", status)
        }
        m.start(queue: monitorQueue)
        return m
    }()

    private let monitorQueue = DispatchQueue(label: "dev.wefter.plugins.network")
    /// Used on `monitorQueue` only, like `waiting`.
    private var currentPath: NWPath?
    /// Calls made before the first path is known, which takes a moment after the monitor starts.
    private var waiting: [(Result<Any, Error>) -> Void] = []

    /// Makes sure the path monitor is running.
    private func ensureMonitoring() {
        _ = monitor
    }

    /// The current connection status.
    // @WefterMethod
    func getStatus(payload: [String: Any], callback: @escaping (Result<Any, Error>) -> Void) throws {
        ensureMonitoring()
        monitorQueue.async {
            guard let path = self.currentPath else { return self.waiting.append(callback) }
            self.resolve(callback, data: self.statusDict(for: path))
        }
    }

    /// Connection status for a network path: whether it is usable and which interface it uses.
    private func statusDict(for path: NWPath) -> [String: Any] {
        let isConnected = path.status == .satisfied
        let connectionType: String
        if !isConnected {
            connectionType = "none"
        } else if isVPN(path) {
            connectionType = "vpn"
        } else if path.usesInterfaceType(.wifi) {
            connectionType = "wifi"
        } else if path.usesInterfaceType(.cellular) {
            connectionType = "cellular"
        } else if path.usesInterfaceType(.wiredEthernet) {
            connectionType = "ethernet"
        } else {
            connectionType = "unknown"
        }

        return [
            "connected": isConnected,
            "connectionType": connectionType
        ]
    }

    /// Whether traffic goes through a VPN tunnel interface.
    private func isVPN(_ path: NWPath) -> Bool {
        let vpnPrefixes = ["utun", "tun", "tap", "ppp", "ipsec"]
        return path.availableInterfaces.contains { iface in
            vpnPrefixes.contains { iface.name.hasPrefix($0) }
        }
    }
}
