import SwiftUI

struct ConnectionSheet: View {
    @ObservedObject var model: DeckModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var discovery = KodiDiscovery()
    @State private var selectedDevice: String?
    @State private var manual = false
    @State private var address: String
    @State private var username: String
    @State private var password = ""
    @State private var useSaved: Bool

    init(model: DeckModel) {
        self.model = model
        _address = State(initialValue: model.address)
        _username = State(initialValue: model.username)
        _useSaved = State(initialValue: !model.address.isEmpty)
    }

    private var showsSavedOption: Bool {
        !model.address.isEmpty && !discovery.devices.contains { $0.matches(model.address) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Connect to Kodi").font(.system(size: 27, weight: .bold))
            Text("In Kodi, enable HTTP remote control under Settings → Services → Control and Announce services to other systems under Services → General.")
                .foregroundStyle(Ink.muted)
            HStack {
                Menu {
                    ForEach(discovery.devices) { device in
                        Button(device.name + " · " + device.address) {
                            if !sameNormalizedAddress(address, device.address) { password = "" }
                            address = device.address
                            selectedDevice = device.name
                            manual = false
                        }
                    }
                    if discovery.devices.isEmpty { Text("No Kodi devices discovered yet") }
                    if showsSavedOption {
                        Button("Saved · " + model.address) {
                            if !sameNormalizedAddress(address, model.address) { password = "" }
                            address = model.address
                            selectedDevice = nil
                            manual = false
                        }
                    }
                    Divider()
                    Button("Enter an address manually…") {
                        selectedDevice = nil
                        manual = true
                    }
                } label: {
                    Text(selectedDevice ?? (address.isEmpty ? "Choose a Kodi device…" : address))
                }.accessibilityLabel("Kodi device")
                Button { discovery.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Refresh Kodi devices").accessibilityLabel("Refresh Kodi devices")
            }.disabled(model.connecting)
            if let issue = discovery.issue {
                Text(issue).font(.caption).foregroundStyle(.orange)
            } else if discovery.devices.isEmpty {
                Text("Listening for Kodi on this network. Keep Kodi open on the Fire Stick.")
                    .font(.caption).foregroundStyle(Ink.muted)
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                if manual {
                    GridRow { Text("Kodi address"); TextField("192.168.8.50:8080", text: $address) }
                }
                GridRow { Text("Username"); TextField("Kodi username", text: $username) }
                GridRow { Text("Password"); SecureField("Kodi password", text: $password).disabled(usesStoredPassword) }
            }.textFieldStyle(.roundedBorder)
            if savedIdentity {
                Toggle("Use saved password", isOn: $useSaved)
            }
            Text("The Kodi password is stored locally in Kodi Deck’s app data.").font(.caption).foregroundStyle(Ink.muted)
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Label("Using your Flint router", systemImage: "network").font(.headline)
                Text("On the Flint’s main network, choose your Fire Stick above. Separate outbound WireGuard tunnels usually allow local discovery. Guest Wi-Fi or client isolation can block it.")
                    .font(.callout).foregroundStyle(Ink.muted)
                Text("From another network, connect to the Flint LAN through a private route and use a reachable LAN address. Local discovery names may only resolve at home.")
                    .font(.callout).foregroundStyle(Ink.muted)
                Link("Flint WireGuard setup ↗", destination: URL(string: "https://docs.gl-inet.com/router/en/4/tutorials/wireguard_server/")!)
            }
            if !model.connectionError.isEmpty {
                Text(model.connectionError).font(.callout).foregroundStyle(.orange).textSelection(.enabled)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(model.connecting)
                Button(model.connecting ? "Connecting…" : "Connect") {
                    Task {
                        do {
                            let targetURL = try KodiAddress(address).url
                            var secret = password
                            if usesStoredPassword {
                                let direct = PasswordStore.read(targetURL, username)
                                if !direct.isEmpty {
                                    secret = direct
                                } else if let savedURL = try? KodiAddress(model.address).url {
                                    secret = PasswordStore.read(savedURL, username)
                                } else {
                                    secret = ""
                                }
                            }
                            await model.connect(address: address, user: username, password: secret)
                        } catch { model.connectionError = error.localizedDescription }
                    }
                }.buttonStyle(AccentButton()).keyboardShortcut(.defaultAction)
                    .disabled(model.connecting || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(26).frame(width: 460).background(Ink.panel)
            .interactiveDismissDisabled(model.connecting)
            .task { discovery.refresh() }
            .onChange(of: discovery.devices) { _, devices in
                if !manual, let match = devices.first(where: { $0.matches(address) }) {
                    selectedDevice = match.name
                    if address != match.address {
                        address = match.address
                    }
                }
            }
            .onDisappear { discovery.stop() }
    }

    private func sameNormalizedAddress(_ lhs: String, _ rhs: String) -> Bool {
        if lhs.caseInsensitiveCompare(rhs) == .orderedSame { return true }
        guard let lu = try? KodiAddress(lhs).url, let ru = try? KodiAddress(rhs).url else { return false }
        return lu == ru
    }

    private var savedIdentity: Bool {
        guard !model.address.isEmpty, model.username == username else { return false }
        if sameNormalizedAddress(model.address, address) { return true }
        if let match = discovery.devices.first(where: { $0.matches(address) && $0.matches(model.address) }) {
            return match.matches(address)
        }
        return false
    }

    private var usesStoredPassword: Bool { savedIdentity && useSaved }
}
