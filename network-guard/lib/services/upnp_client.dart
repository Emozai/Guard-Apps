import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import '../models/scan_report.dart';

/// A WANIPConnection / WANPPPConnection service on the router.
class UpnpService {
  const UpnpService(this.serviceType, this.controlUrl);
  final String serviceType;
  final Uri controlUrl;
}

/// The parts of a UPnP device description we care about.
class IgdDescription {
  const IgdDescription({
    this.friendlyName,
    this.manufacturer,
    this.modelName,
    this.modelNumber,
    this.wanServices = const [],
  });

  final String? friendlyName;
  final String? manufacturer;
  final String? modelName;
  final String? modelNumber;
  final List<UpnpService> wanServices;
}

class SoapResult {
  const SoapResult({this.values, this.faultCode, this.httpStatus});
  final Map<String, String>? values;
  final int? faultCode;
  final int? httpStatus;
  bool get ok => values != null;
}

class UpnpReport {
  UpnpReport({
    required this.description,
    this.externalIp,
    this.mappings,
  });

  final IgdDescription description;
  final String? externalIp;

  /// Null when the router refused to list its forwards.
  final List<PortMapping>? mappings;
}

/// Talks to the router's UPnP "Internet Gateway Device" service, which is
/// what apps (and malware) use to open ports to the internet automatically.
class UpnpClient {
  UpnpClient({
    this.ssdpPort = 1900,
    this.timeout = const Duration(seconds: 3),
    this.alsoMulticast = true,
  });

  final int ssdpPort;
  final Duration timeout;

  /// Also send the standard multicast search. On iOS this fails without
  /// Apple's multicast entitlement, which is fine: the unicast search to the
  /// router usually works on its own.
  final bool alsoMulticast;

  static const _searchTargets = [
    'urn:schemas-upnp-org:device:InternetGatewayDevice:1',
    'urn:schemas-upnp-org:device:InternetGatewayDevice:2',
    'urn:schemas-upnp-org:service:WANIPConnection:1',
    'upnp:rootdevice',
  ];

  /// Finds the router's UPnP service and reads its port forwards.
  /// Returns null if the router doesn't offer UPnP.
  Future<UpnpReport?> inspect(String gatewayIp) async {
    final locations = await discover(gatewayIp);
    for (final location in locations.take(4)) {
      final xml = await httpGet(location);
      if (xml == null) continue;
      IgdDescription desc;
      try {
        desc = parseDescription(xml, location);
      } catch (_) {
        continue;
      }
      if (desc.wanServices.isEmpty) continue;

      String? externalIp;
      List<PortMapping>? mappings;
      for (final svc in desc.wanServices) {
        final ip = await soap(svc, 'GetExternalIPAddress', const {});
        externalIp ??= ip.values?['NewExternalIPAddress'];
        final found = await listPortMappings(svc);
        if (found != null) {
          mappings = found;
          if (found.isNotEmpty || ip.ok) break;
        }
      }
      return UpnpReport(
        description: desc,
        externalIp: (externalIp?.isEmpty ?? true) ? null : externalIp,
        mappings: mappings,
      );
    }
    return null;
  }

  /// Sends SSDP M-SEARCH requests to the router and returns the description
  /// URLs (LOCATION headers) of gateway devices that answer.
  Future<List<Uri>> discover(String gatewayIp) async {
    final found = <Uri>{};
    RawDatagramSocket socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    } catch (_) {
      return const [];
    }
    final sub = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      Datagram? d;
      while ((d = socket.receive()) != null) {
        final reply = parseSsdpReply(utf8.decode(d!.data, allowMalformed: true));
        if (reply == null) continue;
        final (location, st) = reply;
        final isGatewayService = st.contains('InternetGatewayDevice') ||
            st.contains('WANIPConnection') ||
            st.contains('WANPPPConnection');
        if (location.host == gatewayIp || isGatewayService) found.add(location);
      }
    });

    final gateway = InternetAddress(gatewayIp, type: InternetAddressType.IPv4);
    final multicast = InternetAddress('239.255.255.250');
    for (var round = 0; round < 2; round++) {
      for (final st in _searchTargets) {
        // UPnP 1.1 unicast search, plus the classic multicast-style message
        // sent straight to the router, since some routers only accept that.
        _send(socket, mSearch('$gatewayIp:$ssdpPort', st), gateway, ssdpPort);
        _send(socket, mSearch('239.255.255.250:1900', st, mx: 1), gateway,
            ssdpPort);
        if (alsoMulticast) {
          _send(socket, mSearch('239.255.255.250:1900', st, mx: 1), multicast,
              1900);
        }
      }
      await Future<void>.delayed(timeout ~/ 2);
    }
    await sub.cancel();
    socket.close();

    final list = found.toList()
      ..sort((a, b) =>
          (b.host == gatewayIp ? 1 : 0).compareTo(a.host == gatewayIp ? 1 : 0));
    return list;
  }

  static Uint8List mSearch(String host, String st, {int? mx}) {
    final lines = [
      'M-SEARCH * HTTP/1.1',
      'HOST: $host',
      'MAN: "ssdp:discover"',
      if (mx != null) 'MX: $mx',
      'ST: $st',
      '',
      '',
    ];
    return Uint8List.fromList(utf8.encode(lines.join('\r\n')));
  }

  void _send(RawDatagramSocket s, List<int> data, InternetAddress to, int port) {
    try {
      s.send(data, to, port);
    } catch (_) {}
  }

  /// Returns (LOCATION, ST-or-NT) from an SSDP reply, or null.
  static (Uri, String)? parseSsdpReply(String text) {
    final lines = text.split(RegExp(r'\r?\n'));
    if (lines.isEmpty) return null;
    final first = lines.first.toUpperCase();
    if (!first.startsWith('HTTP/1.1 200') && !first.startsWith('NOTIFY')) {
      return null;
    }
    Uri? location;
    var st = '';
    for (final line in lines.skip(1)) {
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      final key = line.substring(0, colon).trim().toLowerCase();
      final value = line.substring(colon + 1).trim();
      if (key == 'location') location = Uri.tryParse(value);
      if (key == 'st' || key == 'nt') st = value;
    }
    if (location == null || !location.hasScheme || location.host.isEmpty) {
      return null;
    }
    return (location, st);
  }

  static Iterable<XmlElement> _elements(XmlNode root, String localName) =>
      root.descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == localName);

  static String? _childText(XmlElement parent, String localName) {
    for (final child in parent.childElements) {
      if (child.name.local == localName) {
        final t = child.innerText.trim();
        return t.isEmpty ? null : t;
      }
    }
    return null;
  }

  /// Parses a UPnP device description (rootDesc.xml).
  static IgdDescription parseDescription(String xml, Uri location) {
    final doc = XmlDocument.parse(xml);
    final urlBase = _elements(doc, 'URLBase').firstOrNull?.innerText.trim();
    final base = (urlBase != null && urlBase.isNotEmpty)
        ? (Uri.tryParse(urlBase) ?? location)
        : location;
    final root = _elements(doc, 'device').firstOrNull;
    final services = <UpnpService>[];
    for (final svc in _elements(doc, 'service')) {
      final type = _childText(svc, 'serviceType') ?? '';
      final control = _childText(svc, 'controlURL');
      if (control == null) continue;
      if (type.contains('WANIPConnection') || type.contains('WANPPPConnection')) {
        services.add(UpnpService(type, base.resolve(control)));
      }
    }
    // Prefer IP connections over PPP, and newer service versions.
    services.sort((a, b) {
      final ai = a.serviceType.contains('WANIP') ? 0 : 1;
      final bi = b.serviceType.contains('WANIP') ? 0 : 1;
      return ai != bi ? ai - bi : b.serviceType.compareTo(a.serviceType);
    });
    return IgdDescription(
      friendlyName: root == null ? null : _childText(root, 'friendlyName'),
      manufacturer: root == null ? null : _childText(root, 'manufacturer'),
      modelName: root == null ? null : _childText(root, 'modelName'),
      modelNumber: root == null ? null : _childText(root, 'modelNumber'),
      wanServices: services,
    );
  }

  /// Reads every port forward. Returns null if the router refuses.
  Future<List<PortMapping>?> listPortMappings(UpnpService svc,
      {int max = 128}) async {
    final out = <PortMapping>[];
    for (var i = 0; i < max; i++) {
      final r = await soap(svc, 'GetGenericPortMappingEntry',
          {'NewPortMappingIndex': '$i'});
      if (!r.ok) {
        // 713 = SpecifiedArrayIndexInvalid: we've reached the end.
        if (i == 0 && r.faultCode != 713 && r.faultCode != 714) return null;
        break;
      }
      out.add(PortMapping.fromSoap(r.values!));
    }
    return out;
  }

  Future<SoapResult> soap(
      UpnpService svc, String action, Map<String, String> args) async {
    final argXml = args.entries
        .map((e) => '<${e.key}>${_escape(e.value)}</${e.key}>')
        .join();
    final body = '<?xml version="1.0"?>\r\n'
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
        's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
        '<s:Body><u:$action xmlns:u="${svc.serviceType}">$argXml</u:$action>'
        '</s:Body></s:Envelope>';
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.postUrl(svc.controlUrl).timeout(timeout);
      req.headers.set('Content-Type', 'text/xml; charset="utf-8"',
          preserveHeaderCase: true);
      req.headers.set('SOAPAction', '"${svc.serviceType}#$action"',
          preserveHeaderCase: true);
      final bytes = utf8.encode(body);
      req.contentLength = bytes.length;
      req.add(bytes);
      final res = await req.close().timeout(timeout);
      final text = await readBody(res).timeout(timeout);
      XmlDocument doc;
      try {
        doc = XmlDocument.parse(text);
      } catch (_) {
        return SoapResult(httpStatus: res.statusCode);
      }
      if (res.statusCode == 200) {
        final resp = _elements(doc, '${action}Response').firstOrNull;
        if (resp != null) {
          return SoapResult(values: {
            for (final c in resp.childElements) c.name.local: c.innerText.trim(),
          }, httpStatus: 200);
        }
      }
      final code = _elements(doc, 'errorCode').firstOrNull?.innerText.trim();
      return SoapResult(
          faultCode: int.tryParse(code ?? ''), httpStatus: res.statusCode);
    } catch (_) {
      return const SoapResult();
    } finally {
      client.close(force: true);
    }
  }

  static String _escape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  Future<String?> httpGet(Uri uri) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(uri).timeout(timeout);
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200) {
        await res.drain<void>().catchError((_) {});
        return null;
      }
      return await readBody(res).timeout(timeout);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<String> readBody(HttpClientResponse res,
      {int maxBytes = 512 * 1024}) async {
    final b = BytesBuilder(copy: false);
    await for (final chunk in res) {
      b.add(chunk);
      if (b.length > maxBytes) break;
    }
    return utf8.decode(b.takeBytes(), allowMalformed: true);
  }
}
