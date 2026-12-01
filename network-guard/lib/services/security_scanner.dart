import 'dart:async';
import 'dart:io';

import '../models/device.dart';
import '../models/finding.dart';
import '../models/scan_report.dart';
import '../util/ipv4.dart';
import 'device_classifier.dart';
import 'internet_checks.dart';
import 'name_probes.dart';
import 'network_info_service.dart';
import 'port_catalog.dart';
import 'port_prober.dart';
import 'upnp_client.dart';

typedef ProgressCallback = void Function(String phase, double fraction);

/// Runs the full check: finds devices, inspects the router, and tests DNS
/// and HTTPS. It only observes; it never changes anything on the network.
class SecurityScanner {
  SecurityScanner({
    this.discoveryProber = const PortProber(timeout: Duration(milliseconds: 500)),
    this.deepProber = const PortProber(timeout: Duration(milliseconds: 900)),
    UpnpClient? upnp,
    DnsChecker? dns,
    HttpsChecker? https,
    ReverseFn? reverse,
    List<int>? discoveryPorts,
    List<int>? deepPorts,
  })  : _upnp = upnp ?? UpnpClient(),
        _dns = dns ?? DnsChecker(),
        _https = https ?? HttpsChecker(),
        _reverse = reverse ?? systemReverse,
        discoveryPorts = discoveryPorts ?? PortCatalog.discoveryPorts,
        deepPorts = deepPorts ?? PortCatalog.deepScanPorts;

  final PortProber discoveryProber;
  final PortProber deepProber;
  final UpnpClient _upnp;
  final DnsChecker _dns;
  final HttpsChecker _https;
  final ReverseFn _reverse;
  final List<int> discoveryPorts;
  final List<int> deepPorts;

  Future<ScanReport> run(
    LocalNetwork net, {
    ProgressCallback? onProgress,
    CancelToken? cancel,
  }) async {
    void progress(String phase, double f) =>
        onProgress?.call(phase, f.clamp(0.0, 1.0));
    void stopIfCancelled() {
      if (cancel?.isCancelled ?? false) throw const ScanCancelled();
    }

    final started = DateTime.now();
    final range = ScanRange.compute(net.ip, net.mask);
    final gateway = net.gateway ?? range.guessedGateway;

    // The internet checks don't depend on the local scan; run them alongside.
    final dnsFuture = _dns.run().catchError((Object _) => <CheckResult>[]);
    final httpsFuture = _https.run().catchError((Object _) => <CheckResult>[]);

    // 1. Discovery: who is out there?
    progress('Looking for devices…', 0);
    final udp = UdpNameProber();
    final udpFuture =
        await udp.start() ? udp.probe(range.hosts) : Future<void>.value();
    final alive = <String, Set<int>>{};
    final total = range.hosts.length;
    var done = 0;
    try {
      await runPool<String>(range.hosts, 10, (ip) async {
        if (ip == net.ip) {
          done++;
          return;
        }
        final states = await Future.wait(
            [for (final p in discoveryPorts) discoveryProber.probe(ip, p)]);
        for (var i = 0; i < states.length; i++) {
          if (states[i] == PortState.silent) continue;
          final ports = alive.putIfAbsent(ip, () => <int>{});
          if (states[i] == PortState.open) ports.add(discoveryPorts[i]);
        }
        done++;
        if (done % 4 == 0 || done == total) {
          progress('Looking for devices… $done of $total addresses',
              0.5 * done / total);
        }
      }, cancel: cancel);
      stopIfCancelled();
      await udpFuture;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    } finally {
      await udp.close();
    }
    for (final ip in udp.responders) {
      if (ip != net.ip && range.hosts.contains(ip)) {
        alive.putIfAbsent(ip, () => <int>{});
      }
    }
    var gatewayResponded = alive.containsKey(gateway);
    alive.putIfAbsent(gateway, () => <int>{});

    // 2. Deep scan: what services does each device offer?
    final targets = alive.keys.toList();
    final pairs = [
      for (final ip in targets)
        for (final p in deepPorts)
          if (!alive[ip]!.contains(p)) (ip, p),
    ];
    done = 0;
    await runPool<(String, int)>(pairs, 48, (pair) async {
      final (ip, port) = pair;
      final state = await deepProber.probe(ip, port);
      if (state == PortState.open) alive[ip]!.add(port);
      if (state != PortState.silent && ip == gateway) gatewayResponded = true;
      done++;
      if (done % 10 == 0 || done == pairs.length) {
        progress('Checking services on ${targets.length} devices…',
            0.5 + 0.25 * done / pairs.length);
      }
    }, cancel: cancel);
    stopIfCancelled();

    // 3. Names from the router's DNS.
    progress('Identifying devices…', 0.76);
    final dnsNames = <String, String>{};
    await runPool<String>([...targets, net.ip], 6, (ip) async {
      final name = await _reverse(ip)
          .timeout(const Duration(seconds: 2), onTimeout: () => null)
          .catchError((Object _) => null);
      if (name != null && name != ip) dnsNames[ip] = name;
    }, cancel: cancel);
    stopIfCancelled();

    // 4. The router itself.
    progress('Inspecting your router…', 0.82);
    final router = RouterInfo(
      ip: gateway,
      reachable: gatewayResponded,
      openPorts: (alive[gateway]!.toList()..sort()),
    );
    UpnpReport? upnp;
    try {
      upnp = await _upnp.inspect(gateway);
    } catch (_) {}
    if (upnp != null) {
      router
        ..upnpAvailable = true
        ..upnpName = upnp.description.friendlyName
        ..manufacturer = upnp.description.manufacturer
        ..modelName = upnp.description.modelName
        ..modelNumber = upnp.description.modelNumber
        ..externalIp = upnp.externalIp
        ..portMappings = upnp.mappings;
    }
    stopIfCancelled();
    final admin = await _adminPage(gateway, router.openPorts);
    router
      ..adminPageTitle = admin.title
      ..adminServerHeader = admin.server
      ..adminUrl = admin.url;

    // 5. Internet checks.
    progress('Checking DNS and secure connections…', 0.9);
    final dnsChecks = await dnsFuture;
    final httpsChecks = await httpsFuture;
    stopIfCancelled();

    // Assemble the device list.
    final devices = <NetworkDevice>[
      NetworkDevice(
        ip: net.ip,
        isSelf: true,
        type: DeviceType.thisDevice,
        names: {NameSource.dns: ?dnsNames[net.ip]},
      ),
    ];
    for (final ip in targets) {
      final isGateway = ip == gateway;
      if (isGateway && !gatewayResponded && upnp == null) continue;
      final names = <NameSource, String>{
        NameSource.mdns: ?udp.mdnsNames[ip],
        NameSource.netbios: ?udp.netbiosNames[ip],
        NameSource.dns: ?dnsNames[ip],
      };
      final ports = alive[ip]!.toList()..sort();
      final device = NetworkDevice(
        ip: ip,
        openPorts: ports,
        names: names,
        isGateway: isGateway,
      );
      device.type = DeviceClassifier.classify(
        ports: ports,
        name: device.bestName,
        isGateway: isGateway,
      );
      devices.add(device);
    }
    devices.sort(_deviceOrder);

    progress('Done', 1);
    return ScanReport(
      startedAt: started,
      finishedAt: DateTime.now(),
      localIp: net.ip,
      cidr: range.cidr,
      rangeTruncated: range.truncated,
      hostsScanned: total,
      devices: devices,
      router: router,
      dnsChecks: dnsChecks,
      httpsChecks: httpsChecks,
    );
  }

  static int _deviceOrder(NetworkDevice a, NetworkDevice b) {
    int rank(NetworkDevice d) => d.isGateway ? 0 : (d.isSelf ? 1 : 2);
    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;
    return (Ipv4.parse(a.ip) ?? 0).compareTo(Ipv4.parse(b.ip) ?? 0);
  }

  /// Reads the title of the router's settings page so we can show which
  /// router it is (e.g. "NETGEAR Router R7000"). Read-only.
  Future<({String? title, String? server, String? url})> _adminPage(
      String gateway, List<int> ports) async {
    final candidates = <Uri>[
      if (ports.contains(80)) Uri.parse('http://$gateway/'),
      if (ports.contains(443)) Uri.parse('https://$gateway/'),
      if (ports.contains(8080)) Uri.parse('http://$gateway:8080/'),
    ];
    for (final uri in candidates) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 3)
        // Routers use self-signed certificates. We only read the page title
        // from our own router, never send anything to it.
        ..badCertificateCallback = (cert, host, port) => host == gateway;
      try {
        final req = await client.getUrl(uri).timeout(const Duration(seconds: 4));
        req.maxRedirects = 3;
        final res = await req.close().timeout(const Duration(seconds: 4));
        final body = await UpnpClient.readBody(res, maxBytes: 64 * 1024)
            .timeout(const Duration(seconds: 4));
        return (
          title: extractTitle(body),
          server: res.headers.value('server'),
          url: uri.toString(),
        );
      } catch (_) {
        // try the next candidate
      } finally {
        client.close(force: true);
      }
    }
    return (
      title: null,
      server: null,
      url: candidates.isEmpty ? null : candidates.first.toString(),
    );
  }

  static String? extractTitle(String html) {
    final m = RegExp(r'<title[^>]*>([^<]*)</title>', caseSensitive: false)
        .firstMatch(html);
    final raw = m?.group(1)?.trim();
    if (raw == null || raw.isEmpty) return null;
    return raw
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\s+'), ' ');
  }
}
