import 'package:material_ui/material_ui.dart';

import '../models/device.dart';
import '../models/finding.dart';
import '../state/app_state.dart';

/// Gives every widget below it access to the [AppState].
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

class SeverityStyle {
  const SeverityStyle(this.color, this.container, this.icon, this.label);

  final Color color;
  final Color container;
  final IconData icon;
  final String label;

  static SeverityStyle of(BuildContext context, Severity s) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (s) {
      Severity.ok => SeverityStyle(
          dark ? const Color(0xFF81C995) : const Color(0xFF1E8E3E),
          dark ? const Color(0xFF16351F) : const Color(0xFFE6F4EA),
          Icons.check_circle,
          'OK'),
      Severity.info => SeverityStyle(
          dark ? const Color(0xFF8AB4F8) : const Color(0xFF1A73E8),
          dark ? const Color(0xFF172B47) : const Color(0xFFE8F0FE),
          Icons.info,
          'Info'),
      Severity.warning => SeverityStyle(
          dark ? const Color(0xFFFCC934) : const Color(0xFFB06000),
          dark ? const Color(0xFF3D3013) : const Color(0xFFFEF7E0),
          Icons.warning_rounded,
          'Review'),
      Severity.danger => SeverityStyle(
          dark ? const Color(0xFFF28B82) : const Color(0xFFC5221F),
          dark ? const Color(0xFF451C1A) : const Color(0xFFFCE8E6),
          Icons.gpp_bad,
          'Serious'),
    };
  }
}

IconData deviceIcon(DeviceType t) => switch (t) {
      DeviceType.router => Icons.router,
      DeviceType.thisDevice => Icons.smartphone,
      DeviceType.phone => Icons.phone_android,
      DeviceType.appleDevice => Icons.phone_iphone,
      DeviceType.computer => Icons.computer,
      DeviceType.tv => Icons.tv,
      DeviceType.speaker => Icons.speaker,
      DeviceType.printer => Icons.print,
      DeviceType.camera => Icons.videocam,
      DeviceType.smartHome => Icons.lightbulb_outline,
      DeviceType.console => Icons.sports_esports,
      DeviceType.storage => Icons.storage,
      DeviceType.unknown => Icons.device_unknown,
    };

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(subtitle!,
                style: t.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ],
      ),
    );
  }
}

/// A finding with its explanation and advice, expandable.
class FindingCard extends StatelessWidget {
  const FindingCard(this.finding, {super.key});

  final Finding finding;

  @override
  Widget build(BuildContext context) {
    final style = SeverityStyle.of(context, finding.severity);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: finding.severity == Severity.danger,
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Icon(style.icon, color: style.color),
        title: Text(finding.title, style: text.titleSmall),
        subtitle: Text('${finding.category.label} · ${style.label}',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(finding.detail, style: text.bodyMedium),
          if (finding.advice != null) ...[
            const SizedBox(height: 12),
            AdviceBox(finding.advice!),
          ],
        ],
      ),
    );
  }
}

class AdviceBox extends StatelessWidget {
  const AdviceBox(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.tips_and_updates_outlined,
              size: 20, color: scheme.onSecondaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: scheme.onSecondaryContainer)),
          ),
        ],
      ),
    );
  }
}

/// One DNS or HTTPS test result.
class CheckTile extends StatelessWidget {
  const CheckTile(this.check, {super.key});

  final CheckResult check;

  @override
  Widget build(BuildContext context) {
    final style = SeverityStyle.of(context, check.status.severity);
    final icon = switch (check.status) {
      CheckStatus.pass => Icons.check_circle,
      CheckStatus.skipped => Icons.remove_circle_outline,
      _ => style.icon,
    };
    final color = check.status == CheckStatus.skipped
        ? Theme.of(context).colorScheme.outline
        : style.color;
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(check.title),
      subtitle: Text(check.detail),
      isThreeLine: check.detail.length > 60,
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState(
      {super.key, required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: scheme.outline),
            const SizedBox(height: 16),
            Text(title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(body,
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

String formatWhen(DateTime t, {DateTime? now}) {
  now ??= DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final time = '${two(t.hour)}:${two(t.minute)}';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(t.year, t.month, t.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'today at $time';
  if (diff == 1) return 'yesterday at $time';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug',
      'Sep', 'Oct', 'Nov', 'Dec'];
  return '${t.day} ${months[t.month - 1]} at $time';
}
