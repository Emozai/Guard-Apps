/// Helpers for IPv4 address math.
///
/// Only IPv4 is scanned: home networks almost always use it for local
/// devices, and IPv6 subnets are far too large to sweep address by address.
class Ipv4 {
  Ipv4._();

  /// Parses dotted-quad text ("192.168.1.10") into a 32-bit integer.
  static int? parse(String? text) {
    if (text == null) return null;
    final parts = text.trim().split('.');
    if (parts.length != 4) return null;
    var value = 0;
    for (final part in parts) {
      final n = int.tryParse(part);
      if (n == null || n < 0 || n > 255) return null;
      value = (value << 8) | n;
    }
    return value;
  }

  static String format(int value) => [
        (value >> 24) & 0xff,
        (value >> 16) & 0xff,
        (value >> 8) & 0xff,
        value & 0xff,
      ].join('.');

  /// Number of leading 1-bits in a netmask, or null if the mask is not a
  /// valid contiguous netmask (e.g. 255.0.255.0).
  static int? prefixFromMask(int mask) {
    var prefix = 0;
    var seenZero = false;
    for (var bit = 31; bit >= 0; bit--) {
      final set = (mask >> bit) & 1 == 1;
      if (set && seenZero) return null;
      if (set) {
        prefix++;
      } else {
        seenZero = true;
      }
    }
    return prefix;
  }

  static int maskFromPrefix(int prefix) =>
      prefix == 0 ? 0 : (0xffffffff << (32 - prefix)) & 0xffffffff;

  static bool inCidr(int ip, String base, int prefix) {
    final b = parse(base)!;
    final m = maskFromPrefix(prefix);
    return (ip & m) == (b & m);
  }

  /// RFC 1918 private ranges.
  static bool isPrivate(int ip) =>
      inCidr(ip, '10.0.0.0', 8) ||
      inCidr(ip, '172.16.0.0', 12) ||
      inCidr(ip, '192.168.0.0', 16);

  /// Carrier-grade NAT range used by many ISPs (RFC 6598).
  static bool isCgnat(int ip) => inCidr(ip, '100.64.0.0', 10);

  /// 0.0.0.0/8 and 127.0.0.0/8: what DNS filters such as Pi-hole answer
  /// for blocked names.
  static bool isBlockAddress(int ip) =>
      inCidr(ip, '0.0.0.0', 8) || inCidr(ip, '127.0.0.0', 8);

  static bool isLinkLocal(int ip) => inCidr(ip, '169.254.0.0', 16);

  /// True for addresses that should never be the answer for a public
  /// website: private LAN ranges, CGNAT and link-local.
  static bool isLocalOnly(int ip) =>
      isPrivate(ip) || isCgnat(ip) || isLinkLocal(ip);
}

/// The set of addresses the scanner will probe.
class ScanRange {
  ScanRange._({
    required this.localIp,
    required this.network,
    required this.prefix,
    required this.hosts,
    required this.truncated,
  });

  final String localIp;
  final int network;
  final int prefix;

  /// Every usable host address in the range, including this device's own.
  final List<String> hosts;

  /// True when the real subnet was bigger than we are willing to sweep and
  /// only the /24 around this device was used.
  final bool truncated;

  String get cidr => '${Ipv4.format(network)}/$prefix';

  /// Typical router address (first usable host), used when the OS
  /// doesn't report a gateway.
  String get guessedGateway => Ipv4.format(network + 1);

  /// Builds the range from this device's IP and netmask. Subnets larger
  /// than [maxPrefix] (default /22 = 1022 hosts) are narrowed to the /24
  /// that contains this device, which keeps a phone scan under a minute.
  factory ScanRange.compute(String localIp, String? mask, {int maxPrefix = 22}) {
    final ip = Ipv4.parse(localIp);
    if (ip == null) {
      throw ArgumentError.value(localIp, 'localIp', 'not an IPv4 address');
    }
    var prefix = Ipv4.prefixFromMask(Ipv4.parse(mask) ?? 0) ?? 24;
    var truncated = false;
    if (prefix < maxPrefix) {
      prefix = 24;
      truncated = true;
    } else if (prefix > 30) {
      // /31 and /32 are point-to-point links, not a LAN; fall back.
      prefix = 24;
    }
    final m = Ipv4.maskFromPrefix(prefix);
    final network = ip & m;
    final broadcast = network | (~m & 0xffffffff);
    final hosts = <String>[
      for (var h = network + 1; h < broadcast; h++) Ipv4.format(h),
    ];
    return ScanRange._(
      localIp: localIp,
      network: network,
      prefix: prefix,
      hosts: hosts,
      truncated: truncated,
    );
  }
}
