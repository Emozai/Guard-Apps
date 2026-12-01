import 'dart:async';
import 'dart:io';
import 'dart:math';

import '../models/finding.dart';
import '../util/ipv4.dart';

typedef LookupFn = Future<List<InternetAddress>> Function(String host);
typedef ReverseFn = Future<String?> Function(String ip);

Future<List<InternetAddress>> systemLookup(String host) =>
    InternetAddress.lookup(host, type: InternetAddressType.IPv4);

Future<String?> systemReverse(String ip) async {
  try {
    final r = await InternetAddress(ip).reverse();
    return r.host == ip ? null : r.host;
  } catch (_) {
    return null;
  }
}

/// Checks whether DNS answers on this network can be trusted.
///
/// A hacked router very often has its DNS setting changed to a server run
/// by the attacker, who can then send you to fake banking or login pages.
class DnsChecker {
  DnsChecker({
    LookupFn? lookup,
    ReverseFn? reverse,
    this.timeout = const Duration(seconds: 6),
    Random? random,
  })  : _lookup = lookup ?? systemLookup,
        _reverse = reverse ?? systemReverse,
        _random = random ?? Random();

  final LookupFn _lookup;
  final ReverseFn _reverse;
  final Duration timeout;
  final Random _random;

  Future<List<CheckResult>> run() => Future.wait([
        knownAnswer('dns-cloudflare', 'one.one.one.one', {'1.1.1.1', '1.0.0.1'},
            'Cloudflare'),
        knownAnswer('dns-google', 'dns.google', {'8.8.8.8', '8.8.4.4'}, 'Google'),
        madeUpName(),
        resolverIdentity(),
      ]);

  Future<List<String>?> _ipv4(String host) async {
    try {
      final r = await _lookup(host).timeout(timeout);
      return r
          .where((a) => a.type == InternetAddressType.IPv4)
          .map((a) => a.address)
          .toList();
    } on SocketException {
      return null;
    } on TimeoutException {
      return null;
    }
  }

  /// These names have had the same fixed addresses for years. Any other
  /// answer means something between you and the internet is rewriting DNS.
  Future<CheckResult> knownAnswer(
      String id, String host, Set<String> expected, String owner) async {
    final title = 'DNS gives genuine answers ($owner test)';
    final got = await _ipv4(host);
    if (got == null || got.isEmpty) {
      return CheckResult(
        id: id,
        title: title,
        status: CheckStatus.skipped,
        detail: 'Could not look up $host. Is the internet connection working?',
      );
    }
    final unexpected = got.where((ip) => !expected.contains(ip)).toList();
    if (unexpected.isEmpty) {
      return CheckResult(
        id: id,
        title: title,
        status: CheckStatus.pass,
        detail: '$host → ${got.join(', ')}, which is correct.',
      );
    }
    if (unexpected.every((ip) => Ipv4.isBlockAddress(Ipv4.parse(ip)!))) {
      return CheckResult(
        id: id,
        title: title,
        status: CheckStatus.warn,
        detail: '$host is blocked (answered ${got.join(', ')}). A DNS filter '
            'such as Pi-hole, NextDNS or parental controls is active.',
        advice: 'Fine if you or your ISP set up filtering. If not, check the '
            'DNS servers in your router settings.',
      );
    }
    return CheckResult(
      id: id,
      title: title,
      status: CheckStatus.fail,
      detail: '$host should be ${expected.join(' or ')}, but your network '
          'answered ${got.join(', ')}. Something is rewriting DNS answers. '
          'This is a classic sign of a hijacked router.',
      advice: 'Log in to your router and check its DNS settings. They should '
          'be automatic (your ISP) or a provider you chose, such as 1.1.1.1, '
          '8.8.8.8 or 9.9.9.9. If you see servers you don\'t recognize, '
          'follow the "Think you\'ve been hacked?" steps in the Guide tab.',
    );
  }

  /// A random name that cannot exist should fail to resolve.
  Future<CheckResult> madeUpName() async {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final label = 'hng-${List.generate(16, (_) => chars[_random.nextInt(chars.length)]).join()}';
    final host = '$label.example.com';
    const title = 'Made-up web addresses are not redirected';
    try {
      final r = await _lookup(host).timeout(timeout);
      if (r.isEmpty) {
        return const CheckResult(
            id: 'dns-nxdomain',
            title: title,
            status: CheckStatus.pass,
            detail: 'A non-existent address correctly failed to resolve.');
      }
      final ips = r.map((a) => a.address).join(', ');
      if (r.every((a) => Ipv4.isBlockAddress(Ipv4.parse(a.address) ?? 1))) {
        return CheckResult(
            id: 'dns-nxdomain',
            title: title,
            status: CheckStatus.pass,
            detail: 'A non-existent address resolved to $ips, which is how '
                'some DNS filters answer. No redirection.');
      }
      return CheckResult(
        id: 'dns-nxdomain',
        title: title,
        status: CheckStatus.warn,
        detail: 'A made-up address ($host) resolved to $ips instead of '
            'failing. Your ISP or router is redirecting failed lookups. Some '
            'ISPs do this to show ads; malicious DNS servers do it too.',
        advice: 'If your router\'s DNS servers are your ISP\'s, this is '
            'probably the ISP. Using 1.1.1.1 or 9.9.9.9 in the router stops '
            'it.',
      );
    } on SocketException {
      return const CheckResult(
          id: 'dns-nxdomain',
          title: title,
          status: CheckStatus.pass,
          detail: 'A non-existent address correctly failed to resolve.');
    } on TimeoutException {
      return const CheckResult(
          id: 'dns-nxdomain',
          title: title,
          status: CheckStatus.skipped,
          detail: 'The DNS lookup timed out.');
    }
  }

  /// Asks Akamai which DNS resolver contacted it on our behalf, so the user
  /// can see who is answering their DNS lookups.
  Future<CheckResult> resolverIdentity() async {
    const title = 'Who answers your DNS lookups';
    final got = await _ipv4('whoami.akamai.net');
    if (got == null || got.isEmpty) {
      return const CheckResult(
          id: 'dns-resolver',
          title: title,
          status: CheckStatus.skipped,
          detail: 'Could not identify the DNS resolver.');
    }
    final ip = got.first;
    final name = await _reverse(ip).timeout(timeout, onTimeout: () => null);
    final provider = describeResolver(ip, name);
    return CheckResult(
      id: 'dns-resolver',
      title: title,
      status: CheckStatus.info,
      detail: 'Your lookups are answered by $ip'
          '${name != null ? ' ($name)' : ''}'
          '${provider != null ? ' — $provider' : ''}.',
      advice: 'This is normally your internet provider, or a service you '
          'chose such as Cloudflare, Google or Quad9. If it is a company you '
          'have never heard of, check your router\'s DNS settings.',
    );
  }

  static String? describeResolver(String ip, String? reverseName) {
    final n = (reverseName ?? '').toLowerCase();
    if (n.contains('google')) return 'Google Public DNS';
    if (n.contains('cloudflare')) return 'Cloudflare';
    if (n.contains('opendns') || n.contains('umbrella')) return 'Cisco OpenDNS';
    if (n.contains('quad9') || n.contains('pch.net')) return 'Quad9';
    if (n.contains('nextdns')) return 'NextDNS';
    final v = Ipv4.parse(ip);
    if (v == null) return null;
    if (Ipv4.inCidr(v, '172.253.0.0', 16) || Ipv4.inCidr(v, '74.125.0.0', 16)) {
      return 'Google Public DNS';
    }
    if (Ipv4.inCidr(v, '162.158.0.0', 15) || Ipv4.inCidr(v, '172.64.0.0', 13) ||
        Ipv4.inCidr(v, '108.162.192.0', 18)) {
      return 'Cloudflare';
    }
    if (Ipv4.inCidr(v, '208.67.216.0', 21)) return 'Cisco OpenDNS';
    return null;
  }
}

/// Opens secure (HTTPS) connections to big, well-known sites and checks
/// that their certificates are genuine. If someone is intercepting traffic
/// on the network ("man in the middle"), these checks fail.
class HttpsChecker {
  HttpsChecker({
    LookupFn? lookup,
    this.timeout = const Duration(seconds: 8),
    Map<String, String>? sites,
  })  : _lookup = lookup ?? systemLookup,
        sites = sites ?? defaultSites;

  static const defaultSites = {
    'www.google.com': 'Google',
    'www.apple.com': 'Apple',
    'www.microsoft.com': 'Microsoft',
    'www.paypal.com': 'PayPal',
    'www.amazon.com': 'Amazon',
  };

  final LookupFn _lookup;
  final Duration timeout;
  final Map<String, String> sites;

  Future<List<CheckResult>> run() =>
      Future.wait([for (final e in sites.entries) check(e.key, e.value)]);

  Future<CheckResult> check(String host, String label) async {
    final id = 'https-$host';
    final title = 'Secure connection to $label';

    List<InternetAddress> addrs;
    try {
      addrs = await _lookup(host).timeout(timeout);
    } catch (_) {
      return CheckResult(
          id: id,
          title: title,
          status: CheckStatus.skipped,
          detail: 'Could not look up $host.');
    }
    final v4 = addrs
        .where((a) => a.type == InternetAddressType.IPv4)
        .map((a) => a.address)
        .toList();
    final local = v4.where((ip) => Ipv4.isLocalOnly(Ipv4.parse(ip)!)).toList();
    if (local.isNotEmpty) {
      return CheckResult(
        id: id,
        title: title,
        status: CheckStatus.fail,
        detail: '$host points to ${local.join(', ')}, an address inside a '
            'local network. Real $label servers are never there. DNS is '
            'sending you to a device that is pretending to be $label.',
        advice: 'Check the DNS settings in your router and follow the '
            '"Think you\'ve been hacked?" steps in the Guide tab.',
      );
    }
    if (v4.isNotEmpty &&
        v4.every((ip) => Ipv4.isBlockAddress(Ipv4.parse(ip)!))) {
      return CheckResult(
          id: id,
          title: title,
          status: CheckStatus.warn,
          detail: '$host is blocked by a DNS filter (answered ${v4.join(', ')}).');
    }

    X509Certificate? rejected;
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..badCertificateCallback = (cert, h, p) {
        rejected = cert;
        return false; // never accept a bad certificate
      };
    try {
      final req = await client.headUrl(Uri.https(host, '/')).timeout(timeout);
      req.followRedirects = false;
      final res = await req.close().timeout(timeout);
      final issuer = organization(res.certificate?.issuer);
      await res.drain<void>().catchError((_) {});
      return CheckResult(
        id: id,
        title: title,
        status: CheckStatus.pass,
        detail: 'Certificate is genuine'
            '${issuer != null ? ' (issued by $issuer)' : ''}.',
      );
    } on HandshakeException catch (e) {
      return _intercepted(id, title, host, label, rejected, e.message);
    } on TlsException catch (e) {
      return _intercepted(id, title, host, label, rejected, e.message);
    } catch (_) {
      return CheckResult(
          id: id,
          title: title,
          status: CheckStatus.skipped,
          detail: 'Could not connect to $host.');
    } finally {
      client.close(force: true);
    }
  }

  CheckResult _intercepted(String id, String title, String host, String label,
      X509Certificate? cert, String message) {
    final issuer = organization(cert?.issuer) ?? cert?.issuer;
    return CheckResult(
      id: id,
      title: title,
      status: CheckStatus.fail,
      detail: 'The security certificate for $host was NOT genuine'
          '${issuer != null ? ' (presented by "$issuer")' : ''}. Someone on '
          'this network may be intercepting encrypted traffic.',
      advice: 'First check that your phone\'s date and time are correct (a '
          'wrong clock causes the same error). If they are, do not log in to '
          'anything on this network until you have checked your router, and '
          'follow the "Think you\'ve been hacked?" steps in the Guide tab.',
    );
  }

  /// "/C=US/O=Google Trust Services/CN=WR2" -> "Google Trust Services"
  static String? organization(String? dn) {
    if (dn == null) return null;
    final m = RegExp(r'(?:^|[/,]\s*)O=([^/,]+)').firstMatch(dn);
    if (m != null) return m.group(1)!.trim();
    final cn = RegExp(r'(?:^|[/,]\s*)CN=([^/,]+)').firstMatch(dn);
    return cn?.group(1)?.trim();
  }
}
