import 'package:material_ui/material_ui.dart';

import '../core/url_logic.dart';
import '../state/browser_state.dart';

class BrowserScope extends InheritedNotifier<BrowserState> {
  const BrowserScope({super.key, required BrowserState state, required super.child})
      : super(notifier: state);

  static BrowserState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BrowserScope>()!.notifier!;
}

class SecurityStyle {
  const SecurityStyle(this.icon, this.color, this.label, this.explanation);

  final IconData icon;
  final Color color;
  final String label;
  final String explanation;

  static SecurityStyle of(BuildContext context, SiteSecurity s) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final green = dark ? const Color(0xFF81C995) : const Color(0xFF1E8E3E);
    final red = dark ? const Color(0xFFF28B82) : const Color(0xFFC5221F);
    final amber = dark ? const Color(0xFFFCC934) : const Color(0xFFB06000);
    return switch (s) {
      SiteSecurity.none => SecurityStyle(Icons.search,
          scheme.onSurfaceVariant, '', ''),
      SiteSecurity.secure => SecurityStyle(Icons.lock, green,
          'Connection is secure',
          'Information you send to this site (passwords, card numbers) is '
              'encrypted and the site proved its identity with a valid '
              'certificate.'),
      SiteSecurity.insecure => SecurityStyle(Icons.lock_open, red,
          'Not secure',
          'This site doesn\'t use encryption. Anyone on your network, or '
              'your internet provider, could read or change what you see '
              'and send. Don\'t enter passwords or personal details.'),
      SiteSecurity.localInsecure => SecurityStyle(Icons.router, amber,
          'Local device, not encrypted',
          'This is a device on your own network, such as your router or '
              'printer. These usually don\'t use encryption. That\'s normal '
              'at home, but avoid doing this on public Wi-Fi.'),
      SiteSecurity.certificateError => SecurityStyle(Icons.gpp_bad, red,
          'Certificate not trusted',
          'You chose to continue even though this site\'s security '
              'certificate couldn\'t be verified. Someone could be '
              'impersonating the site.'),
    };
  }
}

/// A round badge with the site's first letter, standing in for a favicon.
class SiteAvatar extends StatelessWidget {
  const SiteAvatar({super.key, required this.url, this.radius = 18});

  final String url;
  final double radius;

  static const _palette = [
    Color(0xFF3B6FD4), Color(0xFF00897B), Color(0xFF8E24AA), Color(0xFFD81B60),
    Color(0xFFF4511E), Color(0xFF6D4C41), Color(0xFF3949AB), Color(0xFF43A047),
  ];

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(url);
    final host = uri == null || uri.host.isEmpty ? url : UrlLogic.displayHost(uri);
    final letter = host.isEmpty ? '?' : host[0].toUpperCase();
    final color = _palette[host.codeUnits.fold(0, (a, b) => a + b) % _palette.length];
    return CircleAvatar(
      radius: radius,
      backgroundColor: color,
      child: Text(letter,
          style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: radius * 0.9)),
    );
  }
}

String shortUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return url;
  final path = uri.path == '/' ? '' : uri.path;
  return '${UrlLogic.displayHost(uri)}$path';
}

String formatAgo(DateTime t, {DateTime? now}) {
  now ??= DateTime.now();
  final d = now.difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  if (d.inDays < 7) return '${d.inDays} d ago';
  return '${t.day}/${t.month}/${t.year}';
}
