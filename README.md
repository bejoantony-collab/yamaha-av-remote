# AV Remote: an iPhone remote for the Yamaha RX-A3040

A native SwiftUI app that controls a Yamaha RX-A3040 (and other MusicCast-era Yamaha receivers, including the RX-A3080) over your home Wi-Fi.

## What it does

See [FEATURES.md](FEATURES.md) for a function-by-function comparison with the RX-A3080 remote.

| Area | Features |
|---|---|
| **Connect** | Finds the receiver automatically on your Wi-Fi, or lets you type its IP address. Remembers it after that. |
| **Zones** | Main Zone, Zone 2, Zone 3 and Zone 4, each with its own power, volume, input and sound settings. "Turn all zones off". Party mode. |
| **Home** | Power, a drag-to-adjust volume dial with dB readout, volume up/down, mute, Scene 1–4 buttons, sleep timer (30/60/90/120 min). |
| **Inputs** | Every input the receiver reports (HDMI 1–8, AV, Audio, Phono, V-AUX, Tuner, USB, Net Radio, Media Server, Bluetooth, AirPlay, Spotify, Pandora, etc.), using the names you've set on the receiver. |
| **Sound** | All Cinema DSP sound programs, surround decoder type (Dolby Surround, DTS Neural:X…), Pure Direct, Direct, Compressed Music Enhancer, Cinema DSP 3D. Bass/treble, dialogue level and lift, subwoofer trim, balance, audio input select, MusicCast lip-sync/link settings, incoming signal info. |
| **Playing** | **Tuner:** FM/AM band, direct frequency entry, step and seek tuning, RDS station name and text, presets (recall, step through, save to 1–40). **Streaming/USB/Server:** album art, track, artist and album, progress, play/pause/stop/previous/next, shuffle and repeat, browsing folders and lists, favorites (recall and save). |
| **Remote** | Cursor pad with Enter and Return, On Screen, Top Menu, Menu, Option, Display, Help, Home and the color keys. HDMI OUT 1/2, front display dimmer, auto power standby and other receiver settings. Party mode. |

It talks to the receiver directly with two of Yamaha's network control interfaces: **Yamaha Extended Control** (the JSON API behind MusicCast, on RX-A3040 firmware 1.9x) for nearly everything, and the older **YNC XML API** for the on-screen menu keys, Party mode and scenes on older firmware. It uses no cloud and no account.

## What you need

- A Mac with **Xcode 16 or newer** (free from the Mac App Store).
- Your iPhone (iOS 17 or newer) and a USB cable.
- An Apple ID. A free one is fine, see the note on 7-day signing below.
- On the receiver: update to the latest firmware (Setup › Network › Network Update) and turn on **Network Standby** (Setup › Network) so the app can turn it on from standby.

## Build and install on your iPhone

1. Open `YamahaRemote.xcodeproj` in Xcode.
2. In the left sidebar, click the blue **YamahaRemote** project, then the **AVRemote** target, then the **Signing & Capabilities** tab.
3. Under **Team**, choose your Apple ID. If it isn't listed, choose *Add an Account…* and sign in.
4. If Xcode says the bundle identifier isn't available, change `com.bejo.avremote` to something unique, e.g. `com.yourname.avremote`.
5. Plug in your iPhone and unlock it. Tap **Trust** if it asks.
6. On the iPhone, turn on **Developer Mode**: Settings › Privacy & Security › Developer Mode, then restart when asked. (The option appears after the phone has been connected to Xcode once.)
7. In Xcode's toolbar, pick your iPhone as the run destination, then press **▶ Run** (⌘R).
8. The first time, the iPhone will refuse to open the app. Go to Settings › General › VPN & Device Management, tap your Apple ID under "Developer App", and tap **Trust**.
9. Open **AV Remote**. When iOS asks to find devices on your local network, tap **Allow**. Without that, the app can't see the receiver.

### The free Apple ID 7-day limit
Apps signed with a free Apple ID stop opening after 7 days. Just plug in and press Run again to refresh it. A paid Apple Developer Program membership ($99/year) makes installs last a year.

## No Mac? Installing from Windows

See [SIDELOAD.md](SIDELOAD.md): GitHub builds the `.ipa` on its Mac computers (`.github/workflows/build-ios.yml`), and Sideloadly installs it from Windows with your free Apple ID.

## Troubleshooting

- **"No receiver answered"**: Check that the iPhone is on the same Wi-Fi as the receiver (not a guest network), and that Local Network is allowed: Settings › Privacy & Security › Local Network › AV Remote. Or type the IP address (front panel: Setup › Network › Information).
- **Can't turn the receiver on from standby**: Turn on Network Standby on the receiver.
- **On-screen menu keys do nothing**: Make sure the TV is showing the receiver's HDMI output.
- **A control is missing**: The app only shows features the receiver says it supports for that zone (for example, Zone 2 doesn't have sound programs).

## Project layout

```
YamahaRemote.xcodeproj      Xcode project (Xcode 16+ synchronized folder)
Config/Info.plist           Local network permission text and HTTP access to the receiver
YamahaRemote/
  AVRemoteApp.swift         App entry, root view, error banner
  ReceiverStore.swift       App state, polling, every receiver action
  Networking/
    YXCClient.swift         Yamaha Extended Control (JSON) client
    YNCClient.swift         YNC XML client (menu keys, party mode, scenes)
    Discovery.swift         Wi-Fi subnet scan for receivers
  Views/                    SwiftUI screens (Home, Inputs, Sound, Playing, Remote, Setup)
  Assets.xcassets           App icon and accent colour
```
