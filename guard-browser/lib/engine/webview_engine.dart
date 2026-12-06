import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import 'page_engine.dart';

/// [PageEngine] backed by the system web view: Android System WebView
/// (Chromium) on Android, WebKit on iOS.
class WebViewPageEngine implements PageEngine {
  WebViewPageEngine._(this._controller);

  final WebViewController _controller;

  static const _desktopUserAgentAndroid =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/142.0.0.0 Safari/537.36';
  static const _desktopUserAgentIos =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/26.0 Safari/605.1.15';

  static Future<PageEngine> create(PageEvents events,
      {required bool javaScript}) async {
    PlatformWebViewControllerCreationParams params =
        const PlatformWebViewControllerCreationParams();
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{
          PlaybackMediaTypes.audio,
          PlaybackMediaTypes.video,
        },
      );
    }
    final controller = WebViewController.fromPlatformCreationParams(params);
    await controller.setJavaScriptMode(
        javaScript ? JavaScriptMode.unrestricted : JavaScriptMode.disabled);
    await controller.setNavigationDelegate(NavigationDelegate(
      onNavigationRequest: (request) async {
        final allow = await events.onNavigationRequest(request.url,
            isMainFrame: request.isMainFrame);
        return allow ? NavigationDecision.navigate : NavigationDecision.prevent;
      },
      onPageStarted: events.onPageStarted,
      onPageFinished: events.onPageFinished,
      onProgress: events.onProgress,
      onUrlChange: (change) => events.onUrlChanged(change.url),
      onWebResourceError: (error) {
        if (error.isForMainFrame == false) return;
        if (_isCancellation(error)) return;
        events.onMainFrameError(PageLoadError(
          url: error.url,
          description: error.description,
          kind: _kind(error.errorType),
        ));
      },
      onSslAuthError: (error) {
        final p = error.platform;
        var host = '';
        if (p is AndroidSslAuthError) host = Uri.tryParse(p.url)?.host ?? '';
        if (p is WebKitSslAuthError) host = p.host;
        events.onCertificateProblem(CertificateProblem(
          host: host,
          description: p.description,
          proceed: error.proceed,
          cancel: error.cancel,
        ));
      },
    ));
    await controller.setOnJavaScriptAlertDialog(
        (request) => events.onAlert(request.message));
    await controller.setOnJavaScriptConfirmDialog(
        (request) => events.onConfirm(request.message));
    await controller.setOnJavaScriptTextInputDialog((request) async =>
        await events.onPrompt(request.message, request.defaultText) ?? '');

    final platform = controller.platform;
    if (platform is AndroidWebViewController) {
      await platform.setMediaPlaybackRequiresUserGesture(true);
      await platform.setAllowFileAccess(false);
    }
    if (platform is WebKitWebViewController) {
      await platform.setAllowsBackForwardNavigationGestures(true);
    }
    return WebViewPageEngine._(controller);
  }

  /// iOS reports interrupted or replaced navigations as errors
  /// (NSURLErrorCancelled -999, WebKit "frame load interrupted" 102).
  static bool _isCancellation(WebResourceError e) =>
      e.errorCode == -999 || (e.errorCode == 102 && !Platform.isAndroid);

  static PageLoadErrorKind _kind(WebResourceErrorType? t) => switch (t) {
        WebResourceErrorType.hostLookup => PageLoadErrorKind.hostLookup,
        WebResourceErrorType.connect => PageLoadErrorKind.connect,
        WebResourceErrorType.timeout => PageLoadErrorKind.timeout,
        WebResourceErrorType.failedSslHandshake => PageLoadErrorKind.tls,
        _ => PageLoadErrorKind.other,
      };

  @override
  Widget buildView() => WebViewWidget(controller: _controller);

  @override
  int? get nativeId {
    final p = _controller.platform;
    if (p is AndroidWebViewController) return p.webViewIdentifier;
    if (p is WebKitWebViewController) return p.webViewIdentifier;
    return null;
  }

  @override
  Future<void> load(Uri uri) => _controller.loadRequest(uri);

  @override
  Future<void> reload() => _controller.reload();

  @override
  Future<void> goBack() => _controller.goBack();

  @override
  Future<void> goForward() => _controller.goForward();

  @override
  Future<bool> canGoBack() => _controller.canGoBack();

  @override
  Future<bool> canGoForward() => _controller.canGoForward();

  @override
  Future<String?> title() => _controller.getTitle();

  @override
  Future<Object?> evaluate(String javaScript) =>
      _controller.runJavaScriptReturningResult(javaScript);

  @override
  Future<void> setJavaScriptEnabled(bool enabled) => _controller.setJavaScriptMode(
      enabled ? JavaScriptMode.unrestricted : JavaScriptMode.disabled);

  @override
  Future<void> setDesktopMode(bool desktop) => _controller.setUserAgent(desktop
      ? (defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS
          ? _desktopUserAgentIos
          : _desktopUserAgentAndroid)
      : null);

  @override
  Future<void> clearData() async {
    await _controller.clearCache();
    await _controller.clearLocalStorage();
  }

  @override
  void dispose() {
    // Stop media and free memory: the native view is released when the
    // controller is garbage-collected.
    _controller.loadRequest(Uri.parse('about:blank')).catchError((_) {});
  }
}

/// Deletes cookies for every tab.
Future<void> clearAllCookies() => WebViewCookieManager().clearCookies();
