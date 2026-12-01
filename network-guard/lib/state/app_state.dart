import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/device.dart';
import '../models/finding.dart';
import '../models/scan_report.dart';
import '../services/findings_engine.dart';
import '../services/network_info_service.dart';
import '../services/port_prober.dart';
import '../services/security_scanner.dart';
import '../services/upnp_client.dart';

/// Saves everything on the phone only. Nothing is uploaded anywhere.
class Storage {
  Storage(this._prefs);

  final SharedPreferencesWithCache _prefs;

  static const _kReport = 'report.latest';
  static const _kPrevious = 'report.previous';
  static const _kKnown = 'devices.known';
  static const _kChecklist = 'guide.checklist';

  static Future<Storage> open() async => Storage(
        await SharedPreferencesWithCache.create(
          cacheOptions: const SharedPreferencesWithCacheOptions(
            allowList: {_kReport, _kPrevious, _kKnown, _kChecklist},
          ),
        ),
      );

  ScanReport? _report(String key) {
    final raw = _prefs.getString(key);
    if (raw == null) return null;
    try {
      return ScanReport.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null; // saved by an incompatible version
    }
  }

  ScanReport? get latest => _report(_kReport);
  ScanReport? get previous => _report(_kPrevious);

  Future<void> saveReports(ScanReport latest, ScanReport? previous) async {
    await _prefs.setString(_kReport, jsonEncode(latest.toJson()));
    if (previous != null) {
      await _prefs.setString(_kPrevious, jsonEncode(previous.toJson()));
    }
  }

  Map<String, KnownDevice> get known {
    final raw = _prefs.getString(_kKnown);
    if (raw == null) return {};
    try {
      final list = (jsonDecode(raw) as List)
          .map((e) => KnownDevice.fromJson(e as Map<String, dynamic>));
      return {for (final k in list) k.identity: k};
    } catch (_) {
      return {};
    }
  }

  Future<void> saveKnown(Map<String, KnownDevice> known) => _prefs.setString(
      _kKnown, jsonEncode(known.values.map((k) => k.toJson()).toList()));

  Map<String, bool> get checklist {
    final raw = _prefs.getString(_kChecklist);
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map).cast<String, bool>();
    } catch (_) {
      return {};
    }
  }

  Future<void> saveChecklist(Map<String, bool> v) =>
      _prefs.setString(_kChecklist, jsonEncode(v));
}

class AppState extends ChangeNotifier {
  AppState({
    required this._storage,
    NetworkInfoService? networkInfo,
    SecurityScanner? scanner,
  })  : _networkInfo = networkInfo ?? NetworkInfoService(),
        _scanner = scanner ?? SecurityScanner();

  final Storage _storage;
  final NetworkInfoService _networkInfo;
  final SecurityScanner _scanner;

  ScanReport? report;
  ScanReport? previous;
  Map<String, KnownDevice> known = {};
  Map<String, bool> checklist = {};
  LocalNetwork? network;
  bool networkChecked = false;

  bool scanning = false;
  String phase = '';
  double progress = 0;
  String? error;
  CancelToken? _cancel;

  List<Finding>? _findings;

  void load() {
    report = _storage.latest;
    previous = _storage.previous;
    known = _storage.known;
    checklist = _storage.checklist;
    notifyListeners();
  }

  Future<void> refreshNetwork() async {
    network = await _networkInfo.read();
    networkChecked = true;
    notifyListeners();
    final gateway = network?.gateway;
    if (!kIsWeb && Platform.isIOS && gateway != null) {
      await _askForLocalNetworkAccess(gateway);
    }
  }

  /// iOS shows its "allow local network access?" prompt the first time an
  /// app touches the LAN, and connections fail until the user answers. Send
  /// one harmless UPnP search to the router at launch so the prompt appears
  /// before the user starts a scan rather than in the middle of one.
  static Future<void> _askForLocalNetworkAccess(String gateway) async {
    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.send(
          UpnpClient.mSearch('$gateway:1900', 'upnp:rootdevice'),
          InternetAddress(gateway, type: InternetAddressType.IPv4),
          1900);
      socket.close();
    } catch (_) {}
  }

  List<Finding> get findings {
    final r = report;
    if (r == null) return const [];
    return _findings ??=
        FindingsEngine.evaluate(r, known: known, previous: previous);
  }

  Severity? get overall =>
      report == null ? null : Severity.max(findings.map((f) => f.severity));

  int get untrustedCount => report == null
      ? 0
      : report!.otherDevices
          .where((d) => !FindingsEngine.isTrusted(d, known))
          .length;

  @override
  void notifyListeners() {
    _findings = null;
    super.notifyListeners();
  }

  Future<void> startScan() async {
    if (scanning) return;
    error = null;
    scanning = true;
    phase = 'Checking your Wi-Fi connection…';
    progress = 0;
    notifyListeners();

    final cancel = _cancel = CancelToken();
    try {
      await refreshNetwork();
      final net = network;
      if (net == null) {
        error = 'Connect this phone to your home Wi-Fi, then try again.';
        return;
      }
      final result = await _scanner.run(
        net,
        cancel: cancel,
        onProgress: (p, f) {
          phase = p;
          progress = f;
          notifyListeners();
        },
      );
      // Keep the last scan of the same network to compare against.
      final last = report;
      if (last != null) previous = last;
      report = result;
      await _storage.saveReports(result, previous);
    } on ScanCancelled {
      error = 'Scan stopped.';
    } catch (e) {
      error = 'The scan failed: $e';
    } finally {
      scanning = false;
      _cancel = null;
      notifyListeners();
    }
  }

  void cancelScan() => _cancel?.cancel();

  bool isTrusted(NetworkDevice d) => FindingsEngine.isTrusted(d, known);

  String displayName(NetworkDevice d) => FindingsEngine.describe(d, known);

  /// Name for list rows, where the IP address is already shown below it.
  String shortName(NetworkDevice d) {
    final label = known[d.identity]?.label;
    if (label != null && label.isNotEmpty) return label;
    if (d.isSelf) return 'This phone';
    if (d.isGateway) return 'Your router';
    return d.displayName ?? 'Unnamed device';
  }

  KnownDevice _entry(NetworkDevice d) =>
      known.putIfAbsent(d.identity, () => KnownDevice(identity: d.identity));

  Future<void> setTrusted(NetworkDevice d, bool trusted) async {
    _entry(d).trusted = trusted;
    notifyListeners();
    await _storage.saveKnown(known);
  }

  Future<void> trustAll(Iterable<NetworkDevice> devices) async {
    for (final d in devices) {
      _entry(d).trusted = true;
    }
    notifyListeners();
    await _storage.saveKnown(known);
  }

  Future<void> rename(NetworkDevice d, String label) async {
    final trimmed = label.trim();
    _entry(d).label = trimmed.isEmpty ? null : trimmed;
    notifyListeners();
    await _storage.saveKnown(known);
  }

  Future<void> setChecklist(String id, bool done) async {
    checklist[id] = done;
    notifyListeners();
    await _storage.saveChecklist(checklist);
  }
}
