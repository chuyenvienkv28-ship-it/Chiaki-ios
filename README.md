# Chiaki-ios

An **unofficial PlayStation Remote Play client for iPhone and iPad**. Stream and control your PS5 or PS4 over your home network or a VPN, with an on-screen controller, touchpad support, rumble and console wake-up.

It is built on the protocol core of [chiaki-ng](https://github.com/streetpea/chiaki-ng) (`libchiaki`) with a native SwiftUI interface. Its feature set and settings are modeled on [Chiaki-Up](https://play.google.com/store/apps/details?id=com.gameblabla.chiaki) for Android.

> **Status: v1.0, community-built and lightly tested.** It has not been verified across every console model and firmware version. Please open an issue if something doesn't work.

---

## Features

- **Pair (register)** PS5 and PS4 consoles with the 8-digit PIN
- **Video:** H.265 (PS5) / H.264 (PS4) hardware decoding through VideoToolbox
- **Audio:** Opus, with bounded latency so sound stays in sync with the picture
- **Console discovery** on the local network, showing *Ready* / *Standby* state
- **Wake up** a console from rest mode
- **Edit the IP address** of an already-registered console, with no need to register again
- **On-screen controller** laid out like Chiaki-Up: shoulder buttons in the corners, D-pad, face buttons, L3/R3, Share / Touchpad / Options. Analog sticks are floating: touch and drag on the left or right half of the screen
- **Full-screen touchpad mode:** the touchpad area matches the video frame. Swipe to move on the touchpad, tap to click, like a DualSense
- **Hidden toolbar:** swipe in from the left edge to reveal it, and it hides itself after a few seconds
- **PS button** that is small, faint, hold-to-press, and can be turned off
- **Rumble** through the iPhone's haptic engine, plus optional haptic feedback on button presses
- **Bluetooth controller support** (MFi, DualSense, Xbox)
- **Settings:** resolution (360p to 1080p), frame rate (30 / 60), bitrate, Cross/Moon swap, auto-discovery, and more
- Keeps the screen awake while streaming

## Requirements

- iPhone or iPad running **iOS 18.0 or later**
- A PS5 or PS4 with **Remote Play enabled**, on the same network as your device (or reachable through a VPN such as Tailscale)
- A Wi-Fi connection. **5 GHz or Wi-Fi 6 is strongly recommended**

## Installation

The release `.ipa` is **unsigned**. Install it with a sideloading tool that re-signs it with your Apple ID:

- [AltStore](https://altstore.io) / [SideStore](https://sidestore.io)
- [Sideloadly](https://sideloadly.io)
- TrollStore (on supported devices)
- LiveContainer (works as a host for unsigned apps)

With a free Apple ID, a sideloaded app expires after **7 days** and must be signed again.

1. Download `ChiakiRemote.ipa` from the [Releases](../../releases) page.
2. Install it with one of the tools above.
3. On first launch, allow **Local Network** access when iOS asks. It is needed to find and reach your console.

## Getting started

### 1. Enable Remote Play on the console
On PS5: *Settings → System → Remote Play → Enable Remote Play*.
On PS4: *Settings → Remote Play Connection Settings → Enable Remote Play*.

### 2. Register the console
1. In the app, tap **+** to add a console (or pick one from the discovered list).
2. Enter the console's **IP address**.
3. Enter your **PSN Account ID (Base64)**.
4. On the console, open the pairing screen to get an 8-digit **PIN**:
   - PS5: *Settings → System → Remote Play → Link Device*
   - PS4: *Settings → Remote Play Connection Settings → Add Device*
5. Enter the PIN in the app within the time limit and confirm.

Your PSN Account ID is not the same as your online ID. See the chiaki-ng documentation for how to look it up.

### 3. Connect
Tap your console and press **Connect**. If the console is in rest mode, use **Wake up** first.

If the console's IP address changes later, edit the console's IP in the app instead of registering again.

## Controls

| Action | How |
|---|---|
| Buttons, D-pad, triggers | On-screen controls (or a Bluetooth controller) |
| Left / right analog stick | Touch and drag on the left / right half of the screen |
| L3 / R3 | Large buttons in the bottom corners |
| PS button | Small faint button at the bottom center. **Hold** to press, can be hidden |
| Show the toolbar | Swipe from the **very left edge** of the screen to the right |
| Toolbar | Close stream, show/hide PS button, touchpad mode, show/hide on-screen controls |

### Touchpad mode
Turn on **Full-Screen Touchpad Only** (in Settings or from the toolbar) to use the screen as a DualSense touchpad. Only the video area responds to touch, and nothing is drawn until you touch it.

- **Swipe or hold** to send finger movement to the touchpad.
- **Quick tap** to press the Touchpad button.

This is meant for playing with a physical controller that has no touchpad button.

## Settings

| Setting | Notes |
|---|---|
| Resolution | 360p / 540p / 720p / 1080p |
| FPS | 30 or 60 |
| Bitrate | Higher is sharper but needs a faster network |
| On-Screen Controls | Show or hide the virtual controller |
| Full-Screen Touchpad Only | See *Touchpad mode* above |
| Show PS Button | Show or hide the on-screen PS button |
| Rumble | Forward console rumble to the haptic engine |
| Touch Haptics | Haptic tick when pressing on-screen buttons |
| Swap Cross/Moon and Box/Pyramid | For controllers whose button layout is swapped |
| Discover Consoles Automatically | Scan the local network for consoles |

### Tips for smooth streaming
- Use **5 GHz Wi-Fi** (or Ethernet on the console) and stay close to the router.
- If the picture stutters, lower the resolution to **720p** and the bitrate to about **10 Mbps**.
- Avoid heavy downloads on the same network while playing.

## Known limitations

- **Automatic discovery may not find consoles on sideloaded builds.** iOS requires the *Multicast Networking* entitlement for UDP broadcast, and a sideloaded app cannot hold it. Add the console manually by IP. Waking and connecting by IP still work.
- **Not supported yet:** motion sensors (gyro), microphone, PSN login PIN entry.
- Not tested on every PS4/PS5 model or firmware version.
- Bluetooth audio adds its own delay (typically 100 to 200 ms) that the app cannot remove.

## Building from source

The CI workflow builds an unsigned IPA on a macOS runner.

1. Fork or clone this repository.
2. Open the **Actions** tab, choose **Build iOS IPA (unsigned)** and click **Run workflow**.
3. When it finishes, download the `ChiakiRemote-ipa` artifact. It is a zip containing `ChiakiRemote.ipa`.

The workflow:
- pulls `chiaki-ng` and the required third-party sources,
- builds dependencies (OpenSSL, curl, Opus, libevent, json-c, miniupnpc) for iOS,
- builds `libchiaki`,
- generates the Xcode project with XcodeGen, then builds and packages the IPA.

If GitHub-hosted macOS runners are unavailable, you can pick another runner image when starting the workflow. A `codemagic.yaml` is also included as an alternative CI configuration (untested).

**To build locally** you need macOS with Xcode, plus `brew install cmake protobuf xcodegen` and `pip install protobuf grpcio-tools`. See the scripts in `ios/scripts/` for the steps.

### Project layout

```
.github/workflows/ios.yml   CI workflow
codemagic.yaml              alternative CI configuration
ios/
  Bridge/                   C shim between libchiaki and Swift
  ChiakiRemote/             SwiftUI app (views, streaming, input)
  scripts/                  dependency, libchiaki and IPA build scripts
  CMakeLists.txt            builds libchiaki for iOS
  project.yml               XcodeGen project definition
```

## Troubleshooting

| Problem | What to try |
|---|---|
| Can't find the console | Add it manually by IP. Check Local Network permission in iOS Settings |
| Pairing fails | Check the IP and PSN Account ID, and enter the PIN again before it expires |
| Black screen after connecting | Make sure Remote Play is enabled and the console is on, then reconnect |
| Choppy video | Use 5 GHz Wi-Fi and lower resolution/bitrate |
| Sound out of sync | Update to the latest release. Bluetooth headphones add their own delay |
| App expires after 7 days | Re-sign it with your sideloading tool, or use a paid developer account |

## Legal

This project is **not affiliated with, endorsed by, or sponsored by Sony Interactive Entertainment**. "PlayStation", "PS4" and "PS5" are trademarks of Sony Interactive Entertainment Inc. Use it only with consoles you own.

Released under the **GNU Affero General Public License v3.0 (AGPL-3.0)**, inherited from Chiaki and chiaki-ng. If you distribute modified versions you must keep the license and make the corresponding source code available.

## Credits

- [chiaki-ng](https://github.com/streetpea/chiaki-ng) and [Chiaki](https://git.sr.ht/~thestr4ng3r/chiaki) provide the Remote Play protocol core (`libchiaki`), used for networking, streaming, registration and wake-up.
- [Chiaki-Up](https://play.google.com/store/apps/details?id=com.gameblabla.chiaki) by **gameblabla** (an Android fork of Chiaki) was the reference for the feature set, settings and on-screen layout. The app icon is derived from Chiaki-Up's launcher icon. No Chiaki-Up Android code is included: this app is a separate SwiftUI implementation.
- OpenSSL, curl, Opus, libevent, json-c, miniupnpc, Jerasure, GF-Complete and nanopb are used under their respective licenses.
