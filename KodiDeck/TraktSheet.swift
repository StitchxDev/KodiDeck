import AppKit
import SwiftUI

struct TraktSheet: View {
    @ObservedObject var model: DeckModel
    @Environment(\.dismiss) private var dismiss

    @State private var clientID = ""
    @State private var clientSecret = ""
    @State private var redirectURI = TraktAppCredentials.defaultRedirectURI
    @State private var showLegacySecret = false

    @State private var activePKCE: TraktPKCEChallenge?
    @State private var loopbackListening = false
    @State private var manualCallbackInput = ""
    @State private var completingManual = false
    @State private var loopbackServer: TraktLoopbackServer?

    @State private var activeCode: TraktDeviceCode?
    @State private var secondsRemaining = 0
    @State private var startingAuth = false
    @State private var copiedText = ""
    @State private var error = ""
    @State private var authTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Trakt").font(.system(size: 27, weight: .bold))
            Text("Connect your Trakt account to browse your Watchlist and custom lists, and add movies directly from search results.")
                .foregroundStyle(Ink.muted)
                .fixedSize(horizontal: false, vertical: true)

            if model.hasTraktAuth {
                signedInCard
            } else {
                setupSection
            }

            if !error.isEmpty {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
            } else if model.traktNeedsReauth && !model.traktError.isEmpty {
                Text(model.traktError)
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
            }

            Divider()

            Text("Trakt Client ID and OAuth tokens are stored locally in Kodi Deck’s app data.")
                .font(.caption)
                .foregroundStyle(Ink.muted)

            HStack {
                if model.hasTraktAuth {
                    Button("Remove app keys") {
                        Task { await removeAllTraktData() }
                    }
                    .foregroundStyle(.orange)
                } else if PasswordStore.readTraktCredentials() != nil && !isAuthenticating {
                    Button("Clear saved keys") {
                        PasswordStore.saveTraktCredentials(nil)
                        clientID = ""
                        clientSecret = ""
                        redirectURI = TraktAppCredentials.defaultRedirectURI
                        showLegacySecret = false
                        error = ""
                    }
                }
                Spacer()
                Button("Close") {
                    cancelAuth()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .disabled(startingAuth || completingManual)

                if !model.hasTraktAuth && !isAuthenticating {
                    if !currentCredentials.clientSecret.isEmpty {
                        Button("Use Device Code") {
                            startDeviceSignIn()
                        }
                        .disabled(startingAuth || !currentCredentials.isValid)
                    }
                    Button(startingAuth ? "Starting…" : "Sign in with Trakt") {
                        startPKCESignIn()
                    }
                    .buttonStyle(AccentButton())
                    .keyboardShortcut(.defaultAction)
                    .disabled(startingAuth || !currentCredentials.isValid)
                }
            }
        }
        .padding(26)
        .frame(width: 520)
        .background(Ink.panel)
        .interactiveDismissDisabled(startingAuth || completingManual)
        .onAppear(perform: loadSavedCredentials)
        .onDisappear { cancelAuth() }
    }

    private var isAuthenticating: Bool {
        activePKCE != nil || activeCode != nil
    }

    private var currentCredentials: TraktAppCredentials {
        TraktAppCredentials(clientID: clientID, clientSecret: clientSecret, redirectURI: redirectURI)
    }

    private var signedInCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(Ink.mint)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(model.traktUsername.map { "Signed in as @\($0)" } ?? "Signed in to Trakt")
                            .font(.callout.weight(.semibold))
                        if model.traktIsVIP {
                            Text("VIP")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(Ink.base)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Ink.mint, in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    Text("\(model.watchlistMovies.count) in Watchlist · \(model.traktLists.count) custom \(model.traktLists.count == 1 ? "list" : "lists")")
                        .font(.caption)
                        .foregroundStyle(Ink.muted)
                }
                Spacer()
                Button("Sign out") {
                    Task { await model.signOutTrakt(clearCredentials: false) }
                }
            }
            .padding(13)
            .background(Ink.raised, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Ink.line))
        }
    }

    @ViewBuilder
    private var setupSection: some View {
        if let activePKCE {
            pkceCard(activePKCE)
        } else if let activeCode {
            deviceCodeCard(activeCode)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Create a Trakt API app with PKCE enabled and Redirect URI set to:")
                        .font(.caption)
                        .foregroundStyle(Ink.muted)
                    HStack(spacing: 8) {
                        Text(TraktAppCredentials.defaultRedirectURI)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Ink.raised, in: RoundedRectangle(cornerRadius: 5))
                        Button(copiedText == "uri" ? "Copied" : "Copy") {
                            copy(TraktAppCredentials.defaultRedirectURI, tag: "uri")
                        }
                        .controlSize(.small)
                        Link("Open trakt.tv/oauth/applications ↗", destination: URL(string: "https://trakt.tv/oauth/applications")!)
                            .font(.caption)
                    }
                    Text("Trakt PKCE apps only issue a Client ID — no Client Secret is required.")
                        .font(.caption)
                        .foregroundStyle(Ink.muted.opacity(0.85))
                }

                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                    GridRow {
                        Text("Client ID")
                        TextField("Paste Trakt Client ID", text: $clientID)
                    }
                    GridRow {
                        Text("Redirect URI")
                        TextField(TraktAppCredentials.defaultRedirectURI, text: $redirectURI)
                    }
                }
                .textFieldStyle(.roundedBorder)
                .disabled(startingAuth)

                DisclosureGroup("Legacy app with a Client Secret? (optional)", isExpanded: $showLegacySecret) {
                    VStack(alignment: .leading, spacing: 6) {
                        SecureField("Optional — leave empty for PKCE apps", text: $clientSecret)
                            .textFieldStyle(.roundedBorder)
                        Text("Only older non-PKCE Trakt apps have a Client Secret.")
                            .font(.caption)
                            .foregroundStyle(Ink.muted)
                    }
                    .padding(.top, 6)
                }
                .font(.caption)
                .foregroundStyle(Ink.muted)
            }
        }
    }

    private func pkceCard(_ challenge: TraktPKCEChallenge) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Finish signing in on Trakt")
                .font(.headline)

            if loopbackListening {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Approve Kodi Deck in your browser — it will connect automatically once Trakt redirects back.")
                        .font(.callout)
                        .foregroundStyle(Ink.muted)
                }
            } else {
                Text("Approve Kodi Deck in your browser, then paste the callback URL or authorization code below.")
                    .font(.callout)
                    .foregroundStyle(Ink.muted)
            }

            HStack(spacing: 10) {
                Button("Open Trakt Sign-In ↗") {
                    NSWorkspace.shared.open(challenge.authorizeURL)
                }
                .buttonStyle(AccentButton())
                .disabled(completingManual)

                Button(copiedText == "authURL" ? "Copied link" : "Copy link") {
                    copy(challenge.authorizeURL.absoluteString, tag: "authURL")
                }
                .disabled(completingManual)

                Spacer()
                Button("Cancel") {
                    cancelAuth()
                }
                .disabled(completingManual)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Manual fallback (if your browser did not redirect back automatically)")
                    .font(.caption)
                    .foregroundStyle(Ink.muted)
                HStack(spacing: 8) {
                    TextField("Paste redirect URL (?code=…) or code", text: $manualCallbackInput)
                        .textFieldStyle(.roundedBorder)
                        .disabled(completingManual)
                        .onSubmit { submitManualPKCE() }
                    Button(completingManual ? "Signing in…" : "Complete") {
                        submitManualPKCE()
                    }
                    .disabled(completingManual || manualCallbackInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(14)
        .background(Ink.raised, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line))
    }

    private func deviceCodeCard(_ code: TraktDeviceCode) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Authorize Kodi Deck on Trakt")
                .font(.headline)
            Text("Open Trakt’s activation page and enter this code to finish signing in:")
                .font(.callout)
                .foregroundStyle(Ink.muted)

            HStack(spacing: 12) {
                Text(code.userCode)
                    .font(.system(size: 26, weight: .bold, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(Ink.mint)
                    .textSelection(.enabled)
                Spacer()
                Button(copiedText == "device" ? "Copied" : "Copy code") {
                    copy(code.userCode, tag: "device")
                }
                Button("Open trakt.tv/activate ↗") {
                    copy(code.userCode, tag: "device")
                    NSWorkspace.shared.open(code.verificationURL)
                }
                .buttonStyle(AccentButton())
            }
            .padding(14)
            .background(Ink.base, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.line))

            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Waiting for approval on Trakt… (\(formattedRemainingTime))")
                    .font(.caption)
                    .foregroundStyle(Ink.muted)
                    .monospacedDigit()
                Spacer()
                Button("Cancel") {
                    cancelAuth()
                }
                .controlSize(.small)
            }
        }
        .padding(14)
        .background(Ink.raised, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line))
    }

    private var formattedRemainingTime: String {
        let clamped = max(secondsRemaining, 0)
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }

    private func copy(_ value: String, tag: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        copiedText = tag
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if copiedText == tag { copiedText = "" }
        }
    }

    private func loadSavedCredentials() {
        guard clientID.isEmpty, clientSecret.isEmpty,
              let saved = PasswordStore.readTraktCredentials() else { return }
        clientID = saved.clientID
        clientSecret = saved.clientSecret
        redirectURI = saved.redirectURI
        showLegacySecret = !saved.clientSecret.isEmpty
    }

    private func startPKCESignIn() {
        let creds = currentCredentials
        guard creds.isValid else {
            error = "Enter a valid Trakt Client ID and Redirect URI."
            return
        }
        cancelAuth()
        error = ""
        manualCallbackInput = ""
        startingAuth = true
        PasswordStore.saveTraktCredentials(creds)

        let authService = TraktAuthService(credentials: creds)
        authTask = Task {
            do {
                let challenge = try authService.makePKCEChallenge()
                activePKCE = challenge

                if creds.loopbackCallbackPort != nil {
                    do {
                        let server = try TraktLoopbackServer(redirectURI: creds.redirectURI, expectedState: challenge.state)
                        loopbackServer = server
                        try await server.start()
                        guard !Task.isCancelled else { return }
                        loopbackListening = true
                        startingAuth = false
                        NSWorkspace.shared.open(challenge.authorizeURL)

                        let code = try await server.waitForCode()
                        guard !Task.isCancelled else { return }
                        loopbackServer = nil
                        loopbackListening = false
                        completingManual = true
                        let session = try await authService.exchangeAuthorizationCode(code, codeVerifier: challenge.codeVerifier)
                        guard !Task.isCancelled else { return }
                        completingManual = false
                        activePKCE = nil
                        await model.completeTraktSignIn(credentials: creds, session: session)
                        return
                    } catch is CancellationError {
                        return
                    } catch {
                        loopbackServer?.stop()
                        loopbackServer = nil
                        loopbackListening = false
                        startingAuth = false
                        completingManual = false
                        if activePKCE != nil {
                            self.error = error.localizedDescription
                        }
                        return
                    }
                } else {
                    startingAuth = false
                    loopbackListening = false
                    NSWorkspace.shared.open(challenge.authorizeURL)
                }
            } catch is CancellationError {
                startingAuth = false
            } catch {
                startingAuth = false
                activePKCE = nil
                self.error = Self.describeError(error)
            }
        }
    }

    private func submitManualPKCE() {
        guard let challenge = activePKCE, !completingManual else { return }
        let creds = currentCredentials
        let rawInput = manualCallbackInput
        error = ""
        completingManual = true
        authTask?.cancel()
        authTask = nil
        loopbackServer?.stop()
        loopbackServer = nil
        loopbackListening = false

        let authService = TraktAuthService(credentials: creds)
        Task {
            defer { completingManual = false }
            do {
                let code = try TraktAuthService.extractAuthorizationCode(from: rawInput, expectedState: challenge.state)
                let session = try await authService.exchangeAuthorizationCode(code, codeVerifier: challenge.codeVerifier)
                activePKCE = nil
                manualCallbackInput = ""
                await model.completeTraktSignIn(credentials: creds, session: session)
            } catch {
                self.error = Self.describeError(error)
            }
        }
    }

    private func startDeviceSignIn() {
        let creds = currentCredentials
        guard creds.isValid, !creds.clientSecret.isEmpty else {
            error = "Device Code sign-in requires a Client ID and Client Secret."
            return
        }
        cancelAuth()
        error = ""
        startingAuth = true
        PasswordStore.saveTraktCredentials(creds)

        let authService = TraktAuthService(credentials: creds)
        authTask = Task {
            do {
                let code = try await authService.startDeviceAuth()
                guard !Task.isCancelled else { return }
                startingAuth = false
                activeCode = code
                secondsRemaining = code.expiresIn

                let deadline = Date().addingTimeInterval(TimeInterval(code.expiresIn))
                var intervalSeconds = max(code.interval, 1)

                while !Task.isCancelled && Date() < deadline {
                    let sleepDuration = min(TimeInterval(intervalSeconds), max(deadline.timeIntervalSinceNow, 0))
                    if sleepDuration > 0 {
                        let iterations = max(Int(ceil(sleepDuration)), 1)
                        for _ in 0..<iterations {
                            guard !Task.isCancelled else { return }
                            try await Task.sleep(nanoseconds: 1_000_000_000)
                            secondsRemaining = max(Int(ceil(deadline.timeIntervalSinceNow)), 0)
                            if Date() >= deadline { break }
                        }
                    }

                    guard !Task.isCancelled else { return }
                    switch try await authService.pollDeviceToken(deviceCode: code.deviceCode) {
                    case .pending:
                        continue
                    case .slowDown(let retryAfter):
                        intervalSeconds = max(intervalSeconds + 5, retryAfter ?? intervalSeconds + 5)
                    case .authorized(let session):
                        activeCode = nil
                        await model.completeTraktSignIn(credentials: creds, session: session)
                        return
                    }
                }

                if !Task.isCancelled {
                    activeCode = nil
                    error = "The Trakt activation code expired. Try again."
                }
            } catch is CancellationError {
                startingAuth = false
                activeCode = nil
            } catch {
                startingAuth = false
                activeCode = nil
                self.error = Self.describeError(error)
            }
        }
    }

    private static func describeError(_ error: Error) -> String {
        if let urlError = error as? URLError {
            return "Could not reach Trakt (\(urlError.localizedDescription)). Check your internet connection."
        }
        return error.localizedDescription
    }

    private func cancelAuth() {
        authTask?.cancel()
        authTask = nil
        loopbackServer?.stop()
        loopbackServer = nil
        loopbackListening = false
        startingAuth = false
        completingManual = false
        activePKCE = nil
        activeCode = nil
    }

    private func removeAllTraktData() async {
        cancelAuth()
        await model.signOutTrakt(clearCredentials: true)
        clientID = ""
        clientSecret = ""
        redirectURI = TraktAppCredentials.defaultRedirectURI
        showLegacySecret = false
        error = ""
    }
}

struct NewTraktListSheet: View {
    @ObservedObject var model: DeckModel
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var description = ""
    @State private var privacy: TraktListPrivacy = .privateList
    @State private var creating = false
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New Trakt list").font(.system(size: 24, weight: .bold))
            if let pendingMovie = model.pendingListMovie {
                Text("Create a custom Trakt list and add “\(pendingMovie.displayTitle)” to it.")
                    .foregroundStyle(Ink.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Create a custom personal list on your Trakt account.")
                    .foregroundStyle(Ink.muted)
            }

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    Text("Name")
                    TextField("Weekend Watchlist", text: $name)
                }
                GridRow {
                    Text("Description")
                    TextField("Optional notes", text: $description)
                }
                GridRow {
                    Text("Privacy")
                    Picker("Privacy", selection: $privacy) {
                        ForEach(TraktListPrivacy.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }
            }
            .textFieldStyle(.roundedBorder)
            .disabled(creating)

            if !error.isEmpty {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    model.pendingListMovie = nil
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .disabled(creating)

                Button(creating ? "Creating…" : "Create list") {
                    Task {
                        creating = true
                        error = ""
                        defer { creating = false }
                        do {
                            try await model.createTraktList(name: name, description: description, privacy: privacy)
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
                .buttonStyle(AccentButton())
                .keyboardShortcut(.defaultAction)
                .disabled(creating || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(26)
        .frame(width: 440)
        .background(Ink.panel)
        .interactiveDismissDisabled(creating)
        .onDisappear {
            if !creating {
                model.pendingListMovie = nil
            }
        }
    }
}
