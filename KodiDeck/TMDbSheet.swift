import SwiftUI

struct TMDbSheet: View {
    @ObservedObject var model: DeckModel
    @Environment(\.dismiss) private var dismiss
    @State private var credential = ""
    @State private var saving = false
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("The Movie Database").font(.system(size: 27, weight: .bold))
            Text("Add a free TMDb API key or Read Access Token to display poster art, ratings, runtime, genres, and cast in search results.")
                .foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)

            if model.hasTMDbKey {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(Ink.mint)
                    Text("A TMDb key or token is currently saved in Kodi Deck’s app data.")
                        .font(.callout)
                    Spacer()
                    Button("Remove") {
                        model.clearTMDbCredential()
                        error = ""
                    }
                    .disabled(saving)
                }
                .padding(12)
                .background(Ink.raised, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.line))
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(model.hasTMDbKey ? "Replace key or token" : "API key or Read Access Token")
                    .font(.callout.weight(.medium))
                SecureField("Paste TMDb API key (v3) or Bearer token", text: $credential)
                    .textFieldStyle(.roundedBorder)
                    .disabled(saving)
                Text("Either your 32-character v3 API Key or your longer API Read Access Token works. Stored locally in Kodi Deck’s app data.")
                    .font(.caption).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
            }

            Link("Get a free API key on themoviedb.org ↗", destination: URL(string: "https://www.themoviedb.org/settings/api")!)

            if !error.isEmpty {
                Text(error).font(.callout).foregroundStyle(.orange).textSelection(.enabled)
            }

            Divider()

            Text("This product uses the TMDB API but is not endorsed or certified by TMDB.")
                .font(.caption).foregroundStyle(Ink.muted)

            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(saving)
                Button(saving ? "Verifying…" : "Verify & Save") {
                    Task {
                        saving = true
                        error = ""
                        defer { saving = false }
                        do {
                            try await model.saveTMDbCredential(credential)
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
                .buttonStyle(AccentButton())
                .keyboardShortcut(.defaultAction)
                .disabled(saving || credential.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(26)
        .frame(width: 470)
        .background(Ink.panel)
        .interactiveDismissDisabled(saving)
    }
}
