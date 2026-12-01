import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/search_engine.dart';
import '../core/store.dart';
import '../core/trackers.dart';
import '../core/url_logic.dart';
import '../engine/content_blocker.dart';
import '../engine/page_engine.dart';

/// Questions the browser needs the screen to ask the user.
abstract class BrowserUi {
  Future<bool> confirmCertificate(String host, String description,
      {required bool isLocal});
  Future<void> alert(String host, String message);
  Future<bool> confirm(String host, String message);
  Future<String?> prompt(String host, String message, String? defaultText);
}

typedef ExternalLauncher = Future<bool> Function(Uri uri);

enum TabErrorKind { network, httpsUnavailable, certificate }

class TabError {
  const TabError(this.kind, {required this.host, this.message = '', this.insecureUrl, this.retryUrl});

  final TabErrorKind kind;
  final String host;
  final String message;

  /// For [TabErrorKind.httpsUnavailable]: the plain-HTTP address to offer.
  final Uri? insecureUrl;
  final Uri? retryUrl;
}

/// One browser tab and the rules for what it may load.
class BrowserTab extends ChangeNotifier implements PageEvents {
  BrowserTab(this.browser, {required this.id});

  final BrowserState browser;
  final int id;

  PageEngine? engine;
  Future<PageEngine>? _engineFuture;
  Widget? _view;

  Uri? url;
  String title = '';
  int progress = 100;
  bool loading = false;
  bool canGoBack = false;
  bool canGoForward = false;
  bool showHome = true;
  bool desktopMode = false;
  TabError? error;

  /// Tracker domains seen on the current page.
  final Set<String> trackers = {};

  /// The address of the page actually displayed (set once it starts
  /// rendering), as opposed to [url], which may still be loading.
  Uri? _committed;

  /// The http:// address we upgraded to https:// for the current load.
  Uri? _upgradedFrom;
  Uri? _loadingUri;
  bool _disposed = false;

  /// The widget showing the page; created once so the native view persists.
  Widget? get view => _view ??= engine?.buildView();

  String get pageHost => url?.host ?? '';

  /// Security of what is actually on screen. A page that is still loading,
  /// or failed, never gets a lock: only one that loaded over HTTPS does.
  SiteSecurity get security {
    if (showHome) return SiteSecurity.none;
    final e = error;
    if (e != null) {
      return switch (e.kind) {
        TabErrorKind.httpsUnavailable => SiteSecurity.insecure,
        TabErrorKind.certificate => SiteSecurity.certificateError,
        TabErrorKind.network => SiteSecurity.none,
      };
    }
    final shown = _committed;
    final u = url;
    if (shown == null || u == null || shown.host != u.host || shown.scheme != u.scheme) {
      return SiteSecurity.none;
    }
    return UrlLogic.securityOf(shown,
        certificateError: browser.certExceptions.contains(shown.host));
  }

  bool get blockingActive => browser.blockingEnabledFor(pageHost);

  String get displayTitle {
    if (showHome || url == null) return 'New tab';
    if (title.isNotEmpty) return title;
    return UrlLogic.displayHost(url!);
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  Future<PageEngine> _ensureEngine() => _engineFuture ??= () async {
        final e = await browser.engineFactory(this,
            javaScript: browser.settings.javaScript);
        engine = e;
        final nativeId = e.nativeId;
        if (nativeId != null) await browser.blocker.attach(nativeId);
        if (desktopMode) await e.setDesktopMode(true);
        notifyListeners();
        return e;
      }();

  /// Opens whatever the user typed: an address or a search.
  Future<void> openInput(String text) async {
    final uri = UrlLogic.fromInput(text, browser.settings.searchEngine);
    if (uri != null) await open(uri);
  }

  Future<void> open(Uri uri) async {
    if (UrlLogic.externalSchemes.contains(uri.scheme)) {
      await _openExternal(uri);
      return;
    }
    var target = uri;
    _upgradedFrom = null;
    if (browser.settings.httpsOnly) {
      final upgraded = UrlLogic.httpsUpgrade(uri,
          allowedInsecure: browser.insecureAllowed);
      if (upgraded != null) {
        target = upgraded;
        _upgradedFrom = uri;
      }
    }
    error = null;
    showHome = false;
    url = target;
    title = '';
    loading = true;
    progress = 5;
    trackers.clear();
    notifyListeners();
    final e = await _ensureEngine();
    await _configureBlocking(target.host);
    _loadingUri = target;
    await e.load(target);
  }

  Future<void> _configureBlocking(String host) async {
    final nativeId = engine?.nativeId;
    if (nativeId == null) return;
    await browser.blocker.configure(nativeId,
        enabled: browser.blockingEnabledFor(host), pageHost: host);
  }

  Future<void> _openExternal(Uri uri) async {
    if (uri.scheme == 'intent') {
      final fallback = UrlLogic.intentFallback(uri.toString());
      if (await browser.launcher(uri)) return;
      if (fallback != null) await open(fallback);
      return;
    }
    await browser.launcher(uri);
  }

  // ---- navigation buttons ---------------------------------------------

  Future<void> back() async {
    if (showHome && url != null) {
      showHome = false;
      notifyListeners();
      return;
    }
    error = null;
    await engine?.goBack();
    await _refreshNavState();
  }

  Future<void> forward() async {
    error = null;
    await engine?.goForward();
    await _refreshNavState();
  }

  Future<void> reload() async {
    final retry = error?.retryUrl ?? (error != null ? _loadingUri : null);
    if (retry != null) {
      await open(retry);
      return;
    }
    await engine?.reload();
  }

  void goHome() {
    showHome = true;
    notifyListeners();
  }

  Future<void> setDesktopMode(bool desktop) async {
    desktopMode = desktop;
    notifyListeners();
    final e = engine;
    if (e != null) {
      await e.setDesktopMode(desktop);
      if (url != null && !showHome) await e.reload();
    }
  }

  /// The user chose to open this site without HTTPS.
  Future<void> continueInsecure() async {
    final insecure = error?.insecureUrl;
    if (insecure == null) return;
    await browser.allowInsecure(insecure.host);
    await open(insecure);
  }

  Future<void> _refreshNavState() async {
    final e = engine;
    if (e == null) return;
    try {
      canGoBack = await e.canGoBack();
      canGoForward = await e.canGoForward();
    } catch (_) {}
    notifyListeners();
  }

  void addTracker(String host) {
    if (trackers.add(host.toLowerCase())) {
      if (blockingActive) browser.countBlocked(1);
      notifyListeners();
    }
  }

  // ---- PageEvents -------------------------------------------------------

  @override
  FutureOr<bool> onNavigationRequest(String url, {required bool isMainFrame}) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return true;

    if (UrlLogic.externalSchemes.contains(uri.scheme)) {
      // Only the page itself may hand off to another app, never an ad frame.
      if (isMainFrame) unawaited(_openExternal(uri));
      return false;
    }

    if (!isMainFrame) {
      final isThirdPartyTracker = Trackers.isTracker(uri.host) &&
          Trackers.site(uri.host) != Trackers.site(pageHost);
      if (isThirdPartyTracker && blockingActive) {
        addTracker(uri.host);
        return false;
      }
      return true;
    }

    if (uri.scheme == 'http' && browser.settings.httpsOnly) {
      final from = _upgradedFrom;
      if (from != null && from.host == uri.host) {
        // We upgraded to https and the site sent us straight back to http:
        // it doesn't really support HTTPS. Ask instead of looping.
        _showHttpsUnavailable(uri);
        return false;
      }
      if (UrlLogic.httpsUpgrade(uri, allowedInsecure: browser.insecureAllowed) !=
          null) {
        unawaited(open(uri));
        return false;
      }
    }
    if (uri.scheme == 'http' || uri.scheme == 'https') {
      _loadingUri = uri;
      await _configureBlocking(uri.host);
    }
    return true;
  }

  void _showHttpsUnavailable(Uri insecure) {
    error = TabError(TabErrorKind.httpsUnavailable,
        host: insecure.host, insecureUrl: insecure, retryUrl: insecure);
    loading = false;
    notifyListeners();
  }

  @override
  void onPageStarted(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme == 'about') return;
    this.url = uri;
    _committed = uri;
    loading = true;
    showHome = false;
    if (error?.kind != TabErrorKind.certificate || error?.host != uri.host) {
      error = null;
    }
    trackers.clear();
    notifyListeners();
  }

  @override
  void onProgress(int percent) {
    progress = percent;
    notifyListeners();
  }

  @override
  Future<void> onPageFinished(String url) async {
    final uri = Uri.tryParse(url);
    loading = false;
    progress = 100;
    if (uri == null || uri.scheme == 'about') {
      notifyListeners();
      return;
    }
    if (error == null) _upgradedFrom = null;
    this.url = uri;
    _committed = uri;
    final e = engine;
    if (e != null) {
      try {
        title = (await e.title()) ?? '';
      } catch (_) {}
    }
    await _refreshNavState();
    if (error == null && (uri.scheme == 'https' || uri.scheme == 'http')) {
      browser.recordVisit(uri, title);
      await _scanTrackers();
    }
    notifyListeners();
  }

  /// Lists trackers the page references. Requests to them were refused by
  /// the native blocker; this lets us show which ones.
  Future<void> _scanTrackers() async {
    final e = engine;
    if (e == null || !browser.settings.javaScript) return;
    try {
      final hosts = Trackers.decodeScanResult(
          await e.evaluate(Trackers.resourceScanScript));
      Trackers.thirdPartyTrackers(hosts, pageHost).forEach(addTracker);
    } catch (_) {}
  }

  @override
  void onUrlChanged(String? url) {
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null || uri.scheme == 'about') return;
    this.url = uri;
    _committed = uri;
    unawaited(_refreshNavState());
    notifyListeners();
  }

  @override
  void onMainFrameError(PageLoadError e) {
    final failed = (e.url != null ? Uri.tryParse(e.url!) : null) ?? _loadingUri;
    final host = failed?.host ?? pageHost;
    // A refused certificate also surfaces as a load error; keep the clearer
    // certificate explanation.
    if (error?.kind == TabErrorKind.certificate && error?.host == host) return;
    final from = _upgradedFrom;
    if (from != null &&
        failed?.scheme == 'https' &&
        failed?.host == from.host &&
        e.kind != PageLoadErrorKind.hostLookup) {
      _showHttpsUnavailable(from);
      return;
    }
    error = TabError(TabErrorKind.network,
        host: host, message: _friendly(e), retryUrl: failed);
    loading = false;
    notifyListeners();
  }

  static String _friendly(PageLoadError e) => switch (e.kind) {
        PageLoadErrorKind.hostLookup =>
          'The address couldn\'t be found. Check the spelling, or your '
              'internet connection.',
        PageLoadErrorKind.connect =>
          'The site refused the connection or isn\'t responding.',
        PageLoadErrorKind.timeout => 'The site took too long to respond.',
        PageLoadErrorKind.tls =>
          'A secure connection couldn\'t be set up with this site.',
        PageLoadErrorKind.other => e.description,
      };

  @override
  Future<void> onCertificateProblem(CertificateProblem p) async {
    final host = p.host.isNotEmpty ? p.host : (_loadingUri?.host ?? pageHost);
    final from = _upgradedFrom;
    if (from != null && from.host == host) {
      // The https version we tried has no valid certificate: offer http
      // rather than a scary warning about a version the user never asked for.
      await p.cancel();
      _showHttpsUnavailable(from);
      return;
    }
    if (browser.certExceptions.contains(host)) {
      await p.proceed();
      return;
    }
    final ui = browser.ui;
    final ok = ui != null &&
        await ui.confirmCertificate(host, p.description,
            isLocal: UrlLogic.isLocalHost(host));
    if (ok) {
      browser.certExceptions.add(host);
      await p.proceed();
      notifyListeners();
    } else {
      await p.cancel();
      error = TabError(TabErrorKind.certificate,
          host: host, message: p.description, retryUrl: _loadingUri);
      loading = false;
      notifyListeners();
    }
  }

  @override
  Future<void> onAlert(String message) async =>
      browser.ui?.alert(pageHost, message);

  @override
  Future<bool> onConfirm(String message) async =>
      await browser.ui?.confirm(pageHost, message) ?? false;

  @override
  Future<String?> onPrompt(String message, String? defaultText) async =>
      browser.ui?.prompt(pageHost, message, defaultText);

  @override
  void dispose() {
    _disposed = true;
    final e = engine;
    final nativeId = e?.nativeId;
    if (nativeId != null) unawaited(browser.blocker.detach(nativeId));
    e?.dispose();
    super.dispose();
  }
}

/// All tabs plus everything the browser remembers.
class BrowserState extends ChangeNotifier {
  BrowserState({
    required this.store,
    required this.engineFactory,
    required this.blocker,
    required this.launcher,
    this.clearCookies,
  });

  final BrowserStore store;
  final PageEngineFactory engineFactory;
  final ContentBlocker blocker;
  final ExternalLauncher launcher;
  final Future<void> Function()? clearCookies;

  BrowserUi? ui;

  final List<BrowserTab> tabs = [];
  int activeIndex = 0;
  BrowserSettings settings = BrowserSettings();
  List<PageEntry> bookmarks = [];
  List<PageEntry> history = [];
  Set<String> insecureAllowed = {};
  Set<String> trackersOff = {};
  int blockedTotal = 0;

  /// Sites whose certificate warning the user overrode (this session only).
  final Set<String> certExceptions = {};

  int _nextTabId = 1;
  StreamSubscription<({int id, String host})>? _hitSub;

  BrowserTab get activeTab => tabs[activeIndex];

  Future<void> init() async {
    settings = store.settings;
    bookmarks = store.bookmarks;
    history = store.history;
    insecureAllowed = store.insecureAllowed;
    trackersOff = store.trackersOff;
    blockedTotal = store.blockedTotal;
    await blocker.setBlocklist(Trackers.domains);
    _hitSub = blocker.hits.listen((hit) {
      for (final t in tabs) {
        if (t.engine?.nativeId == hit.id) t.addTracker(hit.host);
      }
    });
    if (tabs.isEmpty) newTab();
  }

  // ---- tabs ---------------------------------------------------------------

  BrowserTab newTab({Uri? open}) {
    final tab = BrowserTab(this, id: _nextTabId++)..addListener(notifyListeners);
    tabs.add(tab);
    activeIndex = tabs.length - 1;
    notifyListeners();
    if (open != null) unawaited(tab.open(open));
    return tab;
  }

  void selectTab(BrowserTab tab) {
    final i = tabs.indexOf(tab);
    if (i >= 0) {
      activeIndex = i;
      notifyListeners();
    }
  }

  void closeTab(BrowserTab tab) {
    final i = tabs.indexOf(tab);
    if (i < 0) return;
    tabs.removeAt(i);
    tab.removeListener(notifyListeners);
    tab.dispose();
    if (tabs.isEmpty) {
      newTab();
      return;
    }
    if (activeIndex > i || activeIndex >= tabs.length) activeIndex--;
    if (activeIndex < 0) activeIndex = 0;
    notifyListeners();
  }

  void closeAllTabs() {
    for (final t in List.of(tabs)) {
      t.removeListener(notifyListeners);
      t.dispose();
    }
    tabs.clear();
    newTab();
  }

  // ---- bookmarks and history -------------------------------------------

  bool isBookmarked(Uri? uri) =>
      uri != null && bookmarks.any((b) => b.url == uri.toString());

  Future<void> toggleBookmark(BrowserTab tab) async {
    final uri = tab.url;
    if (uri == null || tab.showHome) return;
    if (isBookmarked(uri)) {
      bookmarks.removeWhere((b) => b.url == uri.toString());
    } else {
      bookmarks.insert(0,
          PageEntry(url: uri.toString(), title: tab.displayTitle, time: DateTime.now()));
    }
    notifyListeners();
    await store.saveBookmarks(bookmarks);
  }

  Future<void> removeBookmark(PageEntry entry) async {
    bookmarks.removeWhere((b) => b.url == entry.url);
    notifyListeners();
    await store.saveBookmarks(bookmarks);
  }

  void recordVisit(Uri uri, String title) {
    final url = uri.toString();
    history.removeWhere((h) => h.url == url);
    history.insert(0, PageEntry(url: url, title: title, time: DateTime.now()));
    if (history.length > BrowserStore.maxHistory) {
      history.removeRange(BrowserStore.maxHistory, history.length);
    }
    unawaited(store.saveHistory(history));
  }

  Future<void> removeHistory(PageEntry entry) async {
    history.removeWhere((h) => h.url == entry.url);
    notifyListeners();
    await store.saveHistory(history);
  }

  /// Bookmarks first, then history, matching what was typed.
  List<PageEntry> suggestions(String query, {int limit = 6}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final seen = <String>{};
    final out = <PageEntry>[];
    for (final e in [...bookmarks, ...history]) {
      if (out.length >= limit) break;
      final hay = '${e.url.toLowerCase()} ${e.title.toLowerCase()}';
      if (hay.contains(q) && seen.add(e.url)) out.add(e);
    }
    return out;
  }

  // ---- privacy and security settings -------------------------------------

  bool blockingEnabledFor(String host) =>
      settings.blockTrackers &&
      (host.isEmpty || !trackersOff.contains(Trackers.site(host)));

  Future<void> setTrackersAllowed(String host, bool allowed) async {
    final site = Trackers.site(host);
    allowed ? trackersOff.add(site) : trackersOff.remove(site);
    notifyListeners();
    await store.saveTrackersOff(trackersOff);
  }

  Future<void> allowInsecure(String host) async {
    insecureAllowed.add(host);
    await store.saveInsecureAllowed(insecureAllowed);
    notifyListeners();
  }

  Future<void> removeInsecureException(String host) async {
    insecureAllowed.remove(host);
    notifyListeners();
    await store.saveInsecureAllowed(insecureAllowed);
  }

  void countBlocked(int n) {
    blockedTotal += n;
    unawaited(store.saveBlockedTotal(blockedTotal));
  }

  Future<void> updateSettings(void Function(BrowserSettings s) change) async {
    final jsBefore = settings.javaScript;
    change(settings);
    notifyListeners();
    await store.saveSettings(settings);
    if (settings.javaScript != jsBefore) {
      for (final t in tabs) {
        await t.engine?.setJavaScriptEnabled(settings.javaScript);
      }
    }
  }

  SearchEngine get searchEngine => settings.searchEngine;

  Future<void> clearBrowsingData(
      {bool history = true, bool cookies = true, bool cache = true}) async {
    if (history) {
      this.history.clear();
      await store.saveHistory(this.history);
    }
    if (cookies) await clearCookies?.call();
    if (cache || cookies) {
      for (final t in tabs) {
        await t.engine?.clearData();
      }
    }
    certExceptions.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _hitSub?.cancel();
    for (final t in tabs) {
      t.dispose();
    }
    super.dispose();
  }
}
