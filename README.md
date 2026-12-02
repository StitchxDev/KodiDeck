<div align="center">

<img src="docs/icon.png" width="96" height="96" alt="Kodi Deck icon" />

# Kodi Deck

A macOS SwiftUI remote for Kodi—search POV, Umbrella, Red Light, and Fen Light with TMDb artwork and drive the source picker on your TV.

![macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-18191D?style=flat-square&logo=apple&logoColor=white)
![Swift 5](https://img.shields.io/badge/Swift-5-18191D?style=flat-square&logo=swift&logoColor=F05138)
![Zero Dependencies](https://img.shields.io/badge/Dependencies-0-18191D?style=flat-square)
![Kodi JSON-RPC 2.0](https://img.shields.io/badge/Kodi-JSON--RPC%202.0-18191D?style=flat-square&logo=kodi&logoColor=17B2E7)
![TMDB API v3](https://img.shields.io/badge/Artwork-TMDB%20API-18191D?style=flat-square&logo=themoviedatabase&logoColor=01D277)

[Setup](#setup) · [Search & Add-ons](#search-and-source-selection) · [TMDb Artwork](#tmdb-artwork-and-info) · [Controls](#remote-controls) · [Credits](#credits) · [Build & Tests](#build-and-tests)

</div>

---

Kodi Deck talks directly to Kodi’s JSON-RPC server over HTTP or HTTPS from your Mac. You search a movie in your enabled add-on, check its details and cover art, and click **Select sources** to open the stream picker on the TV—then use the on-screen D-pad or keyboard shortcuts to choose a source and control playback.

## Setup

### 1. Enable HTTP control in Kodi

On the device running Kodi:

1. Open **Settings → Services → Control** and turn on **Allow remote control via HTTP**.
2. Set a username and password and note the HTTP port (usually `8080` or `8081`).
3. *(Optional, for automatic discovery)* Turn on **Announce services to other systems** under **Settings → Services → General**.
4. Note the device’s LAN IP under **Settings → System information → Network**. ([Kodi control settings](https://kodi.wiki/view/Settings/Services/Control))

### 2. Build and run on your Mac

Clone the repo and open **Kodi Deck.xcodeproj** in Xcode 16 or later, select **My Mac**, and run the **Kodi Deck** scheme. Or build a Release bundle from Terminal and copy it to `/Applications`:

```sh
xcodebuild -project "Kodi Deck.xcodeproj" -scheme "Kodi Deck" -configuration Release -derivedDataPath /tmp/kodi-deck-build build
ditto "/tmp/kodi-deck-build/Build/Products/Release/Kodi Deck.app" "/Applications/Kodi Deck.app"
```

> [!NOTE]
> The Xcode target uses local ad-hoc signing (`Sign to Run Locally`), so it builds without a paid Apple Developer account. If macOS shows a verification dialog on first launch, open **System Settings → Privacy & Security** and click **Open Anyway**. If you rebuild the app and local connections fail with an offline/local-network error, toggle **Kodi Deck** off and back on under **System Settings → Privacy & Security → Local Network**.

### 3. Connect from Kodi Deck

1. Open **Kodi Deck** and click **Set up connection** (or press `⌘,`).
2. Pick your Kodi instance from the Bonjour dropdown—Kodi Deck resolves the device’s LAN IPv4 address and HTTP port automatically when available—or choose **Enter an address manually…** (`192.168.8.50:8080`, bare hostname defaulting to `:8080`, or an HTTPS reverse-proxy URL such as `https://kodi.example/private/jsonrpc`).
3. Enter your Kodi HTTP username and password and click **Connect**.

Credentials and host settings are stored locally in Kodi Deck’s app preferences (`UserDefaults`), not in macOS Keychain.

<details>
<summary>Connecting across a GL.iNet Flint, WireGuard, or Tailscale</summary>

- **Same main LAN:** Bonjour discovery works on the Flint’s main LAN even when devices have separate outbound WireGuard policies, as long as guest Wi-Fi or client isolation is off. If a separate VPN client on your Mac intercepts `.local` mDNS or blocks LAN routes, enter the Kodi device’s LAN IP directly (for example `192.168.8.50:8080`) or allow LAN traffic in your VPN client. ([GL.iNet client list & isolation](https://docs.gl-inet.com/router/en/4/interface_guide/clients/))
- **Mac on a separate subnet or away from home:** Use a private route back to the Flint LAN (for example **VPN → WireGuard Server** on the Flint with **Allow Remote Access to the LAN Subnet** enabled, or a Tailscale subnet router on the Flint LAN) and enter the Kodi device’s reserved LAN IP in Kodi Deck. Keep Kodi’s HTTP port private behind the tunnel rather than forwarding it to the public internet. ([GL.iNet WireGuard server](https://docs.gl-inet.com/router/en/4/tutorials/wireguard_server/) · [Tailscale subnet routers](https://tailscale.com/docs/features/subnet-routers))

</details>

## Search and source selection

Pick one of your enabled Kodi video add-ons (**POV**, **Umbrella**, **Red Light**, or **Fen Light**), enter a movie title, and press Return. Switching add-ons re-runs the active search against the new add-on using the provider accounts already configured in Kodi.

| Add-on | Kodi ID | Source-selection request | Maintainer / Repo |
| --- | --- | --- | --- |
| POV | `plugin.video.pov` | `play_media` with `autoplay=false` | [kodifitzwell](https://github.com/kodifitzwell) |
| Umbrella | `plugin.video.umbrella` | `play` with `select=0` | [umbrellaplug](https://github.com/umbrellaplug/umbrellaplug.github.io) |
| Red Light | `plugin.video.redlight` | `playback.media` with `autoplay=false` | [The-Red-Wizard](https://github.com/The-Red-Wizard/TheRedWizard) |
| Fen Light | `plugin.video.fenlight` | `playback.media` with `autoplay=false` | Tikipeter / [FenlightAnonyMouse](https://github.com/FenlightAnonyMouse/FenlightAnonyMouse.github.io) |

Choosing **Select sources** sends `Player.Open` with the add-on’s original identifiers and metadata preserved. The **On the TV** readout polls Kodi’s active window, control, and focused item label so you can follow menus while navigating.

Some add-on versions use custom dialogs or block external playback routes; click **Browse on TV** to open the search directly inside Kodi and pick the movie from the TV menu. ([Player definitions](https://github.com/Addonniss/tmdb_helperplayers) · [Kodi JSON-RPC reference](https://kodi.wiki/view/JSON-RPC_API))

## TMDb artwork and info

Kodi add-on directory results don’t always include full metadata or cover art over JSON-RPC. To pull posters, backdrops, ratings, runtime, genres, certifications, director, and cast:

1. Generate a free key from [themoviedb.org/settings/api](https://www.themoviedb.org/settings/api).
2. Click **Add TMDb key** in the top bar (or press `⇧⌘,`) and paste either your **API Key (v3)** or **API Read Access Token** (`Bearer`).
3. Click **Verify & Save**.

For each search result, Kodi Deck looks up metadata concurrently (up to 6 at a time, cached in memory for the session) using this order:

1. Direct TMDb movie ID from the add-on row (`/3/movie/{id}`)
2. IMDb ID fallback (`/3/find/{imdb_id}?external_source=imdb_id`)
3. Title and release year search (`/3/search/movie`, retrying without year if needed)

Clicking any poster, title, or info icon opens a detail sheet with a backdrop header, full synopsis, credits, and direct TMDb/IMDb links. Search and **Select sources** still work normally if no TMDb credential is configured.

*This product uses the TMDB API but is not endorsed or certified by TMDB.*

## Remote controls

The right sidebar drives Kodi’s input and playback actions (`Input.*`, `Input.ExecuteAction`, `Input.SendText`, `Application.SetMute`):

- **Navigation:** Up, Down, Left, Right, OK (`Input.Select`), Back, Home, and Context Menu.
- **Playback:** Seek back/forward, Play/Pause, Stop, Volume up/down, and Mute.
- **More controls (`⋯`):** Kodi info, On-screen display, Toggle/Next subtitle, Next audio track, and Open selected add-on.
- **Type on TV:** Sends text straight to an open Kodi on-screen keyboard.

### Keyboard shortcuts

| Action | Shortcut |
| --- | --- |
| Up / Down / Left / Right | `⌥⌘↑` `⌥⌘↓` `⌥⌘←` `⌥⌘→` |
| OK (Select) | `⌥⌘↩` |
| Back | `⌥⌘⌫` |
| Connection settings | `⌘,` |
| TMDb settings | `⇧⌘,` |

## Credits

Kodi Deck does not bundle any third-party add-ons; it queries add-ons already installed on your Kodi instance via JSON-RPC.

- **POV (`plugin.video.pov`)** — [kodifitzwell](https://github.com/kodifitzwell)
- **Umbrella (`plugin.video.umbrella`)** — [umbrellaplug](https://github.com/umbrellaplug/umbrellaplug.github.io)
- **Red Light (`plugin.video.redlight`)** — [The-Red-Wizard](https://github.com/The-Red-Wizard/TheRedWizard)
- **Fen Light (`plugin.video.fenlight`)** — originally by Tikipeter, maintained in the community continuation by [FenlightAnonyMouse](https://github.com/FenlightAnonyMouse/FenlightAnonyMouse.github.io)
- **Player route definitions** — [Addonniss/tmdb_helperplayers](https://github.com/Addonniss/tmdb_helperplayers)
- **Movie metadata & artwork** — [The Movie Database (TMDB)](https://www.themoviedb.org/) *(uses the TMDB API; not endorsed or certified by TMDB)*
- **Kodi protocol** — [Kodi JSON-RPC API](https://kodi.wiki/view/JSON-RPC_API)

## Build and tests

- **Target:** macOS 14.0+ (`Swift 5`, Apple frameworks only—no Swift Package dependencies).
- **Test suites:** In-memory checks using `URLProtocol` fixtures and isolated `UserDefaults` domains (no Kodi hardware or live network required):

```sh
swiftc KodiDeck/Addons.swift KodiDeck/Connection.swift KodiDeck/KodiClient.swift KodiDeck/TMDbClient.swift Tests/RemoteChecks.swift -o /tmp/kodi-deck-checks && /tmp/kodi-deck-checks
swiftc KodiDeck/KodiDiscovery.swift Tests/DiscoveryChecks.swift -o /tmp/kodi-discovery-checks && /tmp/kodi-discovery-checks
swiftc KodiDeck/Addons.swift KodiDeck/KodiClient.swift KodiDeck/TMDbClient.swift Tests/TMDbChecks.swift -o /tmp/kodi-tmdb-checks && /tmp/kodi-tmdb-checks
```

<details>
<summary>Project layout</summary>

```text
├── KodiDeck/
│   ├── KodiDeckApp.swift       Main window, search panel, menu commands, theme
│   ├── DeckModel.swift         App state, search lifecycle, concurrent TMDb enrichment
│   ├── Addons.swift            Add-on routes, Movie model, Kodi art unwrapping
│   ├── KodiClient.swift        Kodi JSON-RPC client & URL validation
│   ├── KodiDiscovery.swift     Bonjour discovery & LAN IPv4 resolution
│   ├── Connection.swift        Local credential storage (UserDefaults)
│   ├── ConnectionSheet.swift   Kodi connection & device picker sheet
│   ├── TMDbClient.swift        TMDb v3 API client, fallback matching, actor cache
│   ├── TMDbImage.swift         In-memory/disk artwork cache & async image view
│   ├── TMDbSheet.swift         TMDb API key/token verification & settings sheet
│   ├── MovieResultViews.swift  Search result rows & movie detail sheet
│   ├── RemoteView.swift        D-pad, playback controls, keyboard text input
│   └── AppIcon.icns
├── Tests/
│   ├── RemoteChecks.swift      JSON-RPC, add-on URLs, and app-data storage tests
│   ├── DiscoveryChecks.swift   Bonjour parsing, IPv4 resolution, stale-event tests
│   └── TMDbChecks.swift        Auth, credits/certs parsing, language fallback, cache tests
├── docs/icon.png               Icon preview rendered in README
├── Info.plist
└── Kodi Deck.xcodeproj
```

</details>
