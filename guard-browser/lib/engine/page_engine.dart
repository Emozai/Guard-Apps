import 'dart:async';

import 'package:flutter/widgets.dart';

/// Why a page failed to load.
class PageLoadError {
  const PageLoadError({
    required this.url,
    required this.description,
    this.kind = PageLoadErrorKind.other,
  });

  final String? url;
  final String description;
  final PageLoadErrorKind kind;
}

enum PageLoadErrorKind { hostLookup, connect, timeout, tls, other }

/// A certificate problem the user has to decide about.
class CertificateProblem {
  CertificateProblem({
    required this.host,
    required this.description,
    required this.proceed,
    required this.cancel,
  });

  /// May be empty if the platform didn't say which site it was.
  final String host;
  final String description;
  final Future<void> Function() proceed;
  final Future<void> Function() cancel;
}

/// Callbacks from a page engine to the tab that owns it.
abstract class PageEvents {
  /// Return true to let the navigation happen.
  FutureOr<bool> onNavigationRequest(String url, {required bool isMainFrame});
  void onPageStarted(String url);
  Future<void> onPageFinished(String url);
  void onProgress(int percent);
  void onUrlChanged(String? url);
  void onMainFrameError(PageLoadError error);
  void onCertificateProblem(CertificateProblem problem);
  Future<void> onAlert(String message);
  Future<bool> onConfirm(String message);
  Future<String?> onPrompt(String message, String? defaultText);
}

/// What the browser needs from a web view. The real one wraps
/// `webview_flutter`; tests use a fake.
abstract class PageEngine {
  /// The widget that shows the page.
  Widget buildView();

  /// Identifier of the native web view, used to attach the tracker blocker.
  int? get nativeId;

  Future<void> load(Uri uri);
  Future<void> reload();
  Future<void> goBack();
  Future<void> goForward();
  Future<bool> canGoBack();
  Future<bool> canGoForward();
  Future<String?> title();
  Future<Object?> evaluate(String javaScript);
  Future<void> setJavaScriptEnabled(bool enabled);
  Future<void> setDesktopMode(bool desktop);

  /// Clears this engine's cache and local storage.
  Future<void> clearData();
  void dispose();
}

typedef PageEngineFactory = Future<PageEngine> Function(
    PageEvents events, {required bool javaScript});
