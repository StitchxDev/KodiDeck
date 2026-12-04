<div align="center">

<img src="docs/icon.png" width="104" height="104" alt="Kodi Deck app icon" />

# Kodi Deck

**A native macOS SwiftUI remote for Kodi** — search **POV**, **Umbrella**, **Red Light**, and **Fen Light** with TMDb artwork, manage your **Trakt** Watchlist and custom lists, and drive the source picker on your TV.

<p>
  <a href="https://github.com/StitchxDev/KodiDeck/releases/latest"><img src="https://img.shields.io/github/v/release/StitchxDev/KodiDeck?style=flat-square&label=release&labelColor=131416&color=C2F58C" alt="Latest Release" /></a>
  <a href="https://github.com/StitchxDev/KodiDeck/actions/workflows/release.yml"><img src="https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fapi.github.com%2Frepos%2FStitchxDev%2FKodiDeck%2Factions%2Fworkflows%2Frelease.yml%2Fruns%3Fper_page%3D1&query=%24.workflow_runs%5B0%5D.conclusion&label=build&style=flat-square&logo=github&color=2EA043&labelColor=131416" alt="Build Status" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/StitchxDev/KodiDeck?style=flat-square&label=license&color=24272E&labelColor=131416" alt="MIT License" /></a>
  <a href="https://github.com/StitchxDev/KodiDeck/stargazers"><img src="https://img.shields.io/github/stars/StitchxDev/KodiDeck?style=flat-square&color=24272E&labelColor=131416" alt="GitHub Stars" /></a>
</p>
<p>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-24272E?style=flat-square&logo=apple&logoColor=white&labelColor=131416" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift-5-24272E?style=flat-square&logo=swift&logoColor=F05138&labelColor=131416" alt="Swift 5" />
  <img src="https://img.shields.io/badge/Dependencies-Zero-24272E?style=flat-square&labelColor=131416" alt="Zero Dependencies" />
  <img src="https://img.shields.io/badge/Kodi-JSON--RPC%202.0-24272E?style=flat-square&logo=kodi&logoColor=17B2E7&labelColor=131416" alt="Kodi JSON-RPC 2.0" />
  <img src="https://img.shields.io/badge/Artwork-TMDB%20API%20v3-24272E?style=flat-square&logo=themoviedatabase&logoColor=01D277&labelColor=131416" alt="TMDB API v3" />
  <img src="https://img.shields.io/badge/Lists-Trakt%20API%20v2-24272E?style=flat-square&logo=trakt&logoColor=ED1C24&labelColor=131416" alt="Trakt API v2" />
</p>

[Features](#features) · [How It Works](#how-it-works) · [Setup](#setup) · [Add-ons](#search-and-source-selection) · [Trakt](#trakt-watchlist-and-lists) · [TMDb](#tmdb-artwork-and-info) · [Controls](#remote-controls) · [Build & Tests](#build-and-tests) · [Credits](#credits)

</div>

---

Kodi Deck talks directly to Kodi’s JSON-RPC server over HTTP or HTTPS from your Mac. Search enabled add-ons for movies and TV shows, inspect ratings, cast, and cover art, and save titles to your **Trakt** Watchlist or custom lists. Click **Select sources** for a movie or **Open on TV** to browse a show’s episodes in Kodi, then use the on-screen D-pad or keyboard shortcuts.

## Features

<table>
  <tr>
    <td width="50%" valign="top">
      <strong>Bonjour &amp; Flexible Connections</strong><br />
      Automatically discovers Kodi instances advertising <code>_xbmc-jsonrpc-h._tcp</code> on your LAN and resolves IPv4 + HTTP port, or connects via manual IP, hostname, or HTTPS reverse proxy.
    </td>
    <td width="50%" valign="top">
      <strong>Movie and TV Show Search</strong><br />
      Queries <strong>POV</strong>, <strong>Umbrella</strong>, <strong>Red Light</strong>, and <strong>Fen Light</strong> directly over JSON-RPC using the provider accounts already configured in Kodi.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>TV Source Picker &amp; Live Focus</strong><br />
      Triggers <code>Player.Open</code> with preserved add-on identifiers via <strong>Select sources</strong>, falls back to <strong>Browse on TV</strong>, and tracks active Kodi focus in <strong>On the TV</strong>.
    </td>
    <td width="50%" valign="top">
      <strong>TMDb Artwork &amp; Rich Details</strong><br />
      Concurrently enriches results (6 in flight) with posters, backdrops, ratings, certifications, runtime, genres, director, and cast—cached in memory and on disk.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>Trakt Watchlist &amp; Custom Lists</strong><br />
      Connect Trakt via OAuth PKCE sign-in (no client secret required) to browse your Watchlist and custom lists, create new lists, toggle Watchlist or list membership right from search results, and launch sources on Kodi.
    </td>
    <td width="50%" valign="top">
      <strong>Pure Native SwiftUI</strong><br />
      Built exclusively on Apple system frameworks for macOS 14.0+ with zero Swift Package dependencies, local <code>UserDefaults</code> storage, and ad-hoc Xcode signing.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>Full Remote &amp; Keyboard Control</strong><br />
      Includes a D-pad, playback and volume controls, subtitle/audio toggles, <strong>Type on TV</strong> text entry, and global <kbd>⌥</kbd> <kbd>⌘</kbd> navigation shortcuts.
    </td>
    <td width="50%" valign="top">
      <strong>TMDb Enrichment Across Views</strong><br />
      Works seamlessly across search results, your Trakt Watchlist, and custom lists—reusing cached metadata and artwork in memory and on disk.
    </td>
  </tr>
</table>

## How it works

```mermaid
flowchart LR
    Discovery["Bonjour LAN (_xbmc-jsonrpc-h._tcp)"] -.->|"Resolves IPv4 & port"| App["Kodi Deck (macOS)"]
    App -->|"Files.GetDirectory · Player.Open · Input.*"| Kodi["Kodi JSON-RPC 2.0 (TV)"]
    Kodi -->|"Directory & source picker"| Addons["POV · Umbrella · Red Light · Fen Light"]
    Kodi -.->|"XBMC.GetInfoLabels (3s poll)"| App
    App -->|"6 concurrent lookups"| TMDb["TMDb API v3 (Posters & Details)"]
    App <-->|"OAuth PKCE · Watchlist · Lists"| Trakt["Trakt API v2"]
```

## Setup

### 1. Enable HTTP control in Kodi

On the device running Kodi:

1. Open **Settings → Services → Control** and enable **Allow remote control via HTTP**.
2. Set a **Username** and **Password**, and note the HTTP **Port** (commonly `8080` or `8081`).
3. *(Optional, for auto-discovery)* Enable **Announce services to other systems** under **Settings → Services → General**.
4. Note the device’s LAN IP under **Settings → System information → Network** ([Kodi control settings](https://kodi.wiki/view/Settings/Services/Control)).

### 2. Install or build on macOS

Requires **macOS 14.0+** (Apple Silicon & Intel Universal build).

- **Option A — Download Release (`.dmg` or `.pkg`):** Grab `Kodi-Deck-*.dmg` (drag `Kodi Deck.app` to Applications) or `Kodi-Deck-*.pkg` (installer) from [Releases](https://github.com/StitchxDev/KodiDeck/releases/latest).

**Opening Kodi Deck for the first time**

1. Open **Kodi Deck** from **Applications**. If macOS says Apple could not verify it, dismiss the alert.
2. Go to **System Settings → Privacy & Security** and scroll down to **Security**. On macOS 27, click **Open** there to see **Open Anyway**. On earlier versions, look for **Open Anyway** beside Kodi Deck.
3. Choose **Open Anyway** and confirm when prompted. macOS remembers your choice for this copy.

If macOS blocks the PKG itself, follow the same steps for the installer first. If the button is missing, try opening the same item again and check Security within about an hour. On a managed Mac, ask your administrator. On a personal Mac, building from source is another option. [Apple Support](https://support.apple.com/en-us/102445)

- **Option B — Xcode (16+):** Clone `https://github.com/StitchxDev/KodiDeck.git`, open `Kodi Deck.xcodeproj`, select **My Mac**, and run the **Kodi Deck** scheme.
- **Option C — Terminal Release Build:** Build and copy `Kodi Deck.app` straight to `/Applications`:

```sh
git clone https://github.com/StitchxDev/KodiDeck.git
cd KodiDeck
xcodebuild -project "Kodi Deck.xcodeproj" -scheme "Kodi Deck" -configuration Release -derivedDataPath /tmp/kodi-deck-build build
ditto "/tmp/kodi-deck-build/Build/Products/Release/Kodi Deck.app" "/Applications/Kodi Deck.app"
```

> [!NOTE]
> The Xcode target uses local ad-hoc signing (`Sign to Run Locally`), so it builds without a paid Apple Developer account.
>
> - **Local Network permission after rebuilds:** If local connections fail with an offline/local-network error after rebuilding, toggle **Kodi Deck** off and back on under **System Settings → Privacy & Security → Local Network**.

### 3. Connect from Kodi Deck

1. Open **Kodi Deck** and click **Set up connection** (or press <kbd>⌘</kbd> <kbd>,</kbd>).
2. Pick your Kodi instance from the Bonjour dropdown—or choose **Enter an address manually…** and enter:
   - `192.168.8.50:8080` (LAN IP + port)
   - `kodi.local` (bare hostname, defaults to `:8080`)
   - `https://kodi.example/private/jsonrpc` (HTTPS reverse-proxy URL)
3. Enter your Kodi HTTP username and password and click **Connect**.

> [!IMPORTANT]
> Credentials and connection settings are stored locally in Kodi Deck’s app preferences (`UserDefaults`), not in macOS Keychain. Keep Kodi’s HTTP port private behind your LAN or VPN tunnel rather than exposing it directly to the public internet.

<details>
<summary><strong>Networking guide: GL.iNet Flint, WireGuard, or Tailscale</strong></summary>

- **Same main LAN:** Bonjour discovery works on a GL.iNet Flint’s main LAN even when devices use separate outbound WireGuard policies, provided guest Wi-Fi and client isolation are off. If a VPN client on your Mac intercepts `.local` mDNS or blocks LAN routes, enter the Kodi device’s LAN IP directly (for example `192.168.8.50:8080`) or allow LAN traffic in your VPN client ([GL.iNet client isolation docs](https://docs.gl-inet.com/router/en/4/interface_guide/clients/)).
- **Separate subnet or away from home:** Route privately back to the Flint LAN—for example **VPN → WireGuard Server** on the Flint with **Allow Remote Access to the LAN Subnet** enabled, or a Tailscale subnet router on the Flint LAN—and connect using Kodi’s reserved LAN IP ([GL.iNet WireGuard server](https://docs.gl-inet.com/router/en/4/tutorials/wireguard_server/) · [Tailscale subnet routers](https://tailscale.com/docs/features/subnet-routers)).

</details>

## Search and source selection

Choose **Movies** or **TV Shows**, select an enabled Kodi video add-on, enter a title, and press <kbd>↩</kbd>. Switching the search type or add-on re-runs the current query using the provider accounts already configured in Kodi.

| Add-on | Kodi Plugin ID | Source-Selection Route | Maintainer / Repo |
| :--- | :--- | :--- | :--- |
| **POV** | `plugin.video.pov` | `play_media` (`autoplay=false`) | [kodifitzwell](https://github.com/kodifitzwell) |
| **Umbrella** | `plugin.video.umbrella` | `play` (`select=0`) | [umbrellaplug](https://github.com/umbrellaplug/umbrellaplug.github.io) |
| **Red Light** | `plugin.video.redlight` | `playback.media` (`autoplay=false`) | [The-Red-Wizard](https://github.com/The-Red-Wizard/TheRedWizard) |
| **Fen Light** | `plugin.video.fenlight` | `playback.media` (`autoplay=false`) | Tikipeter / [FenlightAnonyMouse](https://github.com/FenlightAnonyMouse/FenlightAnonyMouse.github.io) |

- **Select sources:** Calls `Player.Open` with the add-on’s original item parameters, TMDb/IMDb IDs, and metadata preserved.
- **Open on TV:** Opens a TV show’s seasons or episodes in Kodi so you can choose an episode with the remote.
- **Browse on TV:** Some add-on versions use custom dialogs or block external playback routes; click **Browse on TV** to open the search directly inside Kodi (`GUI.ActivateWindow`) and pick the title on screen ([Player route definitions](https://github.com/Addonniss/tmdb_helperplayers) · [Kodi JSON-RPC API](https://kodi.wiki/view/JSON-RPC_API)).
- **On the TV:** Polls `XBMC.GetInfoLabels` every 3 seconds (`System.CurrentWindow`, `System.CurrentControl`, `ListItem.Label`) so you can follow Kodi menus from your Mac.

## Trakt watchlist and lists

Connect your Trakt account to browse movies and TV shows in your Watchlist and personal lists.

1. Create a free API application at [trakt.tv/oauth/applications](https://trakt.tv/oauth/applications) with **Sign users in with PKCE** enabled and **Redirect URI** set to `http://127.0.0.1:43829/callback`.
2. Click **Connect Trakt** in the top bar (or press <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>T</kbd>) and paste your **Client ID** (PKCE apps do not issue a Client Secret; legacy apps with a Client Secret are also supported under the optional secret section).
3. Click **Sign in with Trakt** and approve Kodi Deck in your browser—Kodi Deck captures the localhost callback automatically (or accepts a pasted redirect URL/code as fallback).

Once signed in:
- **Search results and details** for movies and TV shows offer a **Watchlist** bookmark and an **Add to list** menu with membership checkmarks and a **New list…** option.
- **Watchlist & Lists tabs:** Filter, inspect, or remove saved titles and create new lists. Use **Select sources** for a movie or **Open on TV** for a show in your chosen Kodi add-on.
- **Automatic token rotation:** Access and refresh tokens are stored locally in `UserDefaults` and refreshed automatically via `auth.trakt.tv`.

## TMDb artwork and info

Kodi add-on directory results don’t always supply full metadata or artwork over JSON-RPC. Add an optional free TMDb credential to load posters, backdrops, ratings, certifications, runtime, genres, director, and cast:

1. Generate a free credential at [themoviedb.org/settings/api](https://www.themoviedb.org/settings/api).
2. Click **Add TMDb key** in the top bar (or press <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>,</kbd>) and paste either your **API Key (v3)** or **API Read Access Token** (`Bearer`).
3. Click **Verify & Save**.

### Enrichment pipeline

Results are enriched up to **6 concurrent requests** at a time, cached in memory (`TMDbCache`) for the session alongside an image cache (`200` images in `NSCache`; `32 MB` memory / `120 MB` disk `URLCache`), and resolved in order:

| Priority | Source / Strategy | Endpoint | Notes |
| :---: | :--- | :--- | :--- |
| **1** | Direct TMDb ID from add-on row | `/3/movie/{id}` or `/3/tv/{id}` | Fetches localized details, credits, and content ratings |
| **2** | IMDb ID fallback (`tt…`) | `/3/find/{imdb_id}?external_source=imdb_id` | Resolves the TMDb ID for the selected media type |
| **3** | Title and year search | `/3/search/movie` or `/3/search/tv` | Strips trailing year hints and retries without a year if needed |

- If a localized synopsis is empty, Kodi Deck automatically falls back to `en-US` overview text and retries HTTP `429` rate limits using `Retry-After`.
- Clicking a poster, title, or info button opens the detail sheet with artwork, synopsis, credits, and links to **TMDb**, **IMDb**, and **Trakt** when available.
- Search and opening titles on the TV work without a TMDb credential. Kodi Deck can still show TMDb artwork supplied directly by Kodi.

*This product uses the TMDB API but is not endorsed or certified by TMDB.*

## Remote controls

The right sidebar drives Kodi’s navigation, playback, text entry, and status readout:

| Group | Controls | JSON-RPC Methods |
| :--- | :--- | :--- |
| **Navigation** | Up, Down, Left, Right, OK, Back, Home, Context Menu | `Input.Up/Down/Left/Right/Select/Back/Home/ContextMenu` |
| **Playback & Volume** | Seek back/forward, Play/Pause, Stop, Volume up/down, Mute | `Input.ExecuteAction`, `Application.SetMute` |
| **More Controls (`⋯`)** | Kodi info, On-screen display, Toggle/Next subtitle, Next audio track, Open selected add-on | `Input.Info`, `Input.ShowOSD`, `Input.ExecuteAction`, `Addons.ExecuteAddon` |
| **Type on TV** | Send text directly to an open Kodi on-screen keyboard | `Input.SendText` (`done: true`) |
| **On the TV** | Live readout of Kodi window, focused control, and selected item | `XBMC.GetInfoLabels` |

### Keyboard shortcuts

| Action | Shortcut |
| :--- | :--- |
| Navigate Up / Down / Left / Right | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>↑</kbd> &nbsp; <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>↓</kbd> &nbsp; <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>←</kbd> &nbsp; <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>→</kbd> |
| Select (OK) | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>↩</kbd> |
| Back | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>⌫</kbd> |
| Run title search / Send TV text *(in input field)* | <kbd>↩</kbd> |
| Connection settings | <kbd>⌘</kbd> <kbd>,</kbd> |
| TMDb settings | <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>,</kbd> |
| Trakt account | <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>T</kbd> |

## Build and tests

| Property | Value |
| :--- | :--- |
| **Platform** | macOS 14.0+ |
| **Language & UI** | Swift 5 · SwiftUI |
| **Dependencies** | None (Apple system frameworks only) |
| **Bundle ID & Signing** | `io.kodideck.remote` · Ad-hoc (`Sign to Run Locally`) |

The four test suites run standalone via `swiftc` using in-memory `URLProtocol` HTTP fixtures and isolated `UserDefaults` domains—no Kodi hardware or live network required:

```sh
# JSON-RPC client, add-on route parsing, and local credential storage
swiftc KodiDeck/Addons.swift KodiDeck/Connection.swift KodiDeck/KodiClient.swift KodiDeck/TMDbClient.swift Tests/RemoteChecks.swift -o /tmp/kodi-deck-checks && /tmp/kodi-deck-checks

# Bonjour service parsing, IPv4 resolution, and stale-event filtering
swiftc KodiDeck/KodiDiscovery.swift Tests/DiscoveryChecks.swift -o /tmp/kodi-discovery-checks && /tmp/kodi-discovery-checks

# TMDb auth detection, credits/certification parsing, language fallback, and cache hits
swiftc KodiDeck/Addons.swift KodiDeck/KodiClient.swift KodiDeck/TMDbClient.swift Tests/TMDbChecks.swift -o /tmp/kodi-tmdb-checks && /tmp/kodi-tmdb-checks

# Trakt storage, OAuth PKCE & device flows, loopback callback, refresh, pagination, matching, and mutations
swiftc KodiDeck/Addons.swift KodiDeck/Connection.swift KodiDeck/KodiClient.swift KodiDeck/TMDbClient.swift KodiDeck/TraktClient.swift Tests/TraktChecks.swift -o /tmp/kodi-trakt-checks && /tmp/kodi-trakt-checks
```

<details>
<summary><strong>Project layout</strong></summary>

```text
├── KodiDeck/
│   ├── KodiDeckApp.swift       Main window, tab navigation, search panel, menu commands, Ink theme
│   ├── DeckModel.swift         App state, search lifecycle, Trakt sync/actions, concurrent TMDb enrichment
│   ├── Addons.swift            Add-on routes, Movie model, Kodi image:// unwrapping
│   ├── KodiClient.swift        Kodi JSON-RPC client & URL normalization
│   ├── KodiDiscovery.swift     Bonjour discovery & LAN IPv4 resolution
│   ├── Connection.swift        Local credential & Trakt session storage (UserDefaults)
│   ├── ConnectionSheet.swift   Kodi connection & device picker sheet
│   ├── TMDbClient.swift        TMDb v3 API client, lookup cascade, actor cache
│   ├── TMDbImage.swift         In-memory/disk artwork cache & async image view
│   ├── TMDbSheet.swift         TMDb API key/token verification & settings sheet
│   ├── TraktClient.swift       Trakt v2 API client, OAuth PKCE/device auth, loopback listener, token refresh
│   ├── TraktSheet.swift        Trakt PKCE/device sign-in & new custom list creation sheets
│   ├── TraktViews.swift        Watchlist and Trakt custom lists browser views
│   ├── MovieResultViews.swift  Search/list result rows, Trakt actions & movie detail sheet
│   ├── RemoteView.swift        D-pad, playback controls, keyboard text input
│   ├── AppLogo.png             In-app header logo asset
│   └── AppIcon.icns            macOS application icon bundle
├── Tests/
│   ├── RemoteChecks.swift      JSON-RPC, add-on URLs, and app-data storage tests
│   ├── DiscoveryChecks.swift   Bonjour parsing, IPv4 resolution, stale-event tests
│   ├── TMDbChecks.swift        Auth, credits/certs parsing, language fallback, cache tests
│   └── TraktChecks.swift       Trakt storage, OAuth PKCE/device flows, loopback, refresh, pagination & mutations
├── .github/workflows/
│   └── release.yml             CI test, Universal build, DMG/PKG & GitHub Release workflow
├── docs/
│   └── icon.png                App icon preview rendered in README
├── Info.plist                  App metadata, bundle version, Bonjour & ATS rules
├── LICENSE                     MIT License
└── Kodi Deck.xcodeproj         Xcode project configuration
```

</details>

## Credits

Kodi Deck does **not** bundle any third-party add-ons; it queries add-ons already installed on your Kodi instance via JSON-RPC.

| Component | Attribution |
| :--- | :--- |
| **POV** (`plugin.video.pov`) | [kodifitzwell](https://github.com/kodifitzwell) |
| **Umbrella** (`plugin.video.umbrella`) | [umbrellaplug](https://github.com/umbrellaplug/umbrellaplug.github.io) |
| **Red Light** (`plugin.video.redlight`) | [The-Red-Wizard](https://github.com/The-Red-Wizard/TheRedWizard) |
| **Fen Light** (`plugin.video.fenlight`) | Originally by Tikipeter · community continuation by [FenlightAnonyMouse](https://github.com/FenlightAnonyMouse/FenlightAnonyMouse.github.io) |
| **Player route definitions** | [Addonniss/tmdb_helperplayers](https://github.com/Addonniss/tmdb_helperplayers) |
| **Movie metadata & artwork** | [The Movie Database (TMDB)](https://www.themoviedb.org/) *(uses the TMDB API; not endorsed or certified by TMDB)* |
| **Watchlist & custom lists** | [Trakt](https://trakt.tv/) *(uses the Trakt API v2)* |
| **Kodi protocol** | [Kodi JSON-RPC API](https://kodi.wiki/view/JSON-RPC_API) |
