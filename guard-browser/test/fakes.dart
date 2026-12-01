import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guard_browser/core/store.dart';
import 'package:guard_browser/engine/content_blocker.dart';
import 'package:guard_browser/engine/page_engine.dart';
import 'package:guard_browser/state/browser_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// A page engine that records what the browser asks for. Tests play the
/// part of the web view by calling [finish], [fail] and the event methods.
class FakeEngine implements PageEngine {
  FakeEngine(this.events, {required this.javaScript, required this.id});

  final PageEvents events;
  final int id;
  bool javaScript;
  bool desktop = false;
  int reloads = 0;
  int cleared = 0;
  bool disposed = false;
  final loads = <Uri>[];
  final _history = <Uri>[];
  int _index = -1;
  String pageTitle = '';
  Object? scanResult;

  /// Built by tests that want a picture of a page (screenshots).
  Widget Function(Uri? url)? viewBuilder;

  Uri? get current => _index >= 0 ? _history[_index] : null;

  /// Lets the fake page view redraw when the "page" changes.
  final shown = ValueNotifier<Uri?>(null);

  /// Simulates a page loading successfully.
  Future<void> finish(Uri uri, {String title = '', Object? scan}) async {
    _history
      ..removeRange(_index + 1, _history.length)
      ..add(uri);
    _index = _history.length - 1;
    pageTitle = title;
    scanResult = scan;
    shown.value = uri;
    events.onPageStarted('$uri');
    events.onProgress(100);
    await events.onPageFinished('$uri');
  }

  void fail(Uri uri, PageLoadErrorKind kind, [String description = 'failed']) =>
      events.onMainFrameError(
          PageLoadError(url: '$uri', description: description, kind: kind));

  @override
  Widget buildView() => ValueListenableBuilder<Uri?>(
        valueListenable: shown,
        builder: (_, url, _) =>
            viewBuilder?.call(url) ??
            Center(child: Text('PAGE ${url ?? ''}', key: Key('page-$id'))),
      );

  @override
  int? get nativeId => id;

  @override
  Future<void> load(Uri uri) async => loads.add(uri);

  @override
  Future<void> reload() async => reloads++;

  @override
  Future<void> goBack() async {
    if (_index > 0) {
      _index--;
      shown.value = current;
      events.onPageStarted('${current!}');
      await events.onPageFinished('${current!}');
    }
  }

  @override
  Future<void> goForward() async {
    if (_index < _history.length - 1) {
      _index++;
      shown.value = current;
      events.onPageStarted('${current!}');
      await events.onPageFinished('${current!}');
    }
  }

  @override
  Future<bool> canGoBack() async => _index > 0;

  @override
  Future<bool> canGoForward() async => _index < _history.length - 1;

  @override
  Future<String?> title() async => pageTitle;

  @override
  Future<Object?> evaluate(String javaScript) async => scanResult;

  @override
  Future<void> setJavaScriptEnabled(bool enabled) async => javaScript = enabled;

  @override
  Future<void> setDesktopMode(bool desktop) async => this.desktop = desktop;

  @override
  Future<void> clearData() async => cleared++;

  @override
  void dispose() => disposed = true;
}

/// Records calls to the native tracker blocker.
class FakeBlocker extends ContentBlocker {
  FakeBlocker() : super(channel: const MethodChannel('test/blocker'));

  final configured = <({int id, bool enabled, String pageHost})>[];
  final attached = <int>[];

  @override
  bool get available => true;

  @override
  Future<void> setBlocklist(List<String> domains) async {}

  @override
  Future<bool> attach(int webViewId) async {
    attached.add(webViewId);
    return true;
  }

  @override
  Future<void> configure(int webViewId,
      {required bool enabled, required String pageHost}) async {
    configured.add((id: webViewId, enabled: enabled, pageHost: pageHost));
  }

  @override
  Future<void> detach(int webViewId) async {}
}

class FakeUi implements BrowserUi {
  bool acceptCertificate = false;
  final certificateQuestions = <String>[];
  final alerts = <String>[];

  @override
  Future<bool> confirmCertificate(String host, String description,
      {required bool isLocal}) async {
    certificateQuestions.add(host);
    return acceptCertificate;
  }

  @override
  Future<void> alert(String host, String message) async => alerts.add(message);

  @override
  Future<bool> confirm(String host, String message) async => true;

  @override
  Future<String?> prompt(String host, String message, String? defaultText) async =>
      'answer';
}

class Harness {
  Harness._(this.state, this.engines, this.launched, this.blocker);

  final BrowserState state;
  final List<FakeEngine> engines;
  final List<Uri> launched;
  final FakeBlocker blocker;

  FakeEngine get engine => engines.last;
  BrowserTab get tab => state.activeTab;

  static Future<BrowserStore> freshStore({bool reset = true}) async {
    if (reset) {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
    }
    return BrowserStore.open();
  }

  static Future<Harness> create({
    BrowserStore? store,
    bool launchSucceeds = true,
    Widget Function(Uri?)? viewBuilder,
  }) async {
    final engines = <FakeEngine>[];
    final launched = <Uri>[];
    final blocker = FakeBlocker();
    var nextId = 100;
    final state = BrowserState(
      store: store ?? await freshStore(),
      engineFactory: (events, {required javaScript}) async {
        final e = FakeEngine(events, javaScript: javaScript, id: nextId++)
          ..viewBuilder = viewBuilder;
        engines.add(e);
        return e;
      },
      blocker: blocker,
      launcher: (uri) async {
        launched.add(uri);
        return launchSucceeds;
      },
      clearCookies: () async {},
    );
    await state.init();
    return Harness._(state, engines, launched, blocker);
  }
}
