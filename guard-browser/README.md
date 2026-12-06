# Guard Browser

A privacy and security focused web browser for **Android and iPhone**. It's a
companion to the Network Guard app.

| New tab | Browsing | Site security | HTTPS warning | Certificate warning |
|---|---|---|---|---|
| ![](screenshots/1_new_tab.png) | ![](screenshots/2_page.png) | ![](screenshots/3_site_info.png) | ![](screenshots/6_https_unavailable.png) | ![](screenshots/7_certificate_warning.png) |

## Features

**Protection**
- **Tracker blocking.** Requests to 208 advertising, analytics, data-broker
  and session-recording companies are refused when another site loads them.
  Tap the lock to see which trackers a page tried to load. If a site breaks,
  you can turn blocking off for that site. The new-tab page keeps a running
  total.
- **HTTPS-only mode.** Every address is opened over an encrypted connection.
  If a site doesn't support one, you get a clear warning page and can choose
  to continue. It also catches sites that bounce you from HTTPS back to HTTP,
  instead of looping. Devices on your home network (router, printer, NAS) are
  exempt, because they rarely have certificates.
- **Certificate warnings that explain themselves.** An untrusted certificate
  stops the page, explains that someone could be intercepting the connection,
  and defaults to going back. For your own router or printer, it explains why
  a warning there is normal.
- **Honest padlock.** The lock appears only after a page has actually loaded
  over HTTPS. It is never shown for a page that's still loading or that
  failed.
- **App links are contained.** `mailto:`, `tel:` and app-store links open the
  right app, but only when the page itself asks. Ads in frames can't launch
  apps.
- **Private search by default:** DuckDuckGo, or Startpage, Brave Search,
  Google, Bing or Ecosia.

**Everyday browsing**
- Multiple tabs with a tab switcher
- Address bar suggestions from your bookmarks and history (computed on the
  phone; nothing you type is sent anywhere until you press Go)
- Bookmarks and history, with swipe to delete
- Desktop-site mode, copy link, JavaScript on/off
- Clear history, cookies and cache
- Android back button and iPhone swipe-back navigate within pages
- Light and dark themes

## Install on Android

1. Copy `guard-browser.apk` to your phone and open it.
2. Allow installing from that source, then tap **Install**. Play Protect may
   warn about an app from outside the Play Store; choose **Install anyway**.

Tracker blocking needs Android 8.0 or newer. On Android 7 the browser works
without it.

## Install on iPhone

You need a Mac with Xcode, because Apple only allows installs through the App
Store, TestFlight or Xcode:

1. Install [Flutter](https://docs.flutter.dev/get-started/install/macos) and
   Xcode.
2. In this folder run `flutter pub get`, then open `ios/Runner.xcworkspace`.
3. Under **Runner → Signing & Capabilities**, pick your Apple ID as the Team
   and set a unique Bundle Identifier.
4. Connect your iPhone, select it in Xcode and press **Run**.

With a free Apple ID the app works for 7 days before you need to run it from
Xcode again.

## Install on Mac

Download `Guard-Browser-macOS.zip` from the latest **Guard Browser for Mac**
release, unzip it and move **Guard Browser** to Applications. The app isn't
notarized by Apple, so the first time you open it macOS blocks it: go to
**System Settings → Privacy & Security** and click **Open Anyway**.

To build it yourself on a Mac with Flutter and Xcode:

```bash
bash tool/setup_macos.sh          # adds the macOS target and the tracker blocker
flutter build macos --release     # app in build/macos/Build/Products/Release
```

The Mac version uses WebKit and blocks trackers with the same content rule
list as the iPhone version (`macos_support/MainFlutterWindow.swift`).

## How it works

Pages are shown by the phone's own browser engine: Android System WebView
(Chromium) or Apple WebKit. Apple requires every iPhone browser to use WebKit,
including Chrome and Firefox. Security fixes for the engine arrive through
Play Store and iOS updates, so keep those current.

Tracker blocking runs inside the engine, not just in the app's interface:

- **Android:** `android/app/src/main/kotlin/.../MainActivity.kt` wraps each
  web view's `WebViewClient`. Requests to listed domains get an empty
  response; everything else goes to the original client unchanged.
- **iPhone:** `ios/Runner/AppDelegate.swift` compiles the list into a WebKit
  content rule list, the same mechanism Safari content blockers use.

Both reach the web view through the official native APIs of `webview_flutter`.
The tracker list lives in `lib/core/trackers.dart`.

```
lib/
  core/       address parsing, HTTPS rules, tracker list, search engines, storage
  engine/     web view wrapper and the bridge to the native blockers
  state/      tabs and browser state (navigation rules, certificates, history)
  ui/         screens
test/         40 tests: the browser logic runs against a fake page engine
```

## Build and test

```bash
flutter pub get
flutter test                      # logic and screen tests
flutter build apk --release       # Android
flutter build ipa                 # iPhone, on a Mac
flutter test tool/screenshots_test.dart   # regenerate screenshots
```

## Limits

- Downloading files and uploading files from forms aren't supported yet.
- It can't be set as the phone's default browser yet; links from other apps
  open in your current default browser.
- There's no private-tab mode. To remove traces, use **Settings → Clear
  browsing data**.
- On iPhone, the tracker list shows what a page referenced. WebKit doesn't
  report each blocked request, as Android does.
