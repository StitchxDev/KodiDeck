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

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Connect to Kodi").font(.system(size: 27, weight: .bold))
            Text("In Kodi, enable HTTP remote control under Settings → Services → Control and Announce services to other systems under Services → General.")
                .foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Menu {
                    ForEach(discovery.devices) { device in
                        Button(device.name) {
                            if address != device.address { password = "" }
                            address = device.address
                            selectedDevice = device.name
                            manual = false
                        }
                    }
                    if discovery.devices.isEmpty { Text("No Kodi devices discovered yet") }
                    if !model.address.isEmpty {
                        Button("Saved · " + model.address) {
                            address = model.address
                            selectedDevice = nil
                            password = ""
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
            Text("The Kodi password is stored in your Mac’s Keychain.").font(.caption).foregroundStyle(Ink.muted)
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Label("Using your Flint router", systemImage: "network").font(.headline)
                Text("On the Flint’s main network, choose your Fire Stick above. Separate outbound WireGuard tunnels usually allow local discovery. Guest Wi-Fi or client isolation can block it.")
                    .font(.callout).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                Text("From another network, connect to the Flint LAN through a private route and use a reachable LAN address. Local discovery names may only resolve at home.")
                    .font(.callout).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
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
                            let secret = usesStoredPassword ? try PasswordStore.read(KodiAddress(address).url, username) : password
                            await model.connect(address: address, user: username, password: secret)
                        } catch { model.connectionError = error.localizedDescription }
                    }
                }.buttonStyle(AccentButton()).keyboardShortcut(.defaultAction)
                    .disabled(model.connecting || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(26).frame(width: 460).background(Ink.panel)
            .interactiveDismissDisabled(model.connecting)
            .onAppear { discovery.refresh() }
            .onDisappear { discovery.stop() }
    }

    private var savedIdentity: Bool {
        !model.address.isEmpty && model.address == address && model.username == username
    }
    private var usesStoredPassword: Bool { savedIdentity && useSaved }
}
