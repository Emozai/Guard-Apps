import 'package:material_ui/material_ui.dart';

import '../core/trackers.dart';
import '../core/url_logic.dart';
import '../state/browser_state.dart';
import 'common.dart';

Future<void> showSiteInfo(BuildContext context, BrowserTab tab) {
  final state = BrowserScope.of(context);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => BrowserScope(state: state, child: SiteInfoSheet(tab: tab)),
  );
}

/// Connection security and trackers for the current page.
class SiteInfoSheet extends StatelessWidget {
  const SiteInfoSheet({super.key, required this.tab});

  final BrowserTab tab;

  @override
  Widget build(BuildContext context) {
    final state = BrowserScope.of(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final url = tab.url;
    if (url == null) return const SizedBox(height: 120);
    final host = url.host;
    final security = SecurityStyle.of(context, tab.security);
    final globalBlocking = state.settings.blockTrackers;
    final siteBlocking = state.blockingEnabledFor(host);
    final trackers = tab.trackers.toList()..sort();

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SiteAvatar(url: url.toString(), radius: 22),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(UrlLogic.displayHost(url),
                      style: text.titleLarge,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Icon(security.icon, color: security.color),
                const SizedBox(width: 12),
                Text(security.label,
                    style: text.titleMedium?.copyWith(color: security.color)),
              ],
            ),
            const SizedBox(height: 8),
            Text(security.explanation, style: text.bodyMedium),
            if (state.insecureAllowed.contains(host)) ...[
              const SizedBox(height: 12),
              _ActionRow(
                text: 'You allowed this site without HTTPS.',
                action: 'Undo',
                onPressed: () {
                  state.removeInsecureException(host);
                  Navigator.pop(context);
                  tab.open(url.replace(scheme: 'https'));
                },
              ),
            ],
            const Divider(height: 40),
            Row(
              children: [
                Icon(Icons.track_changes, color: scheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    !globalBlocking
                        ? 'Tracker blocking is off'
                        : siteBlocking
                            ? '${trackers.length} '
                                '${trackers.length == 1 ? 'tracker' : 'trackers'} '
                                'blocked on this page'
                            : 'Trackers allowed on this site',
                    style: text.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (trackers.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in trackers)
                    Chip(
                      label: Text(Trackers.matchEntry(t) ?? t),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              )
            else if (globalBlocking && siteBlocking)
              Text('None found on this page so far.',
                  style: text.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant)),
            if (globalBlocking)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Block trackers on this site'),
                subtitle: const Text(
                    'Turn off if the site doesn\'t work properly.'),
                value: siteBlocking,
                onChanged: (v) async {
                  await state.setTrackersAllowed(host, !v);
                  await tab.reload();
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow(
      {required this.text, required this.action, required this.onPressed});

  final String text;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(text)),
        TextButton(onPressed: onPressed, child: Text(action)),
      ],
    );
  }
}
