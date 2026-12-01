// These tests use real sockets on 127.0.0.1 with fake router services, so
// the networking code is exercised exactly as it runs on a phone.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:home_network_guard/models/device.dart';
import 'package:home_network_guard/models/finding.dart';
import 'package:home_network_guard/services/internet_checks.dart';
import 'package:home_network_guard/services/name_probes.dart';
import 'package:home_network_guard/services/network_info_service.dart';
import 'package:home_network_guard/services/port_prober.dart';
import 'package:home_network_guard/services/security_scanner.dart';
import 'package:home_network_guard/services/upnp_client.dart';

import 'logic_test.dart' show mdnsPtrResponse, nbnsResponse, rootDescXml;

/// A pretend router: SSDP on UDP, device description + SOAP on HTTP.
class FakeRouter {
  late RawDatagramSocket ssdp;
  late HttpServer http;
  final soapActions = <String>[];
  final mappings = <Map<String, String>>[
    {
      'NewRemoteHost': '',
      'NewExternalPort': '3389',
      'NewProtocol': 'TCP',
      'NewInternalPort': '3389',
      'NewInternalClient': '127.0.0.1',
      'NewEnabled': '1',
      'NewPortMappingDescription': 'Remote Desktop',
      'NewLeaseDuration': '0',
    },
    {
      'NewRemoteHost': '',
      'NewExternalPort': '32400',
      'NewProtocol': 'TCP',
      'NewInternalPort': '32400',
      'NewInternalClient': '127.0.0.1',
      'NewEnabled': '1',
      'NewPortMappingDescription': 'Plex Media Server',
      'NewLeaseDuration': '0',
    },
  ];

  int get ssdpPort => ssdp.port;

  Future<void> start() async {
    http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    http.listen(_handleHttp);
    ssdp = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    ssdp.listen((e) {
      if (e != RawSocketEvent.read) return;
      final d = ssdp.receive();
      if (d == null) return;
      final msg = utf8.decode(d.data);
      if (!msg.startsWith('M-SEARCH')) return;
      final reply = 'HTTP/1.1 200 OK\r\n'
          'ST: urn:schemas-upnp-org:device:InternetGatewayDevice:1\r\n'
          'LOCATION: http://127.0.0.1:${http.port}/rootDesc.xml\r\n\r\n';
      ssdp.send(utf8.encode(reply), d.address, d.port);
    });
  }

  Future<void> _handleHttp(HttpRequest req) async {
    if (req.method == 'GET' && req.uri.path == '/rootDesc.xml') {
      req.response.headers.contentType = ContentType('text', 'xml');
      req.response.write(rootDescXml);
      await req.response.close();
      return;
    }
    if (req.method == 'POST' && req.uri.path == '/ctl/IPConn') {
      final body = await utf8.decodeStream(req);
      final action = req.headers.value('soapaction') ?? '';
      soapActions.add(action);
      if (action.contains('GetExternalIPAddress')) {
        _soapOk(req, 'GetExternalIPAddress',
            '<NewExternalIPAddress>203.0.113.7</NewExternalIPAddress>');
        return;
      }
      if (action.contains('GetGenericPortMappingEntry')) {
        final i = int.parse(RegExp(r'<NewPortMappingIndex>(\d+)<')
            .firstMatch(body)!
            .group(1)!);
        if (i < mappings.length) {
          _soapOk(req, 'GetGenericPortMappingEntry',
              mappings[i].entries.map((e) => '<${e.key}>${e.value}</${e.key}>').join());
        } else {
          req.response.statusCode = 500;
          req.response.write(
              '<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">'
              '<s:Body><s:Fault><faultcode>s:Client</faultcode><faultstring>UPnPError</faultstring>'
              '<detail><UPnPError xmlns="urn:schemas-upnp-org:control-1-0">'
              '<errorCode>713</errorCode><errorDescription>SpecifiedArrayIndexInvalid</errorDescription>'
              '</UPnPError></detail></s:Fault></s:Body></s:Envelope>');
          await req.response.close();
        }
        return;
      }
    }
    req.response.statusCode = 404;
    await req.response.close();
  }

  void _soapOk(HttpRequest req, String action, String inner) {
    req.response.write('<?xml version="1.0"?>'
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">'
        '<s:Body><u:${action}Response xmlns:u="urn:schemas-upnp-org:service:WANIPConnection:1">'
        '$inner</u:${action}Response></s:Body></s:Envelope>');
    req.response.close();
  }

  Future<void> stop() async {
    ssdp.close();
    await http.close(force: true);
  }
}

void main() {
  group('PortProber', () {
    test('open, closed and runPool', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((s) => s.destroy());
      // Find a port that is closed.
      final tmp = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final closedPort = tmp.port;
      await tmp.close();

      const p = PortProber(timeout: Duration(seconds: 1));
      expect(await p.probe('127.0.0.1', server.port), PortState.open);
      expect(await p.probe('127.0.0.1', closedPort), PortState.closed);

      var running = 0, peak = 0, done = 0;
      await runPool<int>(List.generate(50, (i) => i), 5, (_) async {
        running++;
        peak = running > peak ? running : peak;
        await Future<void>.delayed(const Duration(milliseconds: 2));
        running--;
        done++;
      });
      expect(done, 50);
      expect(peak, 5);

      final cancel = CancelToken();
      var started = 0;
      await runPool<int>(List.generate(50, (i) => i), 2, (_) async {
        if (++started == 4) cancel.cancel();
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }, cancel: cancel);
      expect(started, lessThan(50));
      await server.close();
    });
  });

  test('UdpNameProber learns names over mDNS and NetBIOS', () async {
    final mdns = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    final nbns = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    String? askedFor;
    mdns.listen((e) {
      final d = mdns.receive();
      if (d == null) return;
      askedFor = DnsCodec.readName(d.data, 12)?.$1;
      mdns.send(mdnsPtrResponse('127.0.0.1', 'Johns-iPhone.local'), d.address,
          d.port);
    });
    nbns.listen((e) {
      final d = nbns.receive();
      if (d == null) return;
      nbns.send(nbnsResponse(['DESKTOP-4F2K']), d.address, d.port);
    });

    final prober = UdpNameProber(mdnsPort: mdns.port, nbnsPort: nbns.port);
    expect(await prober.start(), isTrue);
    await prober.probe(['127.0.0.1'], rounds: 1);
    await prober.close();
    mdns.close();
    nbns.close();

    expect(askedFor, '1.0.0.127.in-addr.arpa');
    expect(prober.responders, contains('127.0.0.1'));
    expect(prober.mdnsNames['127.0.0.1'], 'Johns-iPhone.local');
    expect(prober.netbiosNames['127.0.0.1'], 'DESKTOP-4F2K');
  });

  test('UpnpClient reads model, external IP and port forwards', () async {
    final router = FakeRouter();
    await router.start();
    final client = UpnpClient(
        ssdpPort: router.ssdpPort,
        timeout: const Duration(seconds: 1),
        alsoMulticast: false);
    final report = await client.inspect('127.0.0.1');
    await router.stop();

    expect(report, isNotNull);
    expect(report!.description.modelNumber, 'R7000');
    expect(report.externalIp, '203.0.113.7');
    expect(report.mappings, hasLength(2));
    expect(report.mappings!.first.externalPort, 3389);
    expect(report.mappings!.last.description, 'Plex Media Server');
    expect(router.soapActions.first,
        '"urn:schemas-upnp-org:service:WANIPConnection:1#GetExternalIPAddress"');
  });

  test('UpnpClient returns null when nothing answers', () async {
    final silent = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    final client = UpnpClient(
        ssdpPort: silent.port,
        timeout: const Duration(milliseconds: 300),
        alsoMulticast: false);
    expect(await client.inspect('127.0.0.1'), isNull);
    silent.close();
  });

  test('full scan of a tiny fake network', () async {
    final router = FakeRouter();
    await router.start();
    // The "router" also runs a Telnet-like service on some port.
    final telnet = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    telnet.listen((s) => s.destroy());

    final scanner = SecurityScanner(
      discoveryPorts: [telnet.port],
      deepPorts: [telnet.port, router.http.port],
      upnp: UpnpClient(
          ssdpPort: router.ssdpPort,
          timeout: const Duration(seconds: 1),
          alsoMulticast: false),
      dns: DnsChecker(
          lookup: (h) async => switch (h) {
                'one.one.one.one' => [InternetAddress('1.1.1.1')],
                'dns.google' => [InternetAddress('8.8.8.8')],
                _ => throw const SocketException('nope'),
              },
          reverse: (_) async => null),
      https: HttpsChecker(
          lookup: (h) async => [InternetAddress('10.9.9.9')],
          sites: const {'www.example-bank.com': 'Bank'}),
      reverse: (ip) async => ip == '127.0.0.1' ? 'router.lan' : null,
    );

    final httpPort = router.http.port;
    final telnetPort = telnet.port;
    final phases = <String>[];
    final report = await scanner.run(
      const LocalNetwork(
          ip: '127.0.0.2', gateway: '127.0.0.1', mask: '255.255.255.252'),
      onProgress: (p, _) => phases.add(p),
    );
    await router.stop();
    await telnet.close();

    expect(report.cidr, '127.0.0.0/30');
    expect(report.hostsScanned, 2);
    expect(report.router.reachable, isTrue);
    expect(report.router.openPorts, containsAll([telnetPort, httpPort]));
    expect(report.router.upnpAvailable, isTrue);
    expect(report.router.portMappings, hasLength(2));
    expect(report.devices.map((d) => d.ip), ['127.0.0.1', '127.0.0.2']);
    expect(report.devices.first.type, DeviceType.router);
    expect(report.devices.first.names[NameSource.dns], 'router.lan');
    expect(report.devices.last.isSelf, isTrue);
    expect(report.dnsChecks.first.status, CheckStatus.pass);
    // The bank site resolved to a LAN address: flagged as interception.
    expect(report.httpsChecks.single.status, CheckStatus.fail);
    expect(phases.last, 'Done');
  });

  test('a scan can be cancelled', () async {
    final cancel = CancelToken()..cancel();
    final scanner = SecurityScanner(
      discoveryPorts: [9],
      deepPorts: [9],
      upnp: UpnpClient(timeout: const Duration(milliseconds: 200)),
      dns: DnsChecker(lookup: (_) async => [], reverse: (_) async => null),
      https: HttpsChecker(lookup: (_) async => [], sites: const {}),
    );
    await expectLater(
      scanner.run(const LocalNetwork(ip: '127.0.0.2', mask: '255.255.255.252'),
          cancel: cancel),
      throwsA(isA<ScanCancelled>()),
    );
  });
}
