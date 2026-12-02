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

private final class TestIPv4Service: NetService {
    override var hostName: String? { "media-box.local." }
    override var port: Int { 8090 }
    override var addresses: [Data]? {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(8090).bigEndian
        inet_pton(AF_INET, "192.0.2.50", &addr.sin_addr)
        return [Data(bytes: &addr, count: MemoryLayout<sockaddr_in>.size)]
    }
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
        let ipv4Service = TestIPv4Service(domain: "local.", type: "_xbmc-jsonrpc-h._tcp.", name: "Kodi jsonrpc-http")
        discovery.netServiceBrowser(browser, didFind: ipv4Service, moreComing: false)
        precondition(discovery.devices.contains { $0.name == "Kodi" && $0.address == "192.0.2.50:8090" && $0.matches("Media-Box.local:8090") })
        discovery.netServiceBrowser(browser, didRemove: service, moreComing: false)
        discovery.netServiceBrowser(browser, didRemove: ipv4Service, moreComing: false)
        discovery.netServiceDidResolveAddress(service)
        precondition(discovery.devices.isEmpty)
        discovery.stop()
        discovery.netServiceBrowser(browser, didFind: service, moreComing: false)
        precondition(discovery.devices.isEmpty)
        print("Passed discovery, display name, IPv4 resolution, duplicate and stale result checks")
    }
}
