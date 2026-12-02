import Darwin
import Foundation
import Combine

/// Browse the HTTP JSON-RPC service published by Kodi when Zeroconf and HTTP control are enabled.
final class KodiDiscovery: NSObject, ObservableObject, NetServiceBrowserDelegate, NetServiceDelegate {
    struct Device: Identifiable, Equatable {
        let id: String
        let name: String
        let address: String
        let hostAddress: String

        init(id: String, name: String, address: String, hostAddress: String? = nil) {
            self.id = id
            self.name = name
            self.address = address
            self.hostAddress = hostAddress ?? address
        }

        func matches(_ candidate: String) -> Bool {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return false }
            if address.caseInsensitiveCompare(trimmed) == .orderedSame ||
                hostAddress.caseInsensitiveCompare(trimmed) == .orderedSame {
                return true
            }
            guard let target = KodiDiscovery.normalizedHostPort(trimmed) else { return false }
            return KodiDiscovery.normalizedHostPort(address) == target ||
                KodiDiscovery.normalizedHostPort(hostAddress) == target
        }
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
        guard services[service.name] === service, (1...65535).contains(service.port) else { return }
        let hostname = service.hostName.map { $0.hasSuffix(".") ? String($0.dropLast()) : $0 } ?? ""
        let ipv4 = Self.firstIPv4Address(in: service.addresses ?? [])
        guard let preferredHost = ipv4 ?? (hostname.isEmpty ? nil : hostname) else { return }
        let suffix = " jsonrpc-http"
        let name = service.name.hasSuffix(suffix) ? String(service.name.dropLast(suffix.count)) : service.name
        let hostAddress = hostname.isEmpty ? "\(preferredHost):\(service.port)" : "\(hostname):\(service.port)"
        let device = Device(id: service.name, name: name, address: "\(preferredHost):\(service.port)", hostAddress: hostAddress)
        devices.removeAll { $0.id == device.id }
        devices.append(device)
        devices.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        issue = nil
    }

    func netService(_ sender: NetService, didNotResolve error: [String: NSNumber]) {
        guard services[sender.name] === sender else { return }
        issue = "A Kodi device announced itself but its address could not be resolved. Refresh to try again."
    }

    static func firstIPv4Address(in addresses: [Data]) -> String? {
        for data in addresses {
            guard data.count >= MemoryLayout<sockaddr_in>.size else { continue }
            let ip: String? = data.withUnsafeBytes { rawBuffer in
                guard let addr = rawBuffer.bindMemory(to: sockaddr.self).baseAddress,
                      addr.pointee.sa_family == UInt8(AF_INET) else { return nil }
                return rawBuffer.withMemoryRebound(to: sockaddr_in.self) { sinBuffer in
                    var sinAddr = sinBuffer.baseAddress!.pointee.sin_addr
                    var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                    guard inet_ntop(AF_INET, &sinAddr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
                    let candidate = String(cString: buffer)
                    if candidate == "0.0.0.0" || candidate.hasPrefix("127.") { return nil }
                    return candidate
                }
            }
            if let ip { return ip }
        }
        return nil
    }

    private static func normalizedHostPort(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let qualified = trimmed.contains("://") ? trimmed : "http://" + trimmed
        guard let parts = URLComponents(string: qualified), let host = parts.host?.lowercased(), !host.isEmpty else { return nil }
        let port = parts.port ?? (parts.scheme?.lowercased() == "https" ? 443 : 8080)
        return "\(host):\(port)"
    }
}
