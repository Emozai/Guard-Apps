enum DeviceType {
  router('Router'),
  thisDevice('This phone'),
  phone('Phone / tablet'),
  appleDevice('Apple device'),
  computer('Computer'),
  tv('TV / streaming'),
  speaker('Speaker'),
  printer('Printer'),
  camera('Camera'),
  smartHome('Smart-home gadget'),
  console('Game console'),
  storage('Network storage'),
  unknown('Unknown');

  const DeviceType(this.label);
  final String label;
}

/// Where a device's name came from.
enum NameSource {
  mdns('Bonjour / mDNS'),
  netbios('Windows (NetBIOS)'),
  dns('Router DNS');

  const NameSource(this.label);
  final String label;
}

/// A device that answered during a scan.
class NetworkDevice {
  NetworkDevice({
    required this.ip,
    List<int>? openPorts,
    Map<NameSource, String>? names,
    this.isGateway = false,
    this.isSelf = false,
    this.type = DeviceType.unknown,
  })  : openPorts = openPorts ?? [],
        names = names ?? {};

  final String ip;
  final List<int> openPorts;
  final Map<NameSource, String> names;
  final bool isGateway;
  final bool isSelf;
  DeviceType type;

  /// The most descriptive name we found, preferring names devices announce
  /// themselves (mDNS, NetBIOS) over what the router's DNS says.
  String? get bestName =>
      names[NameSource.mdns] ?? names[NameSource.netbios] ?? names[NameSource.dns];

  /// [bestName] without local-network suffixes: "Johns-iPhone.local" ->
  /// "Johns-iPhone".
  String? get displayName {
    final name = bestName;
    if (name == null) return null;
    var n = name.trim();
    while (n.endsWith('.')) {
      n = n.substring(0, n.length - 1);
    }
    final lower = n.toLowerCase();
    for (final suffix in const [
      '.home.arpa', '.localdomain', '.local', '.lan', '.home', '.internal',
    ]) {
      if (lower.endsWith(suffix) && n.length > suffix.length) {
        return n.substring(0, n.length - suffix.length);
      }
    }
    return n;
  }

  /// A key used to remember this device between scans.
  ///
  /// Phones can't read hardware (MAC) addresses any more, so we use the
  /// device's own name when it has one and fall back to its IP address.
  String get identity {
    if (isSelf) return 'self';
    if (isGateway) return 'gateway';
    final name = bestName;
    if (name != null) {
      final normalized = normalizeName(name);
      if (normalized.isNotEmpty) return 'name:$normalized';
    }
    return 'ip:$ip';
  }

  /// "Johns-iPhone.local." and "johns-iphone.lan" both become "johns-iphone".
  static String normalizeName(String name) {
    var n = name.trim().toLowerCase();
    while (n.endsWith('.')) {
      n = n.substring(0, n.length - 1);
    }
    final dot = n.indexOf('.');
    return dot > 0 ? n.substring(0, dot) : n;
  }

  Map<String, dynamic> toJson() => {
        'ip': ip,
        'ports': openPorts,
        'names': {for (final e in names.entries) e.key.name: e.value},
        'gw': isGateway,
        'self': isSelf,
        'type': type.name,
      };

  factory NetworkDevice.fromJson(Map<String, dynamic> j) => NetworkDevice(
        ip: j['ip'] as String,
        openPorts: (j['ports'] as List).cast<int>(),
        names: {
          for (final e in (j['names'] as Map).entries)
            NameSource.values.byName(e.key as String): e.value as String,
        },
        isGateway: j['gw'] as bool? ?? false,
        isSelf: j['self'] as bool? ?? false,
        type: DeviceType.values.asNameMap()[j['type']] ?? DeviceType.unknown,
      );
}

/// What the user told us about a device.
class KnownDevice {
  KnownDevice({required this.identity, this.label, this.trusted = false});

  final String identity;
  String? label;
  bool trusted;

  Map<String, dynamic> toJson() => {
        'id': identity,
        if (label != null) 'label': label,
        'trusted': trusted,
      };

  factory KnownDevice.fromJson(Map<String, dynamic> j) => KnownDevice(
        identity: j['id'] as String,
        label: j['label'] as String?,
        trusted: j['trusted'] as bool? ?? false,
      );
}
