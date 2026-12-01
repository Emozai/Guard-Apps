# Network Guard

A phone app for **Android and iPhone** that checks your home Wi-Fi for signs
that someone is on your network or has tampered with your router.

| Welcome | Threats found | Devices | Router |
|---|---|---|---|
| ![](screenshots/1_welcome.png) | ![](screenshots/2_overview_threats.png) | ![](screenshots/3_devices.png) | ![](screenshots/5_router.png) |

## What it checks

| Check | What it catches |
|---|---|
| **Device scan** | Every device on your Wi-Fi, with its name and type where it announces one (iPhone, Windows PC, printer, TV…). You mark the ones you recognize as trusted; later scans warn about anything new. |
| **Router services** | Risky services open on the router: Telnet, FTP, remote-admin pages, TR-069, and known backdoor/exploit ports (32764, 37215, 52869). |
| **Hidden port forwards (UPnP)** | Ports your router has opened to the internet because a device asked it to, which malware does. Remote Desktop, SSH, SMB and similar forwards are flagged as serious. |
| **DNS hijacking** | Whether DNS answers are genuine (`one.one.one.one` must be 1.1.1.1, `dns.google` must be 8.8.8.8), whether made-up names get redirected, and which resolver answers you. Changing the router's DNS is the most common router hack. |
| **HTTPS interception** | Opens secure connections to Google, Apple, Microsoft, PayPal and Amazon and verifies their certificates. It also flags those sites resolving to a local address. |
| **Changes since last scan** | New devices, newly opened router ports, and a router address that changed (possible rogue router). |
| **Risky devices** | Devices exposing Android debugging (ADB), Telnet, Remote Desktop, VNC or backdoor ports. |

The **Guide** tab has a router hardening checklist (saved on the phone), step-by-step
"think you've been hacked?" instructions, and an honest list of what the app
can't see.

The app only observes. It never logs in to, changes or attacks anything. Results
stay on the phone. Only scan networks you own or have permission to test.

## Install on Android

1. Copy `network-guard.apk` to your phone (email it to yourself, or use Google
   Drive / USB).
2. Open it. Android asks to allow installing from that app (Files, Chrome or
   Gmail). Allow it, then tap **Install**.
3. Open **Network Guard** while connected to your home Wi-Fi and tap
   **Scan my network**.

This APK is signed with a development key. Play Protect may show a warning for
apps that aren't from the Play Store; choose **Install anyway**.

## Install on iPhone

Apple only lets you install apps through the App Store, TestFlight or Xcode, so
you need a Mac:

1. Install [Flutter](https://docs.flutter.dev/get-started/install/macos) and
   Xcode from the Mac App Store.
2. In this folder run `flutter pub get`, then open `ios/Runner.xcworkspace` in
   Xcode.
3. Select the **Runner** target, go to **Signing & Capabilities**, choose your
   Apple ID as the Team and change the Bundle Identifier to something unique
   (e.g. `com.yourname.networkguard`).
4. Plug in your iPhone, select it at the top of Xcode and press **Run**. On the
   phone, trust the developer under Settings → General → VPN & Device
   Management.
5. On first scan, iOS asks for **Local Network** access. Tap **Allow**. If you
   tapped Don't Allow, turn it on later in Settings → Privacy & Security →
   Local Network.

With a free Apple ID the app works for 7 days before you re-run it from Xcode.
A paid Apple Developer account ($99/year) removes that limit and lets you use
TestFlight.

## Build from source

Requires Flutter 3.50 or newer.

```bash
flutter pub get
flutter test                    # unit, network and widget tests
flutter build apk --release     # Android → build/app/outputs/flutter-apk/
flutter build ipa               # iPhone (on a Mac with Xcode)
```

To regenerate the screenshots: `flutter test tool/screenshots_test.dart`.

## How it works

Phones can't send raw packets or read the network's hardware (MAC) addresses,
so everything uses ordinary connections that need no special permissions:

- **Finding devices.** For each address on your subnet (up to 1,022 addresses),
  it tries TCP connections to common ports. A device that accepts or refuses a
  connection exists; silence means nothing is there. At the same time it sends
  unicast mDNS (Bonjour) and NetBIOS name queries, which Apple devices,
  Chromecasts and Windows PCs answer with their names. The router's DNS
  provides more names.
- **Inspecting the router.** Deeper port checks, a UPnP search sent straight
  to the router (no multicast, which iOS restricts), then reading its port
  forward table over UPnP's SOAP interface.
- **DNS and HTTPS tests** use the phone's normal resolver and the operating
  system's certificate checks.

### Code layout

```
lib/
  main.dart                     app shell and bottom navigation
  models/                       devices, findings, scan reports (JSON-serializable)
  services/
    security_scanner.dart       runs the scan phases
    port_prober.dart            TCP connect checks and a concurrency pool
    name_probes.dart            mDNS / NetBIOS packet building and parsing
    upnp_client.dart            SSDP discovery and UPnP port-forward listing
    internet_checks.dart        DNS hijack and HTTPS interception tests
    findings_engine.dart        turns results into plain-language findings
    port_catalog.dart           what each port means and how risky it is
    device_classifier.dart      guesses device type from name and ports
  state/app_state.dart          app state and on-device storage
  ui/                           the four screens
test/                           39 tests, including a full scan against a
                                fake router on real sockets
```

## Limits

- Devices are recognized by name or IP address, not hardware address, so a
  device can look "new" after its address changes.
- Sleeping phones and laptops with strict firewalls may not appear on every
  scan.
- It sees the network from the inside. It can't read the router's logs or see
  blocked attacks from the internet.
- A clean result is good news, not a guarantee.
