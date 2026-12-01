import 'package:material_ui/material_ui.dart';

import '../models/finding.dart';
import '../state/app_state.dart';
import 'common.dart';

class OverviewPage extends StatelessWidget {
  const OverviewPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final report = state.report;
    final findings = state.findings;
    return Scaffold(
      appBar: AppBar(title: const Text('Network Guard')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _StatusHero(state: state),
          const SizedBox(height: 16),
          _ScanControl(state: state),
          if (state.error != null) ...[
            const SizedBox(height: 12),
            _ErrorBanner(state.error!),
          ],
          if (report == null && !state.scanning) const _Intro(),
          if (report != null) ...[
            SectionHeader(
              'What we found',
              subtitle: 'Scanned ${report.hostsScanned} addresses on '
                  '${report.cidr} ${formatWhen(report.finishedAt)} '
                  '(${report.duration.inSeconds}s)',
            ),
            for (final f in findings) FindingCard(f),
          ],
        ],
      ),
    );
  }
}

class _StatusHero extends StatelessWidget {
  const _StatusHero({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final overall = state.overall;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    final (IconData icon, String title, String body) = switch (overall) {
      null => (
          Icons.shield_outlined,
          'Not scanned yet',
          'Check your home network for unknown devices, a tampered router '
              'and fake DNS.'
        ),
      Severity.ok || Severity.info => (
          Icons.verified_user,
          'No signs of intrusion',
          'Everything we checked looks normal.'
        ),
      Severity.warning => (
          Icons.gpp_maybe,
          'Some things need a look',
          'Nothing clearly malicious, but review the items below.'
        ),
      Severity.danger => (
          Icons.gpp_bad,
          'Possible threat found',
          'Something on your network looks wrong. See the details below.'
        ),
    };
    final style = overall == null
        ? null
        : SeverityStyle.of(
            context, overall == Severity.info ? Severity.ok : overall);
    final fg = style?.color ?? scheme.primary;
    final bg = style?.container ?? scheme.surfaceContainerHigh;

    final counts = <String>[];
    final danger =
        state.findings.where((f) => f.severity == Severity.danger).length;
    final warn =
        state.findings.where((f) => f.severity == Severity.warning).length;
    if (danger > 0) counts.add('$danger serious');
    if (warn > 0) counts.add('$warn to review');

    final net = state.network;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 48, color: fg),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: text.headlineSmall?.copyWith(
                            color: fg, fontWeight: FontWeight.w600)),
                    if (counts.isNotEmpty)
                      Text(counts.join(' · '),
                          style: text.titleSmall?.copyWith(color: fg)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(body, style: text.bodyMedium),
          if (net != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _Pill(Icons.smartphone, 'This phone ${net.ip}'),
                _Pill(Icons.router, 'Router ${net.gateway ?? 'unknown'}'),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(label, style: Theme.of(context).textTheme.labelMedium),
        ],
      ),
    );
  }
}

class _ScanControl extends StatelessWidget {
  const _ScanControl({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    if (!state.scanning) {
      return SizedBox(
        height: 56,
        child: FilledButton.icon(
          onPressed: state.startScan,
          icon: const Icon(Icons.radar),
          label: Text(state.report == null ? 'Scan my network' : 'Scan again',
              style: const TextStyle(fontSize: 16)),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(state.phase, style: Theme.of(context).textTheme.bodyLarge),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: LinearProgressIndicator(
                value: state.progress == 0 ? null : state.progress,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: state.cancelScan,
                child: const Text('Stop'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.wifi_off, color: scheme.onErrorContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(message,
                style: TextStyle(color: scheme.onErrorContainer)),
          ),
        ],
      ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro();

  static const _items = [
    (Icons.devices_other, 'Finds every device on your Wi-Fi',
        'So you can spot one that isn\'t yours.'),
    (Icons.router, 'Checks your router',
        'For risky open services, known backdoor ports and hidden port '
            'forwards.'),
    (Icons.dns, 'Tests DNS',
        'Hacked routers often send you to fake websites by changing DNS.'),
    (Icons.lock, 'Tests secure connections',
        'Detects someone intercepting encrypted (HTTPS) traffic.'),
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('What the scan does'),
        for (final (icon, title, body) in _items)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            leading: CircleAvatar(
              backgroundColor: scheme.primaryContainer,
              child: Icon(icon, color: scheme.onPrimaryContainer),
            ),
            title: Text(title),
            subtitle: Text(body),
          ),
        const SizedBox(height: 8),
        Text(
          'The scan runs on this phone and results are never uploaded. The '
          'DNS and HTTPS tests make ordinary connections to big sites such as '
          'Google and Apple. Only scan networks you own or have permission '
          'to test.',
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
