import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/finding.dart';
import '../models/scan_report.dart';
import '../services/port_catalog.dart';
import '../util/ipv4.dart';
import 'common.dart';

class RouterPage extends StatelessWidget {
  const RouterPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final report = state.report;
    if (report == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Router')),
        body: const EmptyState(
          icon: Icons.router,
          title: 'No scan yet',
          body: 'Run a scan from the Overview tab to check your router.',
        ),
      );
    }
    final router = report.router;
    final text = Theme.of(context).textTheme;
    final muted = text.bodyMedium
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

    return Scaffold(
      appBar: AppBar(title: const Text('Router')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _RouterCard(router: router),
          SectionHeader('Open services on the router',
              subtitle: 'What your router accepts connections on from inside '
                  'your home.'),
          if (!router.reachable)
            Text('The router didn\'t answer, so its services couldn\'t be '
                'checked.', style: muted),
          if (router.reachable && router.openPorts.isEmpty)
            Text('No services found. Your router is locked down tightly.',
                style: muted),
          for (final p in router.openPorts) _RouterPortTile(port: p),
          const SectionHeader('Automatic port forwarding (UPnP)',
              subtitle: 'Ports your router has opened to the internet because '
                  'a device asked it to.'),
          ..._upnpSection(context, router),
          const SectionHeader('DNS checks',
              subtitle: 'Hacked routers often point DNS at the attacker so '
                  'that bank and email addresses lead to fake sites.'),
          if (report.dnsChecks.isEmpty) Text('Not run.', style: muted),
          for (final c in report.dnsChecks) CheckTile(c),
          const SectionHeader('Secure connection checks',
              subtitle: 'Genuine certificates mean nobody is reading your '
                  'encrypted traffic.'),
          if (report.httpsChecks.isEmpty) Text('Not run.', style: muted),
          for (final c in report.httpsChecks) CheckTile(c),
        ],
      ),
    );
  }

  List<Widget> _upnpSection(BuildContext context, RouterInfo router) {
    final ok = SeverityStyle.of(context, Severity.ok);
    final info = SeverityStyle.of(context, Severity.info);
    if (!router.upnpAvailable) {
      return [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.check_circle, color: ok.color),
          title: const Text('UPnP is off or not found'),
          subtitle: const Text(
              'Good: devices can\'t open ports in your router by themselves.'),
        ),
      ];
    }
    final mappings = router.portMappings;
    if (mappings == null) {
      return [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(info.icon, color: info.color),
          title: const Text('UPnP is on'),
          subtitle: const Text(
              'The router wouldn\'t list its forwards. Check "Port '
              'forwarding" or "UPnP" in the router settings.'),
        ),
      ];
    }
    if (mappings.isEmpty) {
      return [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(info.icon, color: info.color),
          title: const Text('UPnP is on, no ports open'),
          subtitle: const Text('Nothing is currently reachable from the '
              'internet through UPnP.'),
        ),
      ];
    }
    return [
      for (final m in mappings)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            PortCatalog.riskyForwardPorts.contains(m.internalPort)
                ? Icons.gpp_bad
                : Icons.swap_horiz,
            color: PortCatalog.riskyForwardPorts.contains(m.internalPort)
                ? SeverityStyle.of(context, Severity.danger).color
                : null,
          ),
          title: Text('Internet port ${m.externalPort}/${m.protocol} → '
              '${m.internalClient}:${m.internalPort}'),
          subtitle: Text([
            PortCatalog.name(m.internalPort),
            if (m.description.isNotEmpty) '"${m.description}"',
            if (!m.enabled) 'disabled',
          ].join(' · ')),
        ),
    ];
  }
}

class _RouterCard extends StatelessWidget {
  const _RouterCard({required this.router});

  final RouterInfo router;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final name = router.model ??
        router.upnpName ??
        router.adminPageTitle ??
        'Your router';
    final ext = Ipv4.parse(router.externalIp);
    String? extNote;
    if (ext != null && (Ipv4.isPrivate(ext) || Ipv4.isCgnat(ext))) {
      extNote = 'Your provider shares one public address between customers '
          '(CGNAT), so devices on the internet can\'t reach your router '
          'directly.';
    }

    final rows = <(String, String)>[
      ('Address', router.ip),
      if (router.adminPageTitle != null &&
          router.adminPageTitle != name) ('Settings page', router.adminPageTitle!),
      if (router.adminServerHeader != null) ('Web server', router.adminServerHeader!),
      if (router.externalIp != null) ('Internet address', router.externalIp!),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: scheme.primaryContainer,
                  child: Icon(Icons.router, color: scheme.onPrimaryContainer),
                ),
                const SizedBox(width: 16),
                Expanded(child: Text(name, style: text.titleLarge)),
              ],
            ),
            const SizedBox(height: 12),
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 130,
                      child: Text(label,
                          style: text.bodyMedium
                              ?.copyWith(color: scheme.onSurfaceVariant)),
                    ),
                    Expanded(child: SelectableText(value)),
                  ],
                ),
              ),
            if (extNote != null) ...[
              const SizedBox(height: 8),
              Text(extNote,
                  style: text.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant)),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => launchUrl(
                Uri.parse(router.adminUrl ?? 'http://${router.ip}/'),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open router settings'),
            ),
          ],
        ),
      ),
    );
  }
}

class _RouterPortTile extends StatelessWidget {
  const _RouterPortTile({required this.port});

  final int port;

  @override
  Widget build(BuildContext context) {
    final info = PortCatalog.info(port);
    final style = SeverityStyle.of(context, info.onRouter);
    final isOk = info.onRouter == Severity.ok;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(isOk ? Icons.check_circle_outline : style.icon,
          color: isOk ? SeverityStyle.of(context, Severity.ok).color : style.color),
      title: Text('${info.name} · port $port'),
      subtitle: Text(isOk
          ? 'Normal for a router.'
          : (info.why ?? 'Review whether you need this.')),
    );
  }
}
