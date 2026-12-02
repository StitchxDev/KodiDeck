import Foundation

private final class TestBrowser: NetServiceBrowser {
    override func searchForServices(ofType type: String, inDomain domain: String) {
        precondition(type == "_xbmc-jsonrpc-h._tcp." && domain == "local.")
    }
    override func stop() {}
}

private final class TestService: NetService {
    override var hostName: String? { "fire-stick.local." }
    override var port: Int { 8099 }
    override func resolve(withTimeout timeout: TimeInterval) {
        delegate?.netServiceDidResolveAddress?(self)
    }
    override func stop() {}
}

@main
struct DiscoveryChecks {
    static func main() {
        let discovery = KodiDiscovery()
        let browser = TestBrowser()
        let service = TestService(domain: "local.", type: "_xbmc-jsonrpc-h._tcp.", name: "Living Room jsonrpc-http")
        discovery.refresh(using: browser)
        discovery.netServiceBrowser(browser, didFind: service, moreComing: false)
        discovery.netServiceBrowser(browser, didFind: service, moreComing: false)
        precondition(discovery.devices.count == 1)
        precondition(discovery.devices.first?.name == "Living Room")
        precondition(discovery.devices.first?.address == "fire-stick.local:8099")
        discovery.netServiceBrowser(browser, didRemove: service, moreComing: false)
        discovery.netServiceDidResolveAddress(service)
        precondition(discovery.devices.isEmpty)
        discovery.stop()
        discovery.netServiceBrowser(browser, didFind: service, moreComing: false)
        precondition(discovery.devices.isEmpty)
        print("Passed discovery, display name, advertised port, duplicate and stale result checks")
    }
}
