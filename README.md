<div align="center">

<img src="docs/icon.png" width="128" height="128" alt="Plugboard icon: a wall socket on an amber tile">

# Plugboard

**Switch your smart plugs from the Mac menu bar.**

A tiny menu bar app for Tuya-based smart plugs (iQonic, Smart Life, Gosund, Nedis, Blitzwolf, and many more).<br>
It talks to them directly over your Wi-Fi: no hub, no cloud, no phone.

[![Download for Mac](https://img.shields.io/badge/Download_for_Mac-FF6B4D?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/alex-quiterio/plugboard/releases/latest/download/Plugboard.zip)
&nbsp;
[![Website](https://img.shields.io/badge/Website-7A3418?style=for-the-badge&logo=safari&logoColor=white)](https://alex-quiterio.github.io/plugboard/)

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-111?logo=apple)
![Swift](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)
![Tuya local 3.4](https://img.shields.io/badge/Tuya_local-3.4-FF6B4D)
![Cloud after setup](https://img.shields.io/badge/cloud_after_setup-none-2ea44f)

</div>

---

## ✨ What it does

- **A switch per plug** in a small menu bar panel, plus **All off** for leaving the house.
- **Finds your plugs by itself.** Tuya plugs announce themselves on the network every few seconds; Plugboard listens, so it follows them when the router hands out new addresses.
- **Your own names.** Double-click a plug's name in the panel (or right-click → Rename…). Setup keeps them.
- **Stays in sync.** Switch a plug from your phone and the panel catches up. The menu bar icon fills in when anything is on.
- **Works from Terminal too:** `Plugboard list`, `Plugboard on desk`, `Plugboard off 2`.

## 🔑 One-time setup: get your plugs' keys

Tuya encrypts the traffic to each plug with a **local key** that only Tuya's cloud knows. Plugboard asks for it once, through a free Tuya developer project linked to the app you set your plugs up with. After that it never contacts the cloud again.

1. **Create a project.** Sign up at [iot.tuya.com](https://iot.tuya.com), then go to **Cloud → Development → Create Cloud Project**:
   - Industry and development method: **Smart Home**
   - Data center: the one your app account lives in (**Central Europe** for the Netherlands and most of the EU)
   - Keep the API services it suggests (they include **IoT Core**).
2. **Link your app account.** In the project, open **Devices → Link App Account → Add App Account**. A QR code appears.
   In your plugs' app (iQonic, Smart Life or Tuya Smart), go to **Me**, tap the scan icon in the top corner, and scan it. Your plugs now show under **Devices**.
   > If your app has no scan option, add the plugs to the **Smart Life** app instead and link that.
3. **Copy the keys of the project** from its **Overview** tab: **Access ID/Client ID** and **Access Secret/Client Secret**.
4. **Run setup** on the same Wi-Fi as the plugs (use `~/Applications/…` if you built from source):
   ```sh
   /Applications/Plugboard.app/Contents/MacOS/Plugboard setup
   ```
   It asks for the data center, the Access ID and the Access Secret (hidden), finds your plugs, fetches each one's name and key, and switches nothing.

Setup asks for the Access ID and Secret only the first time: the Access ID goes to `~/Library/Application Support/Plugboard/cloud.json` and the Secret to your **Keychain**. Later runs use them on their own. `setup --new` asks again; `forget` removes them.

The plug list goes to `~/Library/Application Support/Plugboard/plugs.json`, readable only by you.

> [!NOTE]
> Adding a plug, or re-pairing one in the app (which gives it a new local key)? Just run `setup` again.

## 📦 Install

1. **[Download Plugboard.zip](https://github.com/alex-quiterio/plugboard/releases/latest/download/Plugboard.zip)**, unzip it, and drag **Plugboard** into **Applications**.
2. **Allow it to open.** Plugboard isn't notarized by Apple, so the first launch is blocked.
   Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**. Or run:
   ```sh
   xattr -dr com.apple.quarantine /Applications/Plugboard.app
   ```
3. **Allow Local Network access** when macOS asks whether Plugboard may find devices on your local network: that's how it reaches the plugs.
4. Get your plugs' keys, once: see the setup above.

### Build from source

Needs only the Xcode Command Line Tools.

```sh
git clone https://github.com/alex-quiterio/plugboard.git
cd plugboard
./scripts/install.sh     # builds, copies to ~/Applications, launches
```

```sh
./scripts/uninstall.sh         # quits and removes the app
./scripts/uninstall.sh --all   # …and the plug list and saved Tuya project
```

## ⌨️ Command line

The app binary doubles as a command-line tool:

```sh
alias plug=/Applications/Plugboard.app/Contents/MacOS/Plugboard   # ~/Applications/… if built from source
plug list          # each plug and whether it is on
plug on desk       # by name (or part of it)…
plug off 2         # …or by number from the list
plug toggle lamp
plug rename 2 TV corner   # your own name; `plug rename 2` goes back to the app's name
plug discover      # plugs announcing themselves on this network
plug setup         # pick up new or re-paired plugs (uses the saved Tuya project)
plug setup --new   # …with a different Tuya project
plug forget        # remove the saved Access ID and Secret
```

## 🛠 Develop

```sh
swift build
./scripts/bundle.sh             # build/Plugboard.app (UNIVERSAL=1 for arm64 + x86_64)
./scripts/release.sh            # universal build, zip, and GitHub release
```

To release: bump `CFBundleShortVersionString` in `Support/Info.plist` and run `./scripts/release.sh`. It tags `v<version>` and uploads `Plugboard.zip`. The download buttons here and on the [website](https://alex-quiterio.github.io/plugboard/) (`docs/index.html`, served by GitHub Pages) point at `releases/latest/download/Plugboard.zip`, so they pick up the new build on their own.

| Path | What lives there |
|---|---|
| `Sources/PlugboardCore/Tuya.swift` | Tuya's local protocol 3.4: the session-key handshake, AES and HMAC framing, status and switching over TCP 6668. |
| `Sources/PlugboardCore/Discovery.swift` | Listens for the plugs' UDP announcements on port 6667. |
| `Sources/PlugboardCore/Plugs.swift` | The plug list, and plug operations that follow a plug to a new address. |
| `Sources/PlugboardCore/Cloud.swift` | The signed Tuya cloud calls setup makes, once. |
| `Sources/Plugboard` | The app: the SwiftUI menu bar panel and the command line. |
| `Support/` | What goes into the app bundle: `Info.plist` and the icon. |
| `scripts/` | Build, install, uninstall and release scripts, and the icon generator. |

The project builds with the Command Line Tools alone, so it avoids SwiftUI macros (`@State`, `@Observable`) whose plugin ships only with Xcode.

### How the protocol works

Each connection opens with a handshake signed with the plug's local key: Plugboard sends a random nonce, the plug answers with its own nonce and an HMAC of Plugboard's, and Plugboard confirms with an HMAC of the plug's. Both sides then derive a session key, `AES(localKey, nonceA XOR nonceB)`, and every command after that is AES-encrypted with it and signed with HMAC-SHA256. Data point `1` is the relay: `{"dps": {"1": true}}` switches the plug on.

Only protocol 3.4 is supported for now. `Plugboard discover` shows which version your plugs speak.

## ⚠️ Limits

- The Mac has to be on the same network as the plugs.
- Tuya plugs accept only a few connections at a time. If the phone app is holding one open, a switch can take a second try.
- Plugs on protocol 3.3 or 3.5 aren't supported yet.
