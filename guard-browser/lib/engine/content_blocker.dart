import 'dart:async';

import 'package:flutter/services.dart';

/// Talks to the native tracker blockers:
///  * Android: a WebViewClient wrapper that refuses requests to tracker
///    domains (MainActivity.kt).
///  * iOS: a WebKit content rule list, the mechanism Safari content
///    blockers use (AppDelegate.swift).
class ContentBlocker {
  ContentBlocker({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('guard_browser/blocker') {
    _channel.setMethodCallHandler(_onCall);
  }

  final MethodChannel _channel;
  final _hits = StreamController<({int id, String host})>.broadcast();
  bool _available = false;

  /// Requests blocked by the native layer (Android reports each one; iOS
  /// content blockers don't report hits).
  Stream<({int id, String host})> get hits => _hits.stream;

  /// Whether the platform supports blocking (false in tests, or Android
  /// older than 8.0).
  bool get available => _available;

  Future<dynamic> _onCall(MethodCall call) async {
    if (call.method == 'blocked') {
      final args = (call.arguments as Map).cast<String, Object?>();
      _hits.add((id: (args['id']! as num).toInt(), host: args['host']! as String));
    }
  }

  Future<void> setBlocklist(List<String> domains) async {
    try {
      _available =
          await _channel.invokeMethod<bool>('setBlocklist', {'domains': domains}) ??
              false;
    } on MissingPluginException {
      _available = false;
    } on PlatformException {
      _available = false;
    }
  }

  Future<bool> attach(int webViewId) => _invoke('attach', {'id': webViewId});

  /// Turns blocking on or off for one tab, before it loads a page on
  /// [pageHost].
  Future<void> configure(int webViewId,
          {required bool enabled, required String pageHost}) =>
      _invoke('configure',
          {'id': webViewId, 'enabled': enabled, 'pageHost': pageHost});

  Future<void> detach(int webViewId) => _invoke('detach', {'id': webViewId});

  Future<bool> _invoke(String method, Map<String, Object?> args) async {
    if (!_available) return false;
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
