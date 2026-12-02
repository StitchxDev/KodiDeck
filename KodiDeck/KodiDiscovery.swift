import Foundation
import Combine

/// Browse the HTTP JSON-RPC service published by Kodi when Zeroconf and HTTP control are enabled.
final class KodiDiscovery: NSObject, ObservableObject, NetServiceBrowserDelegate, NetServiceDelegate {
    struct Device: Identifiable {
        let id: String
        let name: String
        let address: String
    }

    @Published private(set) var devices: [Device] = []
    @Published private(set) var issue: String?
    private var browser: NetServiceBrowser?
    private var services: [String: NetService] = [:]

    func refresh(using browser: NetServiceBrowser = NetServiceBrowser()) {
        stop()
        issue = nil
        self.browser = browser
        browser.delegate = self
        browser.searchForServices(ofType: "_xbmc-jsonrpc-h._tcp.", inDomain: "local.")
    }

    func stop() {
        browser?.delegate = nil
        browser?.stop()
        browser = nil
        for service in services.values {
            service.delegate = nil
            service.stop()
        }
        services.removeAll()
        devices.removeAll()
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        guard self.browser === browser, services[service.name] == nil else { return }
        services[service.name] = service
        service.delegate = self
        service.resolve(withTimeout: 8)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        guard self.browser === browser else { return }
        let removed = services.removeValue(forKey: service.name)
        removed?.delegate = nil
        removed?.stop()
        devices.removeAll { $0.id == service.name }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch error: [String: NSNumber]) {
        guard self.browser === browser else { return }
        issue = "Discovery is unavailable. Check Kodi Deck’s Local Network permission in System Settings, then refresh."
    }

    func netServiceDidResolveAddress(_ service: NetService) {
        guard services[service.name] === service, let hostname = service.hostName, !hostname.isEmpty,
              (1...65535).contains(service.port) else { return }
        let host = hostname.hasSuffix(".") ? String(hostname.dropLast()) : hostname
        let suffix = " jsonrpc-http"
        let name = service.name.hasSuffix(suffix) ? String(service.name.dropLast(suffix.count)) : service.name
        let device = Device(id: service.name, name: name, address: "\(host):\(service.port)")
        devices.removeAll { $0.id == device.id }
        devices.append(device)
        devices.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        issue = nil
    }

    func netService(_ sender: NetService, didNotResolve error: [String: NSNumber]) {
        guard services[sender.name] === sender else { return }
        issue = "A Kodi device announced itself but its address could not be resolved. Refresh to try again."
    }
}
