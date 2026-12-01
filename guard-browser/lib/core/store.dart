import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'search_engine.dart';

class BrowserSettings {
  BrowserSettings({
    this.searchEngine = SearchEngine.duckDuckGo,
    this.blockTrackers = true,
    this.httpsOnly = true,
    this.javaScript = true,
  });

  SearchEngine searchEngine;
  bool blockTrackers;
  bool httpsOnly;
  bool javaScript;

  Map<String, dynamic> toJson() => {
        'search': searchEngine.name,
        'block': blockTrackers,
        'https': httpsOnly,
        'js': javaScript,
      };

  factory BrowserSettings.fromJson(Map<String, dynamic> j) => BrowserSettings(
        searchEngine: SearchEngine.values.asNameMap()[j['search']] ??
            SearchEngine.duckDuckGo,
        blockTrackers: j['block'] as bool? ?? true,
        httpsOnly: j['https'] as bool? ?? true,
        javaScript: j['js'] as bool? ?? true,
      );
}

/// A saved page: used for both bookmarks and history.
class PageEntry {
  const PageEntry({required this.url, required this.title, required this.time});

  final String url;
  final String title;
  final DateTime time;

  Uri get uri => Uri.parse(url);

  Map<String, dynamic> toJson() =>
      {'u': url, 't': title, 'at': time.millisecondsSinceEpoch};

  factory PageEntry.fromJson(Map<String, dynamic> j) => PageEntry(
        url: j['u'] as String,
        title: j['t'] as String? ?? '',
        time: DateTime.fromMillisecondsSinceEpoch(j['at'] as int? ?? 0),
      );
}

/// Everything the browser remembers, kept on the phone only.
class BrowserStore {
  BrowserStore(this._prefs);

  final SharedPreferencesWithCache _prefs;

  static const _kSettings = 'settings';
  static const _kBookmarks = 'bookmarks';
  static const _kHistory = 'history';
  static const _kInsecureOk = 'insecure_allowed';
  static const _kTrackersOff = 'trackers_off';
  static const _kBlockedTotal = 'blocked_total';

  static const maxHistory = 1000;

  static Future<BrowserStore> open() async => BrowserStore(
        await SharedPreferencesWithCache.create(
          cacheOptions: const SharedPreferencesWithCacheOptions(allowList: {
            _kSettings, _kBookmarks, _kHistory, _kInsecureOk, _kTrackersOff,
            _kBlockedTotal,
          }),
        ),
      );

  T _read<T>(String key, T Function(Object? json) parse, T fallback) {
    final raw = _prefs.getString(key);
    if (raw == null) return fallback;
    try {
      return parse(jsonDecode(raw));
    } catch (_) {
      return fallback;
    }
  }

  Future<void> _write(String key, Object value) =>
      _prefs.setString(key, jsonEncode(value));

  BrowserSettings get settings => _read(
      _kSettings,
      (j) => BrowserSettings.fromJson(j! as Map<String, dynamic>),
      BrowserSettings());
  Future<void> saveSettings(BrowserSettings s) => _write(_kSettings, s.toJson());

  List<PageEntry> _entries(String key) => _read(
      key,
      (j) => (j! as List)
          .map((e) => PageEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
      <PageEntry>[]);

  List<PageEntry> get bookmarks => _entries(_kBookmarks);
  Future<void> saveBookmarks(List<PageEntry> b) =>
      _write(_kBookmarks, b.map((e) => e.toJson()).toList());

  /// Newest first.
  List<PageEntry> get history => _entries(_kHistory);
  Future<void> saveHistory(List<PageEntry> h) => _write(_kHistory,
      h.take(maxHistory).map((e) => e.toJson()).toList());

  Set<String> _set(String key) =>
      _read(key, (j) => (j! as List).cast<String>().toSet(), <String>{});

  /// Sites the user chose to open without HTTPS.
  Set<String> get insecureAllowed => _set(_kInsecureOk);
  Future<void> saveInsecureAllowed(Set<String> s) =>
      _write(_kInsecureOk, s.toList()..sort());

  /// Sites where the user turned tracker blocking off.
  Set<String> get trackersOff => _set(_kTrackersOff);
  Future<void> saveTrackersOff(Set<String> s) =>
      _write(_kTrackersOff, s.toList()..sort());

  int get blockedTotal => _prefs.getInt(_kBlockedTotal) ?? 0;
  Future<void> saveBlockedTotal(int n) => _prefs.setInt(_kBlockedTotal, n);
}
