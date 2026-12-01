import 'package:material_ui/material_ui.dart';

import '../models/device.dart';
import '../models/finding.dart';
import '../services/port_catalog.dart';
import '../state/app_state.dart';
import 'common.dart';

enum _Filter { all, unknown, trusted }

class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key});

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  _Filter _filter = _Filter.all;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final report = state.report;
    if (report == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Devices')),
        body: const EmptyState(
          icon: Icons.devices_other,
          title: 'No scan yet',
          body: 'Run a scan from the Overview tab to see every device on '
              'your network.',
        ),
      );
    }

    final all = report.devices;
    final unknown = all.where((d) => !state.isTrusted(d)).toList();
    final trusted = all.where(state.isTrusted).toList();
    final shown = switch (_filter) {
      // Unknown devices first, so a possible intruder is never off-screen.
      _Filter.all => [...unknown, ...trusted],
      _Filter.unknown => unknown,
      _Filter.trusted => trusted,
    };

    return Scaffold(
      appBar: AppBar(
        title: Text('Devices (${all.length})'),
        actions: [
          if (unknown.isNotEmpty)
            TextButton(
              onPressed: () => _confirmTrustAll(context, state, unknown),
              child: const Text('Trust all'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          SegmentedButton<_Filter>(
            segments: [
              ButtonSegment(
                  value: _Filter.all, label: Text('All ${all.length}')),
              ButtonSegment(
                  value: _Filter.unknown,
                  label: Text('Unknown ${unknown.length}')),
              ButtonSegment(
                  value: _Filter.trusted,
                  label: Text('Trusted ${trusted.length}')),
            ],
            selected: {_filter},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _filter = s.first),
          ),
          if (unknown.isNotEmpty) ...[
            const SizedBox(height: 12),
            const AdviceBox(
              'Tap a device to name it and mark it as trusted. Anything you '
              'don\'t recognize could be an intruder. Your router\'s '
              '"connected devices" page shows each device\'s maker, which '
              'helps you tell them apart.',
            ),
          ],
          const SizedBox(height: 8),
          if (shown.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 32),
              child: Center(child: Text('Nothing here.')),
            ),
          for (final d in shown) _DeviceTile(device: d),
          const SizedBox(height: 16),
          Text(
            'Phones and laptops that are asleep, or that block all incoming '
            'connections, may not show up. Scan again if one is missing.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmTrustAll(
      BuildContext context, AppState state, List<NetworkDevice> devices) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Trust all devices?'),
        content: Text(
            'Only do this if you recognize all ${devices.length} unknown '
            'devices. Future scans will then warn you about anything new.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Trust all')),
        ],
      ),
    );
    if (ok ?? false) await state.trustAll(devices);
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({required this.device});

  final NetworkDevice device;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final trusted = state.isTrusted(device);
    final risky = device.openPorts.any((p) =>
        (device.isGateway
            ? PortCatalog.info(p).onRouter
            : PortCatalog.info(p).onDevice) >=
        Severity.warning);
    final ok = SeverityStyle.of(context, Severity.ok);
    final warn = SeverityStyle.of(context, Severity.warning);

    final subtitle = [
      device.ip,
      device.type.label,
      if (device.openPorts.isNotEmpty)
        '${device.openPorts.length} open service'
            '${device.openPorts.length == 1 ? '' : 's'}',
    ].join(' · ');

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          useSafeArea: true,
          builder: (_) => AppScope(
              state: state, child: DeviceSheet(device: device)),
        ),
        leading: CircleAvatar(
          backgroundColor:
              trusted ? scheme.primaryContainer : warn.container,
          child: Icon(deviceIcon(device.type),
              color: trusted ? scheme.onPrimaryContainer : warn.color),
        ),
        title: Text(state.shortName(device),
            maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(subtitle),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (risky)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(Icons.warning_rounded, color: warn.color, size: 20),
              ),
            trusted
                ? Icon(Icons.verified, color: ok.color)
                : Text('Unknown',
                    style: TextStyle(
                        color: warn.color, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

class DeviceSheet extends StatefulWidget {
  const DeviceSheet({super.key, required this.device});

  final NetworkDevice device;

  @override
  State<DeviceSheet> createState() => _DeviceSheetState();
}

class _DeviceSheetState extends State<DeviceSheet> {
  late final TextEditingController _name;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _name.text = AppScope.of(context).known[widget.device.identity]?.label ?? '';
      _initialized = true;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final d = widget.device;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final locked = d.isSelf || d.isGateway;

    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: scheme.primaryContainer,
                  child: Icon(deviceIcon(d.type),
                      size: 28, color: scheme.onPrimaryContainer),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(state.shortName(d), style: text.titleLarge),
                      Text('${d.ip} · probably ${d.type.label.toLowerCase()}',
                          style: text.bodyMedium
                              ?.copyWith(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('I recognize this device'),
              subtitle: Text(locked
                  ? 'Always trusted.'
                  : 'Trusted devices won\'t be reported as possible intruders.'),
              value: state.isTrusted(d),
              onChanged: locked ? null : (v) => state.setTrusted(d, v),
            ),
            if (!locked) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Your name for it',
                  hintText: 'e.g. Living room TV',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: 'Save name',
                    icon: const Icon(Icons.check),
                    onPressed: () {
                      state.rename(d, _name.text);
                      FocusScope.of(context).unfocus();
                    },
                  ),
                ),
                onSubmitted: (v) => state.rename(d, v),
              ),
            ],
            const SectionHeader('Names it announced'),
            if (d.names.isEmpty)
              Text('This device didn\'t tell us its name.',
                  style: text.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant)),
            for (final e in d.names.entries)
              _Row(label: e.key.label, value: e.value),
            SectionHeader(
              'Open services',
              subtitle: d.isSelf
                  ? 'Not checked for this phone.'
                  : 'Network services this device accepts connections on.',
            ),
            if (!d.isSelf && d.openPorts.isEmpty)
              Text('None found. That\'s normal for phones and well-secured '
                  'devices.',
                  style: text.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant)),
            for (final p in d.openPorts) _PortRow(port: p, onRouter: d.isGateway),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(label,
                style: text.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
          Expanded(child: SelectableText(value, style: text.bodyMedium)),
        ],
      ),
    );
  }
}

class _PortRow extends StatelessWidget {
  const _PortRow({required this.port, required this.onRouter});

  final int port;
  final bool onRouter;

  @override
  Widget build(BuildContext context) {
    final info = PortCatalog.info(port);
    final severity = onRouter ? info.onRouter : info.onDevice;
    final style = SeverityStyle.of(context, severity);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(
          severity == Severity.ok ? Icons.lan_outlined : style.icon,
          color: severity == Severity.ok
              ? Theme.of(context).colorScheme.outline
              : style.color),
      title: Text('${info.name} · port $port'),
      subtitle:
          severity == Severity.ok || info.why == null ? null : Text(info.why!),
    );
  }
}
