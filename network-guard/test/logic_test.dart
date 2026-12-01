import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:home_network_guard/models/device.dart';
import 'package:home_network_guard/models/finding.dart';
import 'package:home_network_guard/models/scan_report.dart';
import 'package:home_network_guard/services/device_classifier.dart';
import 'package:home_network_guard/services/findings_engine.dart';
import 'package:home_network_guard/services/internet_checks.dart';
import 'package:home_network_guard/services/name_probes.dart';
import 'package:home_network_guard/services/security_scanner.dart';
import 'package:home_network_guard/services/upnp_client.dart';
import 'package:home_network_guard/util/ipv4.dart';

import 'fixtures.dart';

void main() {
  group('Ipv4', () {
    test('parse and format round-trip', () {
      expect(Ipv4.parse('192.168.1.10'), 0xC0A8010A);
      expect(Ipv4.format(0xC0A8010A), '192.168.1.10');
      expect(Ipv4.parse('256.1.1.1'), isNull);
      expect(Ipv4.parse('1.2.3'), isNull);
      expect(Ipv4.parse(null), isNull);
    });

    test('netmask prefixes', () {
      expect(Ipv4.prefixFromMask(Ipv4.parse('255.255.255.0')!), 24);
      expect(Ipv4.prefixFromMask(Ipv4.parse('255.255.252.0')!), 22);
      expect(Ipv4.prefixFromMask(Ipv4.parse('255.0.255.0')!), isNull);
    });

    test('address classes', () {
      expect(Ipv4.isPrivate(Ipv4.parse('10.4.5.6')!), isTrue);
      expect(Ipv4.isPrivate(Ipv4.parse('172.20.0.1')!), isTrue);
      expect(Ipv4.isPrivate(Ipv4.parse('172.32.0.1')!), isFalse);
      expect(Ipv4.isPrivate(Ipv4.parse('8.8.8.8')!), isFalse);
      expect(Ipv4.isCgnat(Ipv4.parse('100.72.1.1')!), isTrue);
      expect(Ipv4.isBlockAddress(Ipv4.parse('0.0.0.0')!), isTrue);
    });

    test('a /24 has 254 hosts including our own', () {
      final r = ScanRange.compute('192.168.1.23', '255.255.255.0');
      expect(r.hosts.length, 254);
      expect(r.hosts.first, '192.168.1.1');
      expect(r.hosts.last, '192.168.1.254');
      expect(r.cidr, '192.168.1.0/24');
      expect(r.truncated, isFalse);
      expect(r.guessedGateway, '192.168.1.1');
    });

    test('a /22 is scanned in full, a /16 is narrowed to our /24', () {
      expect(ScanRange.compute('10.0.2.9', '255.255.252.0').hosts.length, 1022);
      final big = ScanRange.compute('10.0.7.9', '255.255.0.0');
      expect(big.truncated, isTrue);
      expect(big.cidr, '10.0.7.0/24');
    });

    test('missing mask defaults to /24', () {
      expect(ScanRange.compute('192.168.0.5', null).cidr, '192.168.0.0/24');
    });
  });

  group('DNS / NetBIOS packets', () {
    test('PTR query encodes the reverse name', () {
      final q = DnsCodec.buildPtrQuery(7, '192.168.1.20');
      final name = DnsCodec.readName(q, 12)!;
      expect(name.$1, '20.1.168.192.in-addr.arpa');
      expect(q.sublist(name.$2), [0, 12, 0, 1]);
    });

    test('parses a compressed mDNS PTR answer', () {
      final packet = mdnsPtrResponse('192.168.1.20', 'Johns-iPhone.local');
      expect(DnsCodec.parseReversePtrAnswers(packet), ['Johns-iPhone.local']);
    });

    test('ignores queries and junk', () {
      expect(DnsCodec.parseReversePtrAnswers(DnsCodec.buildPtrQuery(1, '1.2.3.4')),
          isEmpty);
      expect(DnsCodec.parseReversePtrAnswers(Uint8List.fromList([1, 2, 3])),
          isEmpty);
      // A pointer loop must not hang.
      final loop = Uint8List.fromList(
          [0, 0, 0x84, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0xC0, 12]);
      expect(DnsCodec.parseReversePtrAnswers(loop), isEmpty);
    });

    test('NetBIOS node status query and response', () {
      final q = NbnsCodec.buildNodeStatusQuery(1);
      expect(q.length, 12 + 34 + 4);
      expect(latin1.decode(q.sublist(13, 15)), 'CK'); // "*" encoded
      final r = nbnsResponse(['DESKTOP-4F2K'], group: ['WORKGROUP']);
      expect(NbnsCodec.parseNodeStatusName(r), 'DESKTOP-4F2K');
    });
  });

  group('UPnP parsing', () {
    test('SSDP reply', () {
      const reply = 'HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=120\r\n'
          'ST: urn:schemas-upnp-org:device:InternetGatewayDevice:1\r\n'
          'Location: http://192.168.1.1:5000/rootDesc.xml\r\n\r\n';
      final (loc, st) = UpnpClient.parseSsdpReply(reply)!;
      expect(loc.toString(), 'http://192.168.1.1:5000/rootDesc.xml');
      expect(st, contains('InternetGatewayDevice'));
      expect(UpnpClient.parseSsdpReply('M-SEARCH * HTTP/1.1\r\n\r\n'), isNull);
    });

    test('device description finds WAN service and model', () {
      final d = UpnpClient.parseDescription(
          rootDescXml, Uri.parse('http://192.168.1.1:5000/rootDesc.xml'));
      expect(d.manufacturer, 'NETGEAR');
      expect(d.modelNumber, 'R7000');
      expect(d.wanServices, hasLength(2));
      expect(d.wanServices.first.serviceType, contains('WANIPConnection'));
      expect(d.wanServices.first.controlUrl.toString(),
          'http://192.168.1.1:5000/ctl/IPConn');
    });

    test('mapping from SOAP fields', () {
      final m = PortMapping.fromSoap({
        'NewExternalPort': '3389',
        'NewProtocol': 'tcp',
        'NewInternalClient': '192.168.1.15',
        'NewInternalPort': '3389',
        'NewPortMappingDescription': 'RDP',
      });
      expect(m.protocol, 'TCP');
      expect(m.externalPort, 3389);
      expect(m.remoteHost, '');
    });
  });

  group('DeviceClassifier', () {
    test('names win over ports', () {
      expect(DeviceClassifier.classify(ports: [445], name: 'Johns-iPhone.local'),
          DeviceType.phone);
      expect(DeviceClassifier.classify(ports: [], name: 'HP-OfficeJet-Pro'),
          DeviceType.printer);
    });
    test('ports when there is no name', () {
      expect(DeviceClassifier.classify(ports: [62078]), DeviceType.appleDevice);
      expect(DeviceClassifier.classify(ports: [8008, 8009]), DeviceType.tv);
      expect(DeviceClassifier.classify(ports: [554, 80]), DeviceType.camera);
      expect(DeviceClassifier.classify(ports: [135, 445]), DeviceType.computer);
      expect(DeviceClassifier.classify(ports: []), DeviceType.unknown);
      expect(DeviceClassifier.classify(ports: [80], isGateway: true),
          DeviceType.router);
    });
  });

  group('Device identity', () {
    test('same name from different sources gives the same identity', () {
      final a = NetworkDevice(
          ip: '192.168.1.5', names: {NameSource.mdns: 'Johns-iPhone.local.'});
      final b = NetworkDevice(
          ip: '192.168.1.77', names: {NameSource.dns: 'johns-iphone.lan'});
      expect(a.identity, b.identity);
      expect(NetworkDevice(ip: '192.168.1.9').identity, 'ip:192.168.1.9');
      expect(a.displayName, 'Johns-iPhone');
      expect(b.displayName, 'johns-iphone');
    });
  });

  group('FindingsEngine', () {
    List<Finding> eval(ScanReport r,
            {Map<String, KnownDevice>? known, ScanReport? previous}) =>
        FindingsEngine.evaluate(r,
            known: known ?? trustEverything(r), previous: previous);

    test('a clean network is all clear', () {
      final f = eval(sampleReport());
      expect(f.first.id, 'all-clear');
      expect(Severity.max(f.map((e) => e.severity)), Severity.info);
    });

    test('first scan asks for a review instead of flagging everything', () {
      final f = eval(sampleReport(), known: {});
      expect(f.map((e) => e.id), contains('devices-first-review'));
      expect(f.where((e) => e.id.startsWith('device-unknown')), isEmpty);
    });

    test('after review, an unknown device is a warning', () {
      final base = sampleReport();
      final known = trustEverything(base);
      final withStranger = sampleReport(extraDevices: [
        NetworkDevice(ip: '192.168.1.66', openPorts: [80]),
      ]);
      final f = eval(withStranger, known: known, previous: base);
      final stranger = f.firstWhere((e) => e.id == 'device-unknown-ip:192.168.1.66');
      expect(stranger.severity, Severity.warning);
      expect(stranger.title, startsWith('New device'));
      expect(f.first.severity, Severity.warning);
    });

    test('telnet and backdoor ports on the router are serious', () {
      final f = eval(sampleReport(routerPorts: [23, 53, 80, 32764]));
      final ids = f.where((e) => e.severity == Severity.danger).map((e) => e.id);
      expect(ids, containsAll(['router-port-23', 'router-port-32764']));
    });

    test('a port newly opened on the router is flagged as new', () {
      final before = sampleReport(routerPorts: [53, 80]);
      final after = sampleReport(routerPorts: [53, 80, 22]);
      final f = eval(after, previous: before);
      final ssh = f.firstWhere((e) => e.id == 'router-port-22');
      expect(ssh.severity, Severity.warning);
      expect(ssh.title, contains('new since last scan'));
    });

    test('UPnP forward of Remote Desktop to the internet is serious', () {
      final f = eval(sampleReport(upnp: true, mappings: [
        const PortMapping(
            protocol: 'TCP',
            externalPort: 3389,
            internalClient: '192.168.1.15',
            internalPort: 3389,
            description: 'RDP'),
        const PortMapping(
            protocol: 'UDP',
            externalPort: 3074,
            internalClient: '192.168.1.10',
            internalPort: 3074,
            description: 'Xbox'),
      ]));
      final rdp = f.firstWhere((e) => e.title.contains('3389'));
      expect(rdp.severity, Severity.danger);
      final xbox = f.firstWhere((e) => e.title.contains('3074'));
      expect(xbox.severity, Severity.info);
    });

    test('DNS hijack shows as a serious finding', () {
      final f = eval(sampleReport(dns: const [
        CheckResult(
            id: 'dns-google',
            title: 'DNS gives genuine answers (Google test)',
            status: CheckStatus.fail,
            detail: 'dns.google answered 45.9.1.1'),
      ]));
      expect(f.first.id, 'dns-google');
      expect(f.first.severity, Severity.danger);
    });

    test('router address change on the same network is flagged', () {
      final before = sampleReport();
      final after = sampleReport(gateway: '192.168.1.254');
      expect(eval(after, previous: before).map((e) => e.id),
          contains('net-gateway-changed'));
    });

    test('nothing reachable suggests missing permission', () {
      final r = ScanReport(
        startedAt: DateTime(2026),
        finishedAt: DateTime(2026),
        localIp: '192.168.1.23',
        cidr: '192.168.1.0/24',
        rangeTruncated: false,
        devices: [
          NetworkDevice(ip: '192.168.1.23', isSelf: true),
        ],
        router: RouterInfo(ip: '192.168.1.1'),
        dnsChecks: const [],
        httpsChecks: const [],
      );
      expect(eval(r).first.id, 'net-isolated');
    });

    test('reports survive a JSON round-trip', () {
      final r = sampleReport(upnp: true, mappings: const [
        PortMapping(
            protocol: 'TCP',
            externalPort: 80,
            internalClient: '192.168.1.10',
            internalPort: 8080),
      ]);
      final copy = ScanReport.fromJson(
          jsonDecode(jsonEncode(r.toJson())) as Map<String, dynamic>);
      expect(copy.devices.length, r.devices.length);
      expect(copy.devices[2].names[NameSource.mdns], 'Living-Room-TV.local');
      expect(copy.router.portMappings!.single.internalPort, 8080);
      expect(copy.router.model, 'NETGEAR R7000');
      expect(copy.dnsChecks.single.status, CheckStatus.pass);
    });
  });

  group('Internet checks with a fake resolver', () {
    LookupFn resolver(Map<String, List<String>> answers) => (host) async {
          if (host.startsWith('hng-')) {
            final a = answers['*'];
            if (a == null) throw const SocketException('Failed host lookup');
            return a.map(InternetAddress.new).toList();
          }
          final a = answers[host];
          if (a == null) throw const SocketException('Failed host lookup');
          return a.map(InternetAddress.new).toList();
        };

    test('genuine answers pass', () async {
      final c = DnsChecker(
          lookup: resolver({
            'one.one.one.one': ['1.1.1.1', '1.0.0.1'],
            'dns.google': ['8.8.8.8'],
            'whoami.akamai.net': ['172.253.1.10'],
          }),
          reverse: (_) async => null);
      final r = await c.run();
      expect(r.map((e) => e.status),
          [CheckStatus.pass, CheckStatus.pass, CheckStatus.pass, CheckStatus.info]);
      expect(r.last.detail, contains('Google Public DNS'));
    });

    test('rewritten answers fail, filtered ones warn', () async {
      final c = DnsChecker(
          lookup: resolver({
            'one.one.one.one': ['45.155.0.9'],
            'dns.google': ['0.0.0.0'],
            '*': ['93.184.1.1'],
          }),
          reverse: (_) async => null);
      final r = await c.run();
      expect(r[0].status, CheckStatus.fail);
      expect(r[1].status, CheckStatus.warn);
      expect(r[2].status, CheckStatus.warn); // NXDOMAIN redirected
      expect(r[3].status, CheckStatus.skipped);
    });

    test('a bank address pointing into the LAN fails before connecting',
        () async {
      final c = HttpsChecker(
          lookup: resolver({
            'www.paypal.com': ['192.168.1.50'],
          }),
          sites: const {'www.paypal.com': 'PayPal'});
      final r = await c.run();
      expect(r.single.status, CheckStatus.fail);
      expect(r.single.detail, contains('192.168.1.50'));
    });

    test('certificate issuer is shortened', () {
      expect(HttpsChecker.organization('/C=US/O=Google Trust Services/CN=WR2'),
          'Google Trust Services');
      expect(HttpsChecker.organization('CN=Evil Proxy CA'), 'Evil Proxy CA');
    });
  });

  test('admin page title extraction', () {
    expect(
        SecurityScanner.extractTitle(
            '<html><head><TITLE>\n NETGEAR Router &amp; Co\n</TITLE>'),
        'NETGEAR Router & Co');
    expect(SecurityScanner.extractTitle('<html></html>'), isNull);
  });
}

// ---- packet builders -------------------------------------------------------

Uint8List _name(String name) {
  final b = BytesBuilder();
  for (final l in name.split('.')) {
    b.addByte(l.length);
    b.add(utf8.encode(l));
  }
  b.addByte(0);
  return b.toBytes();
}

/// A response with the question echoed and the answer name compressed.
Uint8List mdnsPtrResponse(String ip, String host) {
  final b = BytesBuilder();
  b.add([0, 0, 0x84, 0x00, 0, 1, 0, 1, 0, 0, 0, 0]);
  b.add(_name(DnsCodec.reverseName(ip)));
  b.add([0, 12, 0, 1]);
  b.add([0xC0, 12]); // pointer to the question name
  final rdata = _name(host);
  b.add([0, 12, 0x80, 0x01, 0, 0, 0, 120, 0, rdata.length]);
  b.add(rdata);
  return b.toBytes();
}

Uint8List nbnsResponse(List<String> unique, {List<String> group = const []}) {
  final b = BytesBuilder();
  b.add([0x4e, 0x47, 0x84, 0x00, 0, 0, 0, 1, 0, 0, 0, 0]);
  b.add(NbnsCodec.buildNodeStatusQuery(0).sublist(12, 12 + 34));
  final entries = BytesBuilder();
  void entry(String n, int flags) {
    entries.add(latin1.encode(n.padRight(15)));
    entries.addByte(0x00);
    entries.add([flags >> 8, flags & 0xff]);
  }

  for (final g in group) {
    entry(g, 0x8400);
  }
  for (final u in unique) {
    entry(u, 0x0400);
  }
  final rdata = [unique.length + group.length, ...entries.toBytes(), ...List.filled(6, 0)];
  b.add([0, 0x21, 0, 1, 0, 0, 0, 0, rdata.length >> 8, rdata.length & 0xff]);
  b.add(rdata);
  return b.toBytes();
}

const rootDescXml = '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <specVersion><major>1</major><minor>0</minor></specVersion>
  <device>
    <deviceType>urn:schemas-upnp-org:device:InternetGatewayDevice:1</deviceType>
    <friendlyName>NETGEAR R7000</friendlyName>
    <manufacturer>NETGEAR</manufacturer>
    <modelName>Nighthawk</modelName>
    <modelNumber>R7000</modelNumber>
    <deviceList>
      <device>
        <deviceType>urn:schemas-upnp-org:device:WANDevice:1</deviceType>
        <deviceList>
          <device>
            <deviceType>urn:schemas-upnp-org:device:WANConnectionDevice:1</deviceType>
            <serviceList>
              <service>
                <serviceType>urn:schemas-upnp-org:service:WANPPPConnection:1</serviceType>
                <controlURL>/ctl/PPPConn</controlURL>
              </service>
              <service>
                <serviceType>urn:schemas-upnp-org:service:WANIPConnection:1</serviceType>
                <controlURL>/ctl/IPConn</controlURL>
              </service>
            </serviceList>
          </device>
        </deviceList>
      </device>
    </deviceList>
  </device>
</root>''';
