import 'device.dart';
import 'finding.dart';

/// A port forward the router created through UPnP.
class PortMapping {
  const PortMapping({
    required this.protocol,
    required this.externalPort,
    required this.internalClient,
    required this.internalPort,
    this.description = '',
    this.enabled = true,
    this.remoteHost = '',
    this.leaseSeconds = 0,
  });

  final String protocol;
  final int externalPort;
  final String internalClient;
  final int internalPort;
  final String description;
  final bool enabled;

  /// Empty means "anyone on the internet".
  final String remoteHost;
  final int leaseSeconds;

  /// Builds a mapping from the fields of a GetGenericPortMappingEntry reply.
  factory PortMapping.fromSoap(Map<String, String> v) => PortMapping(
        protocol: (v['NewProtocol'] ?? '?').toUpperCase(),
        externalPort: int.tryParse(v['NewExternalPort'] ?? '') ?? 0,
        internalClient: v['NewInternalClient'] ?? '',
        internalPort: int.tryParse(v['NewInternalPort'] ?? '') ?? 0,
        description: v['NewPortMappingDescription'] ?? '',
        enabled: (v['NewEnabled'] ?? '1') != '0',
        remoteHost: v['NewRemoteHost'] ?? '',
        leaseSeconds: int.tryParse(v['NewLeaseDuration'] ?? '') ?? 0,
      );

  String get key => '$protocol:$externalPort->$internalClient:$internalPort';

  Map<String, dynamic> toJson() => {
        'proto': protocol,
        'ext': externalPort,
        'client': internalClient,
        'int': internalPort,
        'desc': description,
        'on': enabled,
        'remote': remoteHost,
        'lease': leaseSeconds,
      };

  factory PortMapping.fromJson(Map<String, dynamic> j) => PortMapping(
        protocol: j['proto'] as String,
        externalPort: j['ext'] as int,
        internalClient: j['client'] as String,
        internalPort: j['int'] as int,
        description: j['desc'] as String? ?? '',
        enabled: j['on'] as bool? ?? true,
        remoteHost: j['remote'] as String? ?? '',
        leaseSeconds: j['lease'] as int? ?? 0,
      );
}

/// Everything we learned about the router.
class RouterInfo {
  RouterInfo({
    required this.ip,
    this.reachable = false,
    List<int>? openPorts,
    this.upnpAvailable = false,
    this.upnpName,
    this.manufacturer,
    this.modelName,
    this.modelNumber,
    this.externalIp,
    this.portMappings,
    this.adminPageTitle,
    this.adminServerHeader,
    this.adminUrl,
  }) : openPorts = openPorts ?? [];

  final String ip;
  bool reachable;
  final List<int> openPorts;
  bool upnpAvailable;
  String? upnpName;
  String? manufacturer;
  String? modelName;
  String? modelNumber;

  /// The router's internet-facing address as it reports it over UPnP.
  String? externalIp;

  /// Null when the router has UPnP but refused to list its port forwards.
  List<PortMapping>? portMappings;
  String? adminPageTitle;
  String? adminServerHeader;
  String? adminUrl;

  String? get model {
    final parts = [manufacturer, modelName, modelNumber]
        .whereType<String>()
        .where((s) => s.trim().isNotEmpty)
        .toList();
    // Avoid "NETGEAR NETGEAR R7000" when the model repeats the maker.
    if (parts.length >= 2 &&
        parts[1].toLowerCase().startsWith(parts[0].toLowerCase())) {
      parts.removeAt(0);
    }
    if (parts.length >= 2 &&
        parts.last.toLowerCase() == parts[parts.length - 2].toLowerCase()) {
      parts.removeLast();
    }
    return parts.isEmpty ? null : parts.join(' ');
  }

  Map<String, dynamic> toJson() => {
        'ip': ip,
        'reachable': reachable,
        'ports': openPorts,
        'upnp': upnpAvailable,
        'upnpName': upnpName,
        'maker': manufacturer,
        'modelName': modelName,
        'modelNumber': modelNumber,
        'extIp': externalIp,
        'mappings': portMappings?.map((m) => m.toJson()).toList(),
        'title': adminPageTitle,
        'server': adminServerHeader,
        'adminUrl': adminUrl,
      };

  factory RouterInfo.fromJson(Map<String, dynamic> j) => RouterInfo(
        ip: j['ip'] as String,
        reachable: j['reachable'] as bool? ?? false,
        openPorts: (j['ports'] as List).cast<int>(),
        upnpAvailable: j['upnp'] as bool? ?? false,
        upnpName: j['upnpName'] as String?,
        manufacturer: j['maker'] as String?,
        modelName: j['modelName'] as String?,
        modelNumber: j['modelNumber'] as String?,
        externalIp: j['extIp'] as String?,
        portMappings: (j['mappings'] as List?)
            ?.map((m) => PortMapping.fromJson(m as Map<String, dynamic>))
            .toList(),
        adminPageTitle: j['title'] as String?,
        adminServerHeader: j['server'] as String?,
        adminUrl: j['adminUrl'] as String?,
      );
}

/// The raw results of one scan. Findings are derived from this on the fly
/// (see FindingsEngine) so they update when the user trusts a device.
class ScanReport {
  ScanReport({
    required this.startedAt,
    required this.finishedAt,
    required this.localIp,
    required this.cidr,
    required this.rangeTruncated,
    required this.devices,
    required this.router,
    required this.dnsChecks,
    required this.httpsChecks,
    this.hostsScanned = 0,
  });

  final DateTime startedAt;
  final DateTime finishedAt;
  final String localIp;

  /// The network that was scanned, e.g. 192.168.1.0/24.
  final String cidr;
  final bool rangeTruncated;
  final int hostsScanned;
  final List<NetworkDevice> devices;
  final RouterInfo router;
  final List<CheckResult> dnsChecks;
  final List<CheckResult> httpsChecks;

  Duration get duration => finishedAt.difference(startedAt);

  Iterable<NetworkDevice> get otherDevices =>
      devices.where((d) => !d.isSelf && !d.isGateway);

  Map<String, dynamic> toJson() => {
        'v': 1,
        'start': startedAt.toIso8601String(),
        'end': finishedAt.toIso8601String(),
        'localIp': localIp,
        'cidr': cidr,
        'truncated': rangeTruncated,
        'hosts': hostsScanned,
        'devices': devices.map((d) => d.toJson()).toList(),
        'router': router.toJson(),
        'dns': dnsChecks.map((c) => c.toJson()).toList(),
        'https': httpsChecks.map((c) => c.toJson()).toList(),
      };

  factory ScanReport.fromJson(Map<String, dynamic> j) => ScanReport(
        startedAt: DateTime.parse(j['start'] as String),
        finishedAt: DateTime.parse(j['end'] as String),
        localIp: j['localIp'] as String,
        cidr: j['cidr'] as String,
        rangeTruncated: j['truncated'] as bool? ?? false,
        hostsScanned: j['hosts'] as int? ?? 0,
        devices: (j['devices'] as List)
            .map((d) => NetworkDevice.fromJson(d as Map<String, dynamic>))
            .toList(),
        router: RouterInfo.fromJson(j['router'] as Map<String, dynamic>),
        dnsChecks: (j['dns'] as List)
            .map((c) => CheckResult.fromJson(c as Map<String, dynamic>))
            .toList(),
        httpsChecks: (j['https'] as List)
            .map((c) => CheckResult.fromJson(c as Map<String, dynamic>))
            .toList(),
      );
}
