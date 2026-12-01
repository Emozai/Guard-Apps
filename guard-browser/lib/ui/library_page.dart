import 'package:material_ui/material_ui.dart';

import '../core/store.dart';
import 'common.dart';

/// Bookmarks and history.
class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  Widget build(BuildContext context) {
    final state = BrowserScope.of(context);
    void open(PageEntry e) {
      state.activeTab.open(e.uri);
      Navigator.pop(context);
    }

    return DefaultTabController(
      length: 2,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Library'),
          bottom: const TabBar(tabs: [
            Tab(icon: Icon(Icons.bookmarks_outlined), text: 'Bookmarks'),
            Tab(icon: Icon(Icons.history), text: 'History'),
          ]),
        ),
        body: TabBarView(
          children: [
            _EntryList(
              entries: state.bookmarks,
              empty: 'No bookmarks yet. Open the menu on any page and tap '
                  '"Bookmark this page".',
              onOpen: open,
              onDelete: state.removeBookmark,
            ),
            Column(
              children: [
                if (state.history.isNotEmpty)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8, top: 4),
                      child: TextButton.icon(
                        onPressed: () => _confirmClear(context),
                        icon: const Icon(Icons.delete_sweep_outlined),
                        label: const Text('Clear history'),
                      ),
                    ),
                  ),
                Expanded(
                  child: _EntryList(
                    entries: state.history,
                    empty: 'Pages you visit will show up here. History is '
                        'stored only on this phone.',
                    onOpen: open,
                    onDelete: state.removeHistory,
                    showTime: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final state = BrowserScope.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear all history?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Clear')),
        ],
      ),
    );
    if (ok ?? false) {
      await state.clearBrowsingData(cookies: false, cache: false);
    }
  }
}

class _EntryList extends StatelessWidget {
  const _EntryList({
    required this.entries,
    required this.empty,
    required this.onOpen,
    required this.onDelete,
    this.showTime = false,
  });

  final List<PageEntry> entries;
  final String empty;
  final void Function(PageEntry) onOpen;
  final Future<void> Function(PageEntry) onDelete;
  final bool showTime;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(empty,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
      );
    }
    return ListView.builder(
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final e = entries[i];
        return Dismissible(
          key: ValueKey(e.url),
          direction: DismissDirection.endToStart,
          background: Container(
            color: Theme.of(context).colorScheme.errorContainer,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 24),
            child: const Icon(Icons.delete_outline),
          ),
          onDismissed: (_) => onDelete(e),
          child: ListTile(
            leading: SiteAvatar(url: e.url),
            title: Text(e.title.isEmpty ? shortUrl(e.url) : e.title,
                maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
                showTime
                    ? '${shortUrl(e.url)} · ${formatAgo(e.time)}'
                    : shortUrl(e.url),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            onTap: () => onOpen(e),
          ),
        );
      },
    );
  }
}
