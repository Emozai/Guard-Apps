import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/url_logic.dart';
import '../state/browser_state.dart';
import 'common.dart';
import 'home_page.dart';
import 'library_page.dart';
import 'settings_page.dart';
import 'site_info_sheet.dart';
import 'tabs_page.dart';

class BrowserScreen extends StatefulWidget {
  const BrowserScreen({super.key});

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> implements BrowserUi {
  final _address = TextEditingController();
  final _addressFocus = FocusNode();
  bool _editing = false;
  BrowserState? _state;

  @override
  void initState() {
    super.initState();
    _addressFocus.addListener(_onFocusChange);
    _address.addListener(() {
      if (_editing) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = BrowserScope.of(context);
    if (!identical(state, _state)) {
      _state = state;
      state.ui = this;
    }
  }

  @override
  void dispose() {
    if (_state?.ui == this) _state!.ui = null;
    _address.dispose();
    _addressFocus.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    final tab = _state!.activeTab;
    setState(() => _editing = _addressFocus.hasFocus);
    if (_editing) {
      _address.text = tab.showHome || tab.url == null ? '' : tab.url.toString();
      _address.selection =
          TextSelection(baseOffset: 0, extentOffset: _address.text.length);
    }
  }

  void focusAddress() => _addressFocus.requestFocus();

  void _submit(String text) {
    _addressFocus.unfocus();
    if (text.trim().isEmpty) return;
    _state!.activeTab.openInput(text);
  }

  void _openUrl(Uri uri) {
    _addressFocus.unfocus();
    _state!.activeTab.open(uri);
  }

  String _idleText(BrowserTab tab) =>
      tab.showHome || tab.url == null ? '' : UrlLogic.displayHost(tab.url!);

  // ---- BrowserUi ---------------------------------------------------------

  @override
  Future<bool> confirmCertificate(String host, String description,
      {required bool isLocal}) async {
    if (!mounted) return false;
    final danger = SecurityStyle.of(context, SiteSecurity.certificateError);
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.gpp_bad, color: danger.color, size: 36),
        title: const Text('Certificate not trusted'),
        content: Text(isLocal
            ? '$host is a device on your own network. Routers, printers and '
                'storage boxes usually use self-signed certificates, so this '
                'warning is expected if it\'s your own device.\n\n'
                'Details: $description'
            : 'The security certificate for $host couldn\'t be verified. '
                'Someone may be pretending to be this site or intercepting '
                'your connection, for example through a tampered router. '
                'Real banks, shops and email providers never show this.\n\n'
                'Details: $description'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: danger.color),
            child: const Text('Continue anyway'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Go back (safe)'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Future<void> alert(String host, String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(host.isEmpty ? 'This page says' : '$host says'),
        content: Text(message),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  @override
  Future<bool> confirm(String host, String message) async {
    if (!mounted) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(host.isEmpty ? 'This page asks' : '$host asks'),
        content: Text(message),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('OK')),
        ],
      ),
    );
    return ok ?? false;
  }

  @override
  Future<String?> prompt(String host, String message, String? defaultText) async {
    if (!mounted) return null;
    final controller = TextEditingController(text: defaultText ?? '');
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(host.isEmpty ? 'This page asks' : '$host asks'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            const SizedBox(height: 12),
            TextField(controller: controller, autofocus: true),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: const Text('OK')),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  // ---- layout ----------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final state = BrowserScope.of(context);
    final tab = state.activeTab;
    if (!_editing && _address.text != _idleText(tab)) {
      _address.text = _idleText(tab);
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_editing) {
          _addressFocus.unfocus();
        } else if ((tab.showHome && tab.url != null) || tab.canGoBack) {
          await tab.back();
        } else {
          await SystemNavigator.pop();
        }
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _addressBar(tab),
              SizedBox(
                height: 2,
                child: tab.loading && !tab.showHome
                    ? LinearProgressIndicator(
                        value: tab.progress <= 5 ? null : tab.progress / 100)
                    : null,
              ),
              Expanded(child: _content(state, tab)),
            ],
          ),
        ),
        bottomNavigationBar: _editing ? null : _bottomBar(state, tab),
      ),
    );
  }

  Widget _addressBar(BrowserTab tab) {
    final scheme = Theme.of(context).colorScheme;
    final security = SecurityStyle.of(context, tab.security);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          children: [
            if (_editing || tab.security == SiteSecurity.none)
              Padding(
                padding: const EdgeInsets.only(left: 16, right: 8),
                child: Icon(Icons.search, color: scheme.onSurfaceVariant),
              )
            else
              IconButton(
                tooltip: security.label,
                icon: Icon(security.icon, color: security.color, size: 20),
                onPressed: () => showSiteInfo(context, tab),
              ),
            Expanded(
              child: TextField(
                key: const Key('address'),
                controller: _address,
                focusNode: _addressFocus,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.go,
                autocorrect: false,
                enableSuggestions: false,
                style: Theme.of(context).textTheme.bodyLarge,
                decoration: InputDecoration.collapsed(
                  hintText:
                      'Search ${BrowserScope.of(context).searchEngine.label} or type address',
                ),
                onSubmitted: _submit,
              ),
            ),
            if (_editing && _address.text.isNotEmpty)
              IconButton(
                tooltip: 'Clear',
                icon: const Icon(Icons.cancel, size: 20),
                onPressed: _address.clear,
              ),
            if (!_editing && !tab.showHome && tab.url != null)
              IconButton(
                tooltip: 'Reload',
                icon: const Icon(Icons.refresh),
                onPressed: tab.reload,
              ),
          ],
        ),
      ),
    );
  }

  Widget _content(BrowserState state, BrowserTab tab) {
    final Widget page;
    final view = tab.view;
    if (tab.showHome) {
      page = HomePage(onOpen: _openUrl, onSearchTap: focusAddress);
    } else if (view == null) {
      page = ColoredBox(color: Theme.of(context).colorScheme.surface);
    } else {
      page = KeyedSubtree(key: ValueKey('tab-${tab.id}'), child: view);
    }
    final error = tab.error;
    return Stack(
      children: [
        Positioned.fill(child: page),
        if (!tab.showHome && error != null)
          Positioned.fill(child: _ErrorView(tab: tab, error: error)),
        if (_editing)
          Positioned.fill(
            child: _Suggestions(
              query: _address.text,
              onOpen: _openUrl,
              onSubmit: _submit,
            ),
          ),
      ],
    );
  }

  Widget _bottomBar(BrowserState state, BrowserTab tab) {
    final canBack = tab.canGoBack || (tab.showHome && tab.url != null);
    return BottomAppBar(
      height: 64,
      padding: EdgeInsets.zero,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: canBack ? tab.back : null,
          ),
          IconButton(
            tooltip: 'Forward',
            icon: const Icon(Icons.arrow_forward),
            onPressed: tab.canGoForward && !tab.showHome ? tab.forward : null,
          ),
          IconButton(
            tooltip: 'Home',
            icon: Icon(tab.showHome ? Icons.home : Icons.home_outlined),
            onPressed: tab.goHome,
          ),
          IconButton(
            tooltip: 'Tabs',
            icon: _TabCount(state.tabs.length),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => BrowserScope(state: state, child: const TabsPage()))),
          ),
          IconButton(
            tooltip: 'Menu',
            icon: const Icon(Icons.more_vert),
            onPressed: () => _showMenu(state, tab),
          ),
        ],
      ),
    );
  }

  Future<void> _showMenu(BrowserState state, BrowserTab tab) async {
    final onPage = !tab.showHome && tab.url != null;
    final bookmarked = state.isBookmarked(tab.url);
    void push(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => BrowserScope(state: state, child: page)));

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        void close() => Navigator.pop(ctx);
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.add),
                  title: const Text('New tab'),
                  onTap: () {
                    close();
                    state.newTab();
                  },
                ),
                ListTile(
                  enabled: onPage,
                  leading: Icon(bookmarked ? Icons.star : Icons.star_border),
                  title: Text(bookmarked ? 'Remove bookmark' : 'Bookmark this page'),
                  onTap: () {
                    close();
                    state.toggleBookmark(tab);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.bookmarks_outlined),
                  title: const Text('Bookmarks'),
                  onTap: () {
                    close();
                    push(const LibraryPage(initialTab: 0));
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.history),
                  title: const Text('History'),
                  onTap: () {
                    close();
                    push(const LibraryPage(initialTab: 1));
                  },
                ),
                ListTile(
                  enabled: onPage,
                  leading: const Icon(Icons.shield_outlined),
                  title: const Text('Site security and trackers'),
                  onTap: () {
                    close();
                    showSiteInfo(context, tab);
                  },
                ),
                ListTile(
                  enabled: onPage,
                  leading: const Icon(Icons.link),
                  title: const Text('Copy link'),
                  onTap: () {
                    close();
                    Clipboard.setData(ClipboardData(text: tab.url.toString()));
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Link copied')));
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.desktop_windows_outlined),
                  title: const Text('Desktop site'),
                  value: tab.desktopMode,
                  onChanged: (v) {
                    close();
                    tab.setDesktopMode(v);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.settings_outlined),
                  title: const Text('Settings'),
                  onTap: () {
                    close();
                    push(const SettingsPage());
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TabCount extends StatelessWidget {
  const _TabCount(this.count);

  final int count;

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurfaceVariant;
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: color, width: 2),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(count > 99 ? '∞' : '$count',
          style: TextStyle(
              color: color, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}

class _Suggestions extends StatelessWidget {
  const _Suggestions(
      {required this.query, required this.onOpen, required this.onSubmit});

  final String query;
  final void Function(Uri) onOpen;
  final void Function(String) onSubmit;

  @override
  Widget build(BuildContext context) {
    final state = BrowserScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final trimmed = query.trim();
    final target = UrlLogic.fromInput(trimmed, state.searchEngine);
    final isSearch = target != null &&
        target.toString().startsWith(
            state.searchEngine.template.split('%s').first);
    final matches = state.suggestions(trimmed);

    return Material(
      color: scheme.surface,
      child: ListView(
        padding: const EdgeInsets.only(top: 4),
        children: [
          if (target != null)
            ListTile(
              leading: Icon(isSearch ? Icons.search : Icons.public),
              title: Text(isSearch ? trimmed : shortUrl(target.toString()),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(isSearch
                  ? 'Search with ${state.searchEngine.label}'
                  : 'Go to site'),
              onTap: () => onSubmit(trimmed),
            ),
          for (final e in matches)
            ListTile(
              leading: Icon(
                  state.isBookmarked(Uri.tryParse(e.url))
                      ? Icons.star_outline
                      : Icons.history,
                  color: scheme.onSurfaceVariant),
              title: Text(e.title.isEmpty ? shortUrl(e.url) : e.title,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(shortUrl(e.url),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => onOpen(e.uri),
            ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.tab, required this.error});

  final BrowserTab tab;
  final TabError error;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final danger = SecurityStyle.of(context, SiteSecurity.insecure).color;
    final amber = SecurityStyle.of(context, SiteSecurity.localInsecure).color;

    final (IconData icon, Color color, String title, String body) =
        switch (error.kind) {
      TabErrorKind.network => (
          Icons.cloud_off,
          scheme.onSurfaceVariant,
          'Can\'t open this page',
          error.message,
        ),
      TabErrorKind.httpsUnavailable => (
          Icons.lock_open,
          amber,
          'Secure connection not available',
          '${error.host} doesn\'t support HTTPS, the encrypted connection that '
              'stops others from seeing or changing what you send.\n\n'
              'If you continue, anyone on your network could read what you '
              'type. Don\'t enter passwords or card details on this site.',
        ),
      TabErrorKind.certificate => (
          Icons.gpp_bad,
          danger,
          'This connection isn\'t private',
          'The security certificate for ${error.host} isn\'t trusted. Someone '
              'could be pretending to be this site, for example through a '
              'tampered router or public Wi-Fi.\n\n${error.message}',
        ),
    };

    return Material(
      color: scheme.surface,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 48, 28, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 56, color: color),
            const SizedBox(height: 20),
            Text(title, style: text.headlineSmall),
            const SizedBox(height: 8),
            Text(error.host,
                style: text.titleSmall?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            Text(body, style: text.bodyLarge),
            const SizedBox(height: 28),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                if (error.kind == TabErrorKind.network)
                  FilledButton.icon(
                    onPressed: tab.reload,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Try again'),
                  )
                else
                  FilledButton(
                    onPressed: tab.canGoBack ? tab.back : tab.goHome,
                    child: const Text('Go back'),
                  ),
                if (error.kind == TabErrorKind.httpsUnavailable)
                  OutlinedButton(
                    onPressed: tab.continueInsecure,
                    style: OutlinedButton.styleFrom(foregroundColor: danger),
                    child: const Text('Continue (not secure)'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
