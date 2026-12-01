import 'dart:io';

import 'package:network_info_plus/network_info_plus.dart';

import '../util/ipv4.dart';

/// The Wi-Fi network this phone is connected to.
class LocalNetwork {
  const LocalNetwork({required this.ip, this.gateway, this.mask});

  final String ip;
  final String? gateway;
  final String? mask;
}

class NetworkInfoService {
  NetworkInfoService({NetworkInfo? info}) : _info = info ?? NetworkInfo();

  final NetworkInfo _info;

  /// Returns null when the phone is not on a local (Wi-Fi/Ethernet) network.
  Future<LocalNetwork?> read() async {
    String? ip;
    String? gateway;
    String? mask;
    try {
      ip = await _info.getWifiIP();
      gateway = await _info.getWifiGatewayIP();
      mask = await _info.getWifiSubmask();
    } catch (_) {
      // Plugin unavailable (e.g. tests) or the OS refused; fall back below.
    }

    if (!_isUsable(ip)) ip = await _privateInterfaceAddress();
    if (!_isUsable(ip)) return null;
    if (Ipv4.parse(gateway) == null || gateway == '0.0.0.0') gateway = null;
    if (Ipv4.parse(mask) == null || mask == '0.0.0.0') mask = null;
    return LocalNetwork(ip: ip!, gateway: gateway, mask: mask);
  }

  static bool _isUsable(String? ip) {
    final v = Ipv4.parse(ip);
    return v != null && (Ipv4.isPrivate(v) || Ipv4.isCgnat(v));
  }

  /// Fallback for when the Wi-Fi API returns nothing (Ethernet adapters,
  /// some Android builds): pick the first private IPv4 address.
  static Future<String?> _privateInterfaceAddress() async {
    try {
      final interfaces = await NetworkInterface.list(
          type: InternetAddressType.IPv4, includeLoopback: false);
      // Prefer Wi-Fi interfaces (wlan0 on Android, en0 on iOS).
      interfaces.sort((a, b) => _rank(a.name).compareTo(_rank(b.name)));
      for (final i in interfaces) {
        for (final a in i.addresses) {
          final v = Ipv4.parse(a.address);
          if (v != null && Ipv4.isPrivate(v)) return a.address;
        }
      }
    } catch (_) {}
    return null;
  }

  static int _rank(String name) =>
      name.startsWith('wlan') || name == 'en0' ? 0 : 1;
}
