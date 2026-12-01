import 'package:material_ui/material_ui.dart';

import '../core/search_engine.dart';
import '../core/trackers.dart';
import 'common.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = BrowserScope.of(context);
    final s = state.settings;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    Widget header(String title) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
          child: Text(title,
              style: text.titleSmall?.copyWith(color: scheme.primary)),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          header('Privacy and security'),
          SwitchListTile(
            secondary: const Icon(Icons.track_changes),
            title: const Text('Block trackers'),
            subtitle: Text('Stops ${Trackers.domains.length} advertising and '
                'tracking companies from following you from site to site.'),
            value: s.blockTrackers,
            onChanged: (v) => state.updateSettings((s) => s.blockTrackers = v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.lock_outline),
            title: const Text('HTTPS-only mode'),
            subtitle: const Text('Always use encrypted connections, and ask '
                'before opening a site that doesn\'t support them. Devices on '
                'your home network are exempt.'),
            value: s.httpsOnly,
            onChanged: (v) => state.updateSettings((s) => s.httpsOnly = v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.code),
            title: const Text('JavaScript'),
            subtitle: const Text('Turning it off makes browsing safer, but '
                'many sites stop working.'),
            value: s.javaScript,
            onChanged: (v) => state.updateSettings((s) => s.javaScript = v),
          ),
          header('Search engine'),
          for (final engine in SearchEngine.values)
            ListTile(
              leading: Icon(
                engine == s.searchEngine
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: engine == s.searchEngine ? scheme.primary : null,
              ),
              title: Text(engine.label),
              subtitle: engine.note == null ? null : Text(engine.note!),
              onTap: () => state.updateSettings((s) => s.searchEngine = engine),
            ),
          header('Site exceptions'),
          ListTile(
            leading: const Icon(Icons.lock_open),
            title: const Text('Sites allowed without HTTPS'),
            subtitle: Text('${state.insecureAllowed.length} sites'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _exceptions(
              context,
              title: 'Allowed without HTTPS',
              read: () => state.insecureAllowed,
              remove: state.removeInsecureException,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.track_changes_outlined),
            title: const Text('Sites with tracker blocking off'),
            subtitle: Text('${state.trackersOff.length} sites'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _exceptions(
              context,
              title: 'Tracker blocking off',
              read: () => state.trackersOff,
              remove: (site) => state.setTrackersAllowed(site, false),
            ),
          ),
          header('Your data'),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Clear browsing data'),
            subtitle: const Text('History, cookies and cached files'),
            onTap: () => _clearData(context),
          ),
          header('About'),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Guard Browser 1.0'),
            subtitle: Text('Pages are displayed by your phone\'s built-in '
                'browser engine (Android System WebView or Apple WebKit), '
                'which gets security updates through the Play Store or iOS '
                'updates. Keep those up to date. History and bookmarks stay '
                'on this phone.'),
          ),
        ],
      ),
    );
  }

  void _exceptions(
    BuildContext context, {
    required String title,
    required Set<String> Function() read,
    required Future<void> Function(String) remove,
  }) {
    final state = BrowserScope.of(context);
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => BrowserScope(
        state: state,
        child: Builder(builder: (context) {
          BrowserScope.of(context); // rebuild when the list changes
          final sites = read().toList()..sort();
          return Scaffold(
            appBar: AppBar(title: Text(title)),
            body: sites.isEmpty
                ? const Center(child: Text('No sites.'))
                : ListView(
                    children: [
                      for (final site in sites)
                        ListTile(
                          leading: SiteAvatar(url: 'https://$site/'),
                          title: Text(site),
                          trailing: IconButton(
                            tooltip: 'Remove',
                            icon: const Icon(Icons.close),
                            onPressed: () => remove(site),
                          ),
                        ),
                    ],
                  ),
          );
        }),
      ),
    ));
  }

  Future<void> _clearData(BuildContext context) async {
    final state = BrowserScope.of(context);
    var history = true, cookies = true, cache = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Clear browsing data'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('History'),
                value: history,
                onChanged: (v) => setState(() => history = v ?? false),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Cookies and site data'),
                subtitle: const Text('Signs you out of most sites'),
                value: cookies,
                onChanged: (v) => setState(() => cookies = v ?? false),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Cached images and files'),
                value: cache,
                onChanged: (v) => setState(() => cache = v ?? false),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Clear')),
          ],
        ),
      ),
    );
    if (ok ?? false) {
      await state.clearBrowsingData(
          history: history, cookies: cookies, cache: cache);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Browsing data cleared')));
      }
    }
  }
}
