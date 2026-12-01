import 'package:material_ui/material_ui.dart';

import '../core/url_logic.dart';
import '../state/browser_state.dart';
import 'common.dart';

class TabsPage extends StatelessWidget {
  const TabsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = BrowserScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('Tabs (${state.tabs.length})'),
        actions: [
          TextButton(
            onPressed: () {
              state.closeAllTabs();
              Navigator.pop(context);
            },
            child: const Text('Close all'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          state.newTab();
          Navigator.pop(context);
        },
        icon: const Icon(Icons.add),
        label: const Text('New tab'),
      ),
      body: GridView.builder(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 240,
          mainAxisExtent: 150,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: state.tabs.length,
        itemBuilder: (context, i) => _TabCard(
          tab: state.tabs[i],
          selected: i == state.activeIndex,
          onTap: () {
            state.selectTab(state.tabs[i]);
            Navigator.pop(context);
          },
          onClose: () => state.closeTab(state.tabs[i]),
        ),
      ),
    );
  }
}

class _TabCard extends StatelessWidget {
  const _TabCard({
    required this.tab,
    required this.selected,
    required this.onTap,
    required this.onClose,
  });

  final BrowserTab tab;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final url = tab.url;
    final security = SecurityStyle.of(context, tab.security);
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 2 : 1),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 0, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (tab.showHome || url == null)
                    Icon(Icons.home_outlined, color: scheme.primary)
                  else
                    SiteAvatar(url: url.toString(), radius: 12),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(tab.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall),
                  ),
                  IconButton(
                    tooltip: 'Close tab',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: onClose,
                  ),
                ],
              ),
              const Spacer(),
              if (!tab.showHome && url != null) ...[
                Row(
                  children: [
                    Icon(security.icon, size: 16, color: security.color),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(UrlLogic.displayHost(url),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall),
                    ),
                  ],
                ),
                if (tab.trackers.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('${tab.trackers.length} trackers blocked',
                        style: text.labelSmall
                            ?.copyWith(color: scheme.onSurfaceVariant)),
                  ),
              ] else
                Text('New tab',
                    style: text.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}
