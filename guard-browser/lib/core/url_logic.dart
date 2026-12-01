import 'search_engine.dart';

/// How safe the connection to the current page is.
enum SiteSecurity {
  /// No page (new tab).
  none,

  /// HTTPS with a valid certificate.
  secure,

  /// Plain HTTP on the internet: anyone on the network can read or change it.
  insecure,

  /// Plain HTTP to a device at home (router, printer…). Normal, but still
  /// unencrypted.
  localInsecure,

  /// HTTPS where the user chose to continue past a certificate warning.
  certificateError,
}

/// Turning what the user typed into a web address, and the HTTPS-only rules.
class UrlLogic {
  UrlLogic._();

  static final _scheme = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]*):');
  static final _hostPort = RegExp(r'^[^\s/:?#]+:\d+(?:[/?#]|$)');
  static final _label = RegExp(r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?$');
  static final _tld = RegExp(r'^([a-z]{2,63}|xn--[a-z0-9-]{1,59})$');

  /// Schemes handed to other apps (mail, phone, maps, app stores…).
  static const externalSchemes = {
    'mailto', 'tel', 'sms', 'geo', 'maps', 'market', 'intent', 'itms-apps',
    'itms-appss', 'facetime', 'whatsapp', 'tg', 'zoomus', 'spotify',
  };

  /// Returns the address to open for [input]: a URL if it looks like one,
  /// otherwise a search with [engine]. Null for empty input.
  static Uri? fromInput(String input, SearchEngine engine) {
    final text = input.trim();
    if (text.isEmpty) return null;

    final scheme = _scheme.firstMatch(text)?.group(1)?.toLowerCase();
    if (scheme != null && !_hostPort.hasMatch(text)) {
      if (scheme == 'http' || scheme == 'https') {
        final uri = Uri.tryParse(text);
        if (uri != null && uri.host.isNotEmpty && !text.contains(' ')) {
          return uri;
        }
        return engine.searchUri(text);
      }
      if (scheme == 'about' && text.toLowerCase() == 'about:blank') {
        return Uri.parse('about:blank');
      }
      if (externalSchemes.contains(scheme) && !text.contains(' ')) {
        return Uri.tryParse(text) ?? engine.searchUri(text);
      }
      // javascript:, file:, data: and anything unknown are searched for
      // rather than run.
      return engine.searchUri(text);
    }

    if (text.contains(RegExp(r'\s'))) return engine.searchUri(text);
    final candidate = Uri.tryParse('http://$text');
    if (candidate == null || candidate.host.isEmpty) {
      return engine.searchUri(text);
    }
    final host = candidate.host;
    if (!looksLikeHost(host, explicitPort: candidate.hasPort)) {
      return engine.searchUri(text);
    }
    return isLocalHost(host) ? candidate : _withScheme(candidate, 'https');
  }

  static bool looksLikeHost(String host, {bool explicitPort = false}) {
    final h = host.toLowerCase();
    if (h == 'localhost' || isIpv4(h) || h.contains(':')) return true;
    final labels = h.split('.');
    if (labels.length < 2) return explicitPort; // "nas:5000" is a host
    if (!labels.every(_label.hasMatch)) return false;
    return _tld.hasMatch(labels.last);
  }

  static bool isIpv4(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return false;
    return parts.every((p) {
      final n = int.tryParse(p);
      return n != null && n >= 0 && n <= 255 && p == '$n';
    });
  }

  /// Addresses that belong to the home network or this device. These are
  /// opened over plain HTTP without an HTTPS upgrade, because routers,
  /// printers and NAS boxes rarely have real certificates.
  static bool isLocalHost(String host) {
    final h = host.toLowerCase();
    if (h == 'localhost' || (!h.contains('.') && !h.contains(':'))) return true;
    for (final suffix in const [
      '.local', '.lan', '.home', '.home.arpa', '.internal', '.localdomain',
      '.localhost',
    ]) {
      if (h.endsWith(suffix)) return true;
    }
    if (isIpv4(h)) {
      final p = h.split('.').map(int.parse).toList();
      return p[0] == 10 ||
          p[0] == 127 ||
          (p[0] == 172 && p[1] >= 16 && p[1] <= 31) ||
          (p[0] == 192 && p[1] == 168) ||
          (p[0] == 169 && p[1] == 254);
    }
    if (h.contains(':')) {
      return h == '::1' || h.startsWith('fe80:') || RegExp(r'^f[cd]').hasMatch(h);
    }
    return false;
  }

  /// The HTTPS version of [uri] if HTTPS-only mode should upgrade it, or
  /// null if it should load as-is.
  static Uri? httpsUpgrade(Uri uri, {Set<String> allowedInsecure = const {}}) {
    if (uri.scheme != 'http') return null;
    if (isLocalHost(uri.host) || allowedInsecure.contains(uri.host)) {
      return null;
    }
    return _withScheme(uri, 'https');
  }

  static Uri _withScheme(Uri uri, String scheme) => Uri(
        scheme: scheme,
        userInfo: uri.userInfo.isEmpty ? null : uri.userInfo,
        host: uri.host,
        port: uri.hasPort ? uri.port : null,
        path: uri.path.isEmpty ? '/' : uri.path,
        query: uri.hasQuery ? uri.query : null,
        fragment: uri.hasFragment ? uri.fragment : null,
      );

  static SiteSecurity securityOf(Uri? uri, {bool certificateError = false}) {
    if (uri == null || uri.scheme == 'about') return SiteSecurity.none;
    if (uri.scheme == 'https') {
      return certificateError
          ? SiteSecurity.certificateError
          : SiteSecurity.secure;
    }
    if (uri.scheme == 'http') {
      return isLocalHost(uri.host)
          ? SiteSecurity.localInsecure
          : SiteSecurity.insecure;
    }
    return SiteSecurity.none;
  }

  /// "www.example.com" -> "example.com", for the address bar.
  static String displayHost(Uri uri) {
    final host = uri.host;
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  /// For Android `intent://` links: the web page the app suggests opening
  /// when the target app isn't installed.
  static Uri? intentFallback(String intentUrl) {
    final m = RegExp(r';S\.browser_fallback_url=([^;]+)').firstMatch(intentUrl);
    if (m == null) return null;
    final uri = Uri.tryParse(Uri.decodeComponent(m.group(1)!));
    return (uri != null && (uri.scheme == 'https' || uri.scheme == 'http'))
        ? uri
        : null;
  }
}
