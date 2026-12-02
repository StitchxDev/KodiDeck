# Kodi Deck

Kodi Deck is a native SwiftUI macOS remote for Kodi running on a Fire TV Stick. It searches the movie catalogue exposed by the selected add-on. Choosing **Select sources** sends the movie to that add-on with manual source selection requested. Use the Mac’s directional pad and **OK** to pick a source on the TV.

## Connect your Fire Stick

1. Start Kodi. In **Settings → Services → Control**, enable **Allow remote control via HTTP**. Set a username and password and note the port. You can find the Fire Stick’s LAN IP under **Settings → System information → Network** in Kodi. [Kodi control settings](https://kodi.wiki/view/Settings/Services/Control)
2. On the Mac, open **Kodi Deck.app** and choose **Set up connection**. For automatic discovery, enable **Announce services to other systems** in Kodi under **Settings → Services → General**. With both devices on the Flint’s main network, select the advertised Kodi name from the dropdown. The app resolves its current host and HTTP port. Alternatively select **Enter an address manually…** and enter a reachable address, such as `192.168.1.50:8080`, and your Kodi HTTP credentials. Allow local network access if macOS asks. A bare host uses port 8080. An explicit URL uses its own port or the scheme default. HTTPS proxy addresses such as `https://kodi.example/private/jsonrpc` also work.
3. Click **Connect**. The app tests the endpoint and detects the enabled add-ons. It saves the password in Kodi Deck’s app data for this endpoint and username. Use the connection button at the top right to change settings or refresh the add-on list.

### Connect through a GL.iNet Flint

Bonjour discovery works on the shared main LAN even when the devices have different outbound WireGuard profiles, provided local communication is allowed. Standard routed VPNs generally do not carry local announcements or resolve Bonjour names. Use a reachable LAN address or private DNS name over the remote route.

**Which address to use.** The Mac and Fire Stick have separate addresses. Use the Fire Stick’s LAN IP as the destination whether you are at home or away. Open **Clients** in the Flint admin panel and find the Fire Stick’s LAN IP. For example, if its address is `192.168.8.50` and Kodi shows port `8080`, enter `192.168.8.50:8080` in Kodi Deck. Flint’s per-device VPN rules select how internet traffic leaves the router. A Mac with access to the same LAN reaches Kodi directly. If you want the address to stay the same after a restart, reserve the Fire Stick’s IP in Flint’s DHCP settings. [GL.iNet client list and IP reservations](https://docs.gl-inet.com/router/en/4/interface_guide/clients/)

**If the Mac is always on a separate network.** Use a private route to the Flint LAN even when both devices are physically at home. This includes a Mac connected to an upstream ISP router when the Fire Stick sits behind the Flint. If you already have a private route to the Flint LAN, use the same Kodi address. Otherwise, one option is **VPN → WireGuard Server** on the Flint. Enable **Allow Remote Access to the LAN Subnet** in the server options. Import the Flint’s client profile into WireGuard on the Mac and connect, ensuring the Fire Stick’s LAN address is included in the routes through that tunnel. The Fire Stick can keep its outbound VPN policy. [GL.iNet WireGuard server setup](https://docs.gl-inet.com/router/en/4/tutorials/wireguard_server/)

For access from the internet, the Mac must be able to reach the WireGuard server. If the Flint is behind your own upstream router, forward the WireGuard UDP port to the Flint and keep Kodi’s HTTP port private. If your ISP uses carrier-grade NAT and inbound connections are unavailable, a mesh VPN subnet router on the Flint LAN is another option. [WireGuard setup](https://docs.gl-inet.com/router/en/4/tutorials/wireguard_server/) · [Tailscale subnet router setup](https://tailscale.com/docs/features/subnet-routers)

If local control fails, check that both devices can communicate on the Flint LAN. Guest Wi-Fi, client isolation or a separate VPN app on the Mac can block that traffic. [GL.iNet client isolation](https://docs.gl-inet.com/router/en/4/interface_guide/clients/)

## Search and select a source

Select **POV**, **Umbrella**, **Red Light**, or **Fen Light**, enter a movie title and press Return. Check the title and year, then choose **Select sources** on that row. Switching add-ons repeats the current search. The selected add-on uses its existing provider accounts and settings on the Fire Stick.

To show cover art, ratings, runtime, genres, overview, director, and cast in the search results and detail sheet, click **Add TMDb key** (or press `⇧⌘,`) and paste a free [TMDb](https://www.themoviedb.org/settings/api) API key (v3) or API Read Access Token. Your credential is verified against TMDb and stored locally in Kodi Deck’s app data. Search and **Select sources** continue to work even if no TMDb key is configured.

The source picker runs in Kodi. The **On the TV** field displays the window and focus labels Kodi exposes. The TV shows the full source list. Some add-on versions use custom dialogs, change their routes, or restrict launches from outside their own menus. **Browse on TV** opens the search inside the add-on. Highlight the movie, press **Menu**, and choose the add-on’s source-selection command when available. Direct support targets the add-on IDs in the table below.

| Add-on | Kodi ID | Source-selection request |
| --- | --- | --- |
| POV | plugin.video.pov | play_media with autoplay=false |
| Umbrella | plugin.video.umbrella | play with select=0 |
| Red Light | plugin.video.redlight | playback.media with autoplay=false |
| Fen Light | plugin.video.fenlight | playback.media with autoplay=false |

The app preserves metadata and identifiers from the add-on’s own movie results. A successful launch acknowledgement means Kodi accepted the request. Add-on version, provider configuration and available sources determine what appears on the TV. [Player definitions](https://github.com/Addonniss/tmdb_helperplayers) · [Kodi JSON-RPC reference](https://kodi.wiki/view/JSON-RPC_API)

## Remote controls

Use the pad for navigation, **OK** to select, and the buttons below it for Back, Home and the context menu. Playback controls include seek, play/pause, stop, Kodi volume and mute. The ellipsis menu includes subtitles, audio tracks, information and the on-screen display. **Type on TV** submits text to an open Kodi keyboard. The Mac’s **Remote** menu lists keyboard shortcuts for navigation.

Kodi must be running. These controls operate inside Kodi. Fire OS power, app launching outside Kodi and hardware TV volume use the device’s own controls.

## Build and verify

Open **Kodi Deck.xcodeproj** in Xcode 16 or later, select **My Mac**, and run the **Kodi Deck** scheme. The deployment target is macOS 14 or later. The app uses Apple frameworks and has no third-party package dependencies.

Run the in-memory JSON-RPC, discovery, and TMDb checks from the project directory:

```sh
swiftc KodiDeck/Addons.swift KodiDeck/Connection.swift KodiDeck/KodiClient.swift KodiDeck/TMDbClient.swift Tests/RemoteChecks.swift -o /tmp/kodi-deck-checks && /tmp/kodi-deck-checks
swiftc KodiDeck/KodiDiscovery.swift Tests/DiscoveryChecks.swift -o /tmp/kodi-discovery-checks && /tmp/kodi-discovery-checks
swiftc KodiDeck/Addons.swift KodiDeck/KodiClient.swift KodiDeck/TMDbClient.swift Tests/TMDbChecks.swift -o /tmp/kodi-tmdb-checks && /tmp/kodi-tmdb-checks
```

For a hardware check, connect to the Fire Stick from the remote network, search for a known title in each installed add-on, and confirm the source list appears before playback. Choose a source with **OK**, then try pause and Back.
