import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Builds and parses the small DNS packets used to ask devices their names.
class DnsCodec {
  DnsCodec._();

  static const typePtr = 12;

  /// "192.168.1.20" -> "20.1.168.192.in-addr.arpa"
  static String reverseName(String ip) =>
      '${ip.split('.').reversed.join('.')}.in-addr.arpa';

  static Uint8List buildQuery(int id, String name, int qtype) {
    final b = BytesBuilder();
    b.add([(id >> 8) & 0xff, id & 0xff, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
    for (final label in name.split('.')) {
      if (label.isEmpty) continue;
      final bytes = utf8.encode(label);
      b.addByte(bytes.length);
      b.add(bytes);
    }
    b.addByte(0);
    b.add([(qtype >> 8) & 0xff, qtype & 0xff, 0, 1]);
    return b.toBytes();
  }

  /// A reverse lookup ("who is 192.168.1.20?") for unicast mDNS.
  static Uint8List buildPtrQuery(int id, String ip) =>
      buildQuery(id, reverseName(ip), typePtr);

  static int _u16(Uint8List d, int at) => (d[at] << 8) | d[at + 1];

  /// Reads a possibly-compressed DNS name. Returns the name and the offset
  /// just after it in the original position.
  static (String, int)? readName(Uint8List data, int offset) {
    final labels = <String>[];
    var pos = offset;
    int? end;
    var jumps = 0;
    while (true) {
      if (pos >= data.length) return null;
      final len = data[pos];
      if (len == 0) {
        pos++;
        break;
      }
      if (len & 0xC0 == 0xC0) {
        if (pos + 1 >= data.length) return null;
        end ??= pos + 2;
        pos = ((len & 0x3F) << 8) | data[pos + 1];
        if (++jumps > 30) return null;
        continue;
      }
      if (len & 0xC0 != 0) return null;
      if (pos + 1 + len > data.length) return null;
      labels.add(utf8.decode(data.sublist(pos + 1, pos + 1 + len),
          allowMalformed: true));
      pos += 1 + len;
    }
    return (labels.join('.'), end ?? pos);
  }

  /// Returns the host names from PTR records for reverse (in-addr.arpa)
  /// names in a DNS/mDNS response.
  static List<String> parseReversePtrAnswers(Uint8List data) {
    if (data.length < 12) return const [];
    final flags = _u16(data, 2);
    if (flags & 0x8000 == 0) return const []; // a query, not a response
    final qd = _u16(data, 4);
    final records = _u16(data, 6) + _u16(data, 8) + _u16(data, 10);
    var pos = 12;
    for (var i = 0; i < qd; i++) {
      final q = readName(data, pos);
      if (q == null) return const [];
      pos = q.$2 + 4;
    }
    final names = <String>[];
    for (var i = 0; i < records; i++) {
      final owner = readName(data, pos);
      if (owner == null || owner.$2 + 10 > data.length) break;
      pos = owner.$2;
      final type = _u16(data, pos);
      final rdLength = _u16(data, pos + 8);
      pos += 10;
      if (pos + rdLength > data.length) break;
      if (type == typePtr &&
          owner.$1.toLowerCase().endsWith('in-addr.arpa')) {
        final target = readName(data, pos);
        if (target != null && target.$1.isNotEmpty) names.add(target.$1);
      }
      pos += rdLength;
    }
    return names;
  }
}

/// NetBIOS name service: Windows PCs, NAS boxes and Samba servers answer
/// with their computer name.
class NbnsCodec {
  NbnsCodec._();

  /// A "node status" request for the wildcard name "*".
  static Uint8List buildNodeStatusQuery(int id) {
    final b = BytesBuilder();
    b.add([(id >> 8) & 0xff, id & 0xff, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
    b.addByte(0x20);
    final raw = [0x2A, ...List.filled(15, 0)];
    for (final c in raw) {
      b.addByte(0x41 + (c >> 4));
      b.addByte(0x41 + (c & 0x0f));
    }
    b.addByte(0);
    b.add([0x00, 0x21, 0x00, 0x01]); // NBSTAT, IN
    return b.toBytes();
  }

  /// Pulls the computer name (unique name with suffix 0x00) out of a node
  /// status response.
  static String? parseNodeStatusName(Uint8List d) {
    if (d.length < 12) return null;
    if (d[2] & 0x80 == 0) return null; // not a response
    if (((d[6] << 8) | d[7]) == 0) return null; // no answers
    final name = DnsCodec.readName(d, 12);
    if (name == null) return null;
    var pos = name.$2;
    if (pos + 10 > d.length) return null;
    if (((d[pos] << 8) | d[pos + 1]) != 0x21) return null;
    pos += 10;
    if (pos >= d.length) return null;
    final count = d[pos++];
    for (var i = 0; i < count; i++) {
      if (pos + 18 > d.length) break;
      final suffix = d[pos + 15];
      final group = (d[pos + 16] & 0x80) != 0;
      if (suffix == 0x00 && !group) {
        final text = latin1
            .decode(d.sublist(pos, pos + 15))
            .replaceAll('\u0000', '')
            .trim();
        if (text.isNotEmpty) return text;
      }
      pos += 18;
    }
    return null;
  }
}

/// Sends unicast mDNS and NetBIOS name queries to every address at once
/// and collects whoever answers. A reply both proves a device exists and
/// usually tells us its name ("Johns-iPhone", "DESKTOP-4F2K").
///
/// Only unicast packets are used. That needs nothing beyond the normal
/// Local Network permission on iOS, unlike multicast, which needs a special
/// Apple entitlement.
class UdpNameProber {
  UdpNameProber({this.mdnsPort = 5353, this.nbnsPort = 137});

  final int mdnsPort;
  final int nbnsPort;

  final Map<String, String> mdnsNames = {};
  final Map<String, String> netbiosNames = {};
  final Set<String> responders = {};

  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _sub;

  Future<bool> start() async {
    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _socket = socket;
      _sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        Datagram? d;
        while ((d = socket.receive()) != null) {
          _handle(d!);
        }
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> probe(List<String> hosts, {int rounds = 2}) async {
    final socket = _socket;
    if (socket == null) return;
    final mdnsQueries = {
      for (final h in hosts) h: DnsCodec.buildPtrQuery(0, h),
    };
    final nbns = NbnsCodec.buildNodeStatusQuery(0x4e47);
    for (var round = 0; round < rounds; round++) {
      var sent = 0;
      for (final host in hosts) {
        final addr = InternetAddress(host, type: InternetAddressType.IPv4);
        _send(socket, mdnsQueries[host]!, addr, mdnsPort);
        _send(socket, nbns, addr, nbnsPort);
        // Pace the burst so the phone's send buffer doesn't overflow.
        if (++sent % 16 == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
  }

  void _send(RawDatagramSocket s, List<int> data, InternetAddress to, int port) {
    try {
      s.send(data, to, port);
    } catch (_) {
      // Unreachable addresses can raise errors on some platforms; ignore.
    }
  }

  void _handle(Datagram d) {
    final ip = d.address.address;
    if (d.port == mdnsPort) {
      responders.add(ip);
      final names = DnsCodec.parseReversePtrAnswers(d.data);
      if (names.isNotEmpty) mdnsNames[ip] = _clean(names.first);
    } else if (d.port == nbnsPort) {
      responders.add(ip);
      final name = NbnsCodec.parseNodeStatusName(d.data);
      if (name != null) netbiosNames[ip] = name;
    }
  }

  static String _clean(String name) =>
      name.endsWith('.') ? name.substring(0, name.length - 1) : name;

  Future<void> close() async {
    await _sub?.cancel();
    _socket?.close();
    _socket = null;
  }
}
