# Guard Apps

Two Flutter apps for Android and iPhone that make a home network safer.

| | App | What it does |
|---|---|---|
| <img src="network-guard/ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-60x60@2x.png" width="48"> | [**Network Guard**](network-guard/) | Scans your Wi-Fi for unknown devices and checks your router for risky services, backdoor ports, hidden UPnP port forwards, DNS hijacking and HTTPS interception. |
| <img src="guard-browser/ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-60x60@2x.png" width="48"> | [**Guard Browser**](guard-browser/) | A web browser that blocks 208 tracker domains inside the browser engine, enforces HTTPS-only browsing, and explains certificate warnings. |

| Network Guard | | Guard Browser | |
|---|---|---|---|
| ![](network-guard/screenshots/2_overview_threats.png) | ![](network-guard/screenshots/3_devices.png) | ![](guard-browser/screenshots/2_page.png) | ![](guard-browser/screenshots/3_site_info.png) |

## Install

**Android:** download `network-guard.apk` or `guard-browser.apk` from the
[Releases](../../releases) page, open it on your phone and allow installing from
that source.

**iPhone:** build from source on a Mac with Xcode. Each app's README has the
steps.

## Build

Each app is a separate Flutter project (Flutter 3.50 or newer):

```bash
cd network-guard        # or guard-browser
flutter pub get
flutter test
flutter build apk --release
```

## Status

| | Network Guard | Guard Browser |
|---|---|---|
| Automated tests | 39 passing | 40 passing |
| Android build | Builds | Builds, including the native tracker blocker |
| iPhone build | Not built yet (needs a Mac) | Not built yet; the Swift tracker blocker hasn't been compiled |
| Tested on a real phone | Not yet | Not yet |

Only scan networks you own or have permission to test.
