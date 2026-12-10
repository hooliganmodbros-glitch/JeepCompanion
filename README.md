# Jeep Companion

An iPhone app for a 2021 Jeep Gladiator (JT, 3.6L) that reads a Bluetooth LE OBD-II adapter:
live engine data, trouble codes, warning lights, a late-90s style clinometer with compass,
a campsite level, spoken warnings and a trail tracker.

## Getting the app onto the iPhone (no Mac with Xcode needed)

1. **Build in the cloud.** Every push to this repository builds the app on a GitHub-hosted Mac.
   To build without changing anything: **Actions** tab › **Build iPhone app** › **Run workflow**.
2. **Download it.** Open the finished run (green check) and download **JeepCompanion-ipa** under
   *Artifacts*. Unzip it to get `JeepCompanion.ipa`.
3. **Install with Sideloadly** (free, runs on the MacBook):
   - Download it from sideloadly.io and open it.
   - Plug the iPhone in with a cable and tap **Trust** on the phone.
   - Drag `JeepCompanion.ipa` into Sideloadly, enter your Apple ID, click **Start**.
4. **First launch on the iPhone:**
   - Settings › Privacy & Security › **Developer Mode** › on (the phone restarts).
   - Settings › General › **VPN & Device Management** › your Apple ID › **Trust**.
5. **Every 7 days** a free Apple ID install stops opening. Plug in and press **Start** in Sideloadly
   again with the same `.ipa` and Apple ID. Don't delete the app first, or its settings are lost.

If a build fails (red X), open the run, click **Build**, and copy the lines that say `error:`.

## Using the app

- Don't pair the adapter in iPhone Settings. Open the app, tap **Connect**, pick the adapter.
  After that it connects by itself whenever the app is open.
- Off-Road screen: with the phone in its mount on flat ground, tap **Calibrate**.
- The gear at the top left opens Settings: warning angles, alerts, fuel tank and MPG, your truck,
  compass (GPS for a MagSafe mount), voice, and connection.

To open the app when you get in the Jeep: Shortcuts › Automation › + › CarPlay (or Bluetooth ›
Uconnect) › Connects › Run Immediately › Open App › Jeep Companion.

## Project layout

| Path | What it is |
|---|---|
| `JeepCompanion/` | SwiftUI source |
| `project.yml` | XcodeGen project definition (the build generates the Xcode project from it) |
| `.github/workflows/build.yml` | Cloud build that produces the unsigned `.ipa` |

Oil temperature and oil pressure aren't available over standard OBD-II on this Jeep (they need a
Secure Gateway bypass), so the oil light watches oil-related trouble codes instead.
