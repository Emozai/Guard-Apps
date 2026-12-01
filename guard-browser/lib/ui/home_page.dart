import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// What a new tab shows: search, bookmarks and recent pages.
class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.onOpen, required this.onSearchTap});

  final void Function(Uri uri) onOpen;
  final VoidCallback onSearchTap;

  @override
  Widget build(BuildContext context) {
    final state = BrowserScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final recent = state.history.take(5).toList();
    final bookmarks = state.bookmarks.take(8).toList();

    return Material(
      color: scheme.surface,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
        children: [
          Center(
            child: Icon(Icons.shield_moon_outlined,
                size: 56, color: scheme.primary),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text('Guard Browser',
                style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 24),
          InkWell(
            borderRadius: BorderRadius.circular(28),
            onTap: onSearchTap,
            child: Ink(
              height: 56,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(28),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 20),
                  Icon(Icons.search, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('Search ${state.searchEngine.label}',
                        style: text.bodyLarge
                            ?.copyWith(color: scheme.onSurfaceVariant)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _ProtectionCard(
            blocking: state.settings.blockTrackers,
            httpsOnly: state.settings.httpsOnly,
            blocked: state.blockedTotal,
          ),
          if (bookmarks.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('Bookmarks', style: text.titleMedium),
            const SizedBox(height: 12),
            LayoutBuilder(builder: (context, box) {
              final width = (box.maxWidth / 4).floorToDouble();
              return Wrap(
                children: [
                  for (final b in bookmarks)
                    SizedBox(
                      width: width,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => onOpen(b.uri),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Column(
                            children: [
                              SiteAvatar(url: b.url, radius: 22),
                              const SizedBox(height: 6),
                              Text(
                                b.title.isEmpty ? shortUrl(b.url) : b.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.labelMedium,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            }),
          ],
          if (recent.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Recently visited', style: text.titleMedium),
            const SizedBox(height: 4),
            for (final h in recent)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SiteAvatar(url: h.url),
                title: Text(h.title.isEmpty ? shortUrl(h.url) : h.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(shortUrl(h.url),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => onOpen(h.uri),
              ),
          ],
        ],
      ),
    );
  }
}

class _ProtectionCard extends StatelessWidget {
  const _ProtectionCard(
      {required this.blocking, required this.httpsOnly, required this.blocked});

  final bool blocking;
  final bool httpsOnly;
  final int blocked;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final on = blocking && httpsOnly;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: on ? scheme.primaryContainer : scheme.errorContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Icon(on ? Icons.verified_user : Icons.gpp_maybe,
              size: 36,
              color: on ? scheme.onPrimaryContainer : scheme.onErrorContainer),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  blocking
                      ? '${_format(blocked)} trackers blocked'
                      : 'Tracker blocking is off',
                  style: text.titleMedium?.copyWith(
                      color: on
                          ? scheme.onPrimaryContainer
                          : scheme.onErrorContainer,
                      fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (blocking) 'Ad and tracking companies can\'t follow you',
                    httpsOnly
                        ? 'Encrypted connections only'
                        : 'HTTPS-only mode is off',
                  ].join(' · '),
                  style: text.bodySmall?.copyWith(
                      color: on
                          ? scheme.onPrimaryContainer
                          : scheme.onErrorContainer),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _format(int n) {
    final s = n.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }
}
