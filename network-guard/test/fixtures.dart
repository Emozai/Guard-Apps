import 'package:home_network_guard/models/device.dart';
import 'package:home_network_guard/models/finding.dart';
import 'package:home_network_guard/models/scan_report.dart';

/// A realistic home network used by several tests.
ScanReport sampleReport({
  List<int> routerPorts = const [53, 80, 443],
  bool upnp = false,
  List<PortMapping>? mappings,
  List<NetworkDevice>? extraDevices,
  List<CheckResult>? dns,
  List<CheckResult>? https,
  String gateway = '192.168.1.1',
  String cidr = '192.168.1.0/24',
}) {
  final t = DateTime(2026, 12, 1, 14, 30);
  return ScanReport(
    startedAt: t,
    finishedAt: t.add(const Duration(seconds: 41)),
    localIp: '192.168.1.23',
    cidr: cidr,
    rangeTruncated: false,
    hostsScanned: 254,
    devices: [
      NetworkDevice(
          ip: gateway,
          isGateway: true,
          type: DeviceType.router,
          openPorts: routerPorts),
      NetworkDevice(
          ip: '192.168.1.23', isSelf: true, type: DeviceType.thisDevice),
      NetworkDevice(
          ip: '192.168.1.10',
          names: {NameSource.mdns: 'Living-Room-TV.local'},
          openPorts: [8008, 8009],
          type: DeviceType.tv),
      NetworkDevice(
          ip: '192.168.1.15',
          names: {NameSource.netbios: 'DESKTOP-4F2K'},
          openPorts: [135, 139, 445],
          type: DeviceType.computer),
      ...?extraDevices,
    ],
    router: RouterInfo(
      ip: gateway,
      reachable: true,
      openPorts: routerPorts,
      upnpAvailable: upnp,
      manufacturer: 'NETGEAR',
      modelName: 'NETGEAR R7000',
      externalIp: '203.0.113.7',
      portMappings: mappings,
      adminPageTitle: 'NETGEAR Router R7000',
      adminUrl: 'http://$gateway/',
    ),
    dnsChecks: dns ??
        const [
          CheckResult(
              id: 'dns-cloudflare',
              title: 'DNS gives genuine answers (Cloudflare test)',
              status: CheckStatus.pass,
              detail: 'one.one.one.one → 1.1.1.1, which is correct.'),
        ],
    httpsChecks: https ??
        const [
          CheckResult(
              id: 'https-www.google.com',
              title: 'Secure connection to Google',
              status: CheckStatus.pass,
              detail: 'Certificate is genuine.'),
        ],
  );
}

/// Trusts every non-router, non-self device in [r].
Map<String, KnownDevice> trustEverything(ScanReport r) => {
      for (final d in r.otherDevices)
        d.identity: KnownDevice(identity: d.identity, trusted: true),
    };
