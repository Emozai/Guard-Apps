import '../models/device.dart';
import '../models/finding.dart';
import '../models/scan_report.dart';
import '../util/ipv4.dart';
import 'port_catalog.dart';

/// Turns raw scan results into plain-language findings.
///
/// This runs whenever the results are shown, not just once after a scan,
/// so marking a device as trusted immediately clears its warning.
class FindingsEngine {
  FindingsEngine._();

  static List<Finding> evaluate(
    ScanReport report, {
    required Map<String, KnownDevice> known,
    ScanReport? previous,
  }) {
    final out = <Finding>[];
    _network(report, previous, out);
    _router(report, previous, out);
    _upnp(report, known, out);
    _devices(report, known, previous, out);
    _checks(report.dnsChecks, FindingCategory.dns, out);
    _checks(report.httpsChecks, FindingCategory.https, out);

    // Most serious first; stable within each severity.
    final indexed = out.asMap().entries.toList()
      ..sort((a, b) {
        final s = b.value.severity.index.compareTo(a.value.severity.index);
        return s != 0 ? s : a.key.compareTo(b.key);
      });
    final sorted = [for (final e in indexed) e.value];

    if (!out.any((f) => f.severity >= Severity.warning)) {
      // Lead with the good news; any notes follow it.
      sorted.insert(
        0,
        const Finding(
          id: 'all-clear',
          severity: Severity.ok,
          category: FindingCategory.network,
          title: 'No signs of intrusion found',
          detail: 'Your router, DNS and secure connections look normal, and '
              'every device on the network is one you trust.',
          advice: 'Run a scan now and then, especially after new devices '
              'join or something seems off. The Guide tab has tips to keep '
              'your router locked down.',
        ),
      );
    }
    return sorted;
  }

  static bool isTrusted(NetworkDevice d, Map<String, KnownDevice> known) =>
      d.isSelf || d.isGateway || (known[d.identity]?.trusted ?? false);

  static String describe(NetworkDevice d, Map<String, KnownDevice> known) {
    final label = known[d.identity]?.label;
    if (label != null && label.isNotEmpty) return label;
    if (d.isSelf) return 'This phone';
    if (d.isGateway) return 'Your router';
    return d.displayName ?? '${d.type == DeviceType.unknown ? 'Unnamed device' : d.type.label} (${d.ip})';
  }

  static void _network(ScanReport r, ScanReport? prev, List<Finding> out) {
    if (r.otherDevices.isEmpty && !r.router.reachable) {
      out.add(const Finding(
        id: 'net-isolated',
        severity: Severity.warning,
        category: FindingCategory.network,
        title: 'Couldn\'t see any other devices',
        detail: 'Not even the router answered. Either this app isn\'t allowed '
            'to access the local network, or this Wi-Fi keeps devices apart '
            '(common on guest and public networks).',
        advice: 'On iPhone: Settings → Privacy & Security → Local Network → '
            'turn on Network Guard, then scan again.',
      ));
    }
    if (r.rangeTruncated) {
      out.add(Finding(
        id: 'net-large',
        severity: Severity.info,
        category: FindingCategory.network,
        title: 'Large network: only part of it was scanned',
        detail: 'This network is bigger than a typical home network, so only '
            'the addresses nearest this phone (${r.cidr}) were checked.',
      ));
    }
    // Same subnet but a different router address: someone may be running a
    // rogue DHCP server, or the router was replaced.
    if (prev != null &&
        prev.cidr == r.cidr &&
        prev.router.ip != r.router.ip) {
      out.add(Finding(
        id: 'net-gateway-changed',
        severity: Severity.warning,
        category: FindingCategory.network,
        title: 'Your router\'s address changed',
        detail: 'Last scan the router was ${prev.router.ip}; now this phone is '
            'told to use ${r.router.ip}. That happens when a router is '
            'replaced or reconfigured, but also when an attacker sets up a '
            'fake router on the network to intercept traffic.',
        advice: 'If you didn\'t change anything, restart your router and scan '
            'again. If it persists, look for an unknown device at '
            '${r.router.ip}.',
      ));
    }
  }

  static void _router(ScanReport r, ScanReport? prev, List<Finding> out) {
    final samePrevRouter =
        prev != null && prev.router.ip == r.router.ip && prev.router.reachable;
    for (final port in r.router.openPorts) {
      final info = PortCatalog.info(port);
      if (info.onRouter == Severity.ok) continue;
      final isNew = samePrevRouter && !prev.router.openPorts.contains(port);
      out.add(Finding(
        id: 'router-port-$port',
        severity: isNew && info.onRouter == Severity.info
            ? Severity.warning
            : info.onRouter,
        category: FindingCategory.router,
        title: 'Router has ${info.name} open (port $port)'
            '${isNew ? ' — new since last scan' : ''}',
        detail: info.why ?? 'Port $port is open on your router.',
        advice: isNew
            ? 'This wasn\'t open last time. If you didn\'t change a router '
                'setting, someone else may have. Log in and review the '
                'settings.'
            : _routerAdvice(port),
      ));
    }
  }

  static String _routerAdvice(int port) => switch (port) {
        23 || 21 || 32764 || 37215 || 52869 =>
          'Update the router firmware. If the router no longer gets updates, '
              'replace it. If you can, turn this service off in the router '
              'settings.',
        80 => 'Change the router admin password if it is still the default '
            '(often on a sticker under the router).',
        8080 || 8081 || 8443 || 8888 =>
          'In the router settings, turn off "Remote management" / "Web access '
              'from WAN" unless you need it.',
        _ => 'If you don\'t use this, turn it off in the router settings.',
      };

  static void _upnp(
      ScanReport r, Map<String, KnownDevice> known, List<Finding> out) {
    final router = r.router;
    if (!router.upnpAvailable) return;
    final mappings = router.portMappings;
    if (mappings == null || mappings.isEmpty) {
      out.add(Finding(
        id: 'upnp-on',
        severity: Severity.info,
        category: FindingCategory.upnp,
        title: 'UPnP automatic port opening is on',
        detail: mappings == null
            ? 'Your router lets devices open ports to the internet by '
                'themselves, but wouldn\'t tell us which ones are open.'
            : 'Your router lets devices open ports to the internet by '
                'themselves. No ports are open right now.',
        advice: 'Apps, and malware, can use UPnP without asking you. Turn it '
            'off in the router settings unless a game console or app needs '
            'it.',
      ));
      return;
    }

    final byIp = {for (final d in r.devices) d.ip: d};
    for (final m in mappings) {
      final target = byIp[m.internalClient];
      final targetName = target != null
          ? describe(target, known)
          : m.internalClient;
      final service = PortCatalog.info(m.internalPort).name;
      final fromAnyone = m.remoteHost.isEmpty || m.remoteHost == '0.0.0.0';
      final client = Ipv4.parse(m.internalClient);

      Severity severity;
      String why;
      if (PortCatalog.riskyForwardPorts.contains(m.internalPort)) {
        severity = Severity.danger;
        why = '$service should never be reachable from the internet. '
            'Attackers scan for it constantly.';
      } else if (client == null || !Ipv4.isPrivate(client)) {
        severity = Severity.warning;
        why = 'The forward points to an unusual address.';
      } else if (target == null) {
        severity = Severity.warning;
        why = 'It points to a device that isn\'t on the network right now.';
      } else if (!isTrusted(target, known)) {
        severity = Severity.warning;
        why = 'It points to a device you haven\'t marked as trusted.';
      } else {
        severity = Severity.info;
        why = 'It points to a device you trust. Consoles, media servers and '
            'video-call apps do this normally.';
      }
      final desc = m.description.isEmpty ? '' : ' ("${m.description}")';
      out.add(Finding(
        id: 'upnp-${m.key}',
        severity: severity,
        category: FindingCategory.upnp,
        title: 'Internet port ${m.externalPort}/${m.protocol} is forwarded '
            'to $targetName',
        detail: 'Your router accepts connections from '
            '${fromAnyone ? 'anyone on the internet' : m.remoteHost} on port '
            '${m.externalPort} and passes them to ${m.internalClient}:'
            '${m.internalPort} ($service)$desc. $why',
        advice: severity == Severity.info
            ? null
            : 'If you don\'t know why this exists, turn off UPnP in the router '
                'settings (that removes these forwards), then check the '
                'device it points to.',
      ));
    }
  }

  static void _devices(ScanReport r, Map<String, KnownDevice> known,
      ScanReport? prev, List<Finding> out) {
    final others = r.otherDevices.toList();
    final reviewedAny = known.values.any((k) => k.trusted);
    final untrusted = others.where((d) => !isTrusted(d, known)).toList();

    if (!reviewedAny && untrusted.isNotEmpty) {
      // First run: one gentle prompt instead of a wall of warnings.
      out.add(Finding(
        id: 'devices-first-review',
        severity: Severity.info,
        category: FindingCategory.devices,
        title: 'Review the ${untrusted.length} devices on your network',
        detail: 'This is your first scan. Open the Devices tab and mark the '
            'devices you recognize as trusted. Future scans will warn you '
            'about anything new.',
        advice: 'Anything you don\'t recognize could be a neighbour on your '
            'Wi-Fi or a hidden gadget. Compare with the connected-devices '
            'list in your router\'s settings.',
      ));
    } else {
      final prevIds = prev?.devices.map((d) => d.identity).toSet() ?? {};
      for (final d in untrusted) {
        final isNew = prev != null && !prevIds.contains(d.identity);
        final ports = d.openPorts.isEmpty
            ? 'no open services'
            : d.openPorts.map(PortCatalog.name).join(', ');
        out.add(Finding(
          id: 'device-unknown-${d.identity}',
          severity: Severity.warning,
          category: FindingCategory.devices,
          title: '${isNew ? 'New' : 'Unrecognized'} device: ${describe(d, known)}',
          detail: 'Address ${d.ip}. Looks like: ${d.type.label}. '
              'Services: $ports.',
          advice: 'If it\'s yours, mark it as trusted in the Devices tab. If '
              'you don\'t recognize it, change your Wi-Fi password: every '
              'device will have to reconnect with the new password, which '
              'locks out intruders.',
        ));
      }
    }

    for (final d in others) {
      for (final port in d.openPorts) {
        final info = PortCatalog.info(port);
        if (info.onDevice < Severity.warning) continue;
        out.add(Finding(
          id: 'device-port-${d.identity}-$port',
          severity: info.onDevice,
          category: FindingCategory.devices,
          title: '${describe(d, known)} has ${info.name} open (port $port)',
          detail: info.why ?? 'Port $port is open on ${d.ip}.',
          advice: 'Check the device\'s settings, update its software, or '
              'unplug it if you can\'t tell what it is.',
        ));
      }
    }
  }

  static void _checks(
      List<CheckResult> checks, FindingCategory category, List<Finding> out) {
    for (final c in checks) {
      if (c.status != CheckStatus.warn && c.status != CheckStatus.fail) {
        continue;
      }
      out.add(Finding(
        id: c.id,
        severity: c.status.severity,
        category: category,
        title: c.title,
        detail: c.detail,
        advice: c.advice,
      ));
    }
  }
}

extension on Severity {
  bool operator <(Severity other) => index < other.index;
}
