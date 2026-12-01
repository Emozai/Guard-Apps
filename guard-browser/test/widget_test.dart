import 'package:flutter_test/flutter_test.dart';
import 'package:guard_browser/engine/page_engine.dart';
import 'package:guard_browser/main.dart';
import 'package:guard_browser/state/browser_state.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

Future<Harness> pumpBrowser(WidgetTester tester) async {
  final h = await Harness.create();
  await tester.pumpWidget(GuardBrowserApp(state: h.state));
  await tester.pump();
  return h;
}

/// Pumps frames for a second. (pumpAndSettle never returns while a page is
/// loading, because the progress bar keeps animating.)
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> typeAndGo(WidgetTester tester, String text) async {
  await tester.tap(find.byKey(const Key('address')));
  await tester.pump();
  await tester.enterText(find.byKey(const Key('address')), text);
  await tester.testTextInput.receiveAction(TextInputAction.go);
  await settle(tester);
}

void main() {
  testWidgets('new tab page', (tester) async {
    await pumpBrowser(tester);
    expect(find.text('Guard Browser'), findsOneWidget);
    expect(find.text('0 trackers blocked'), findsOneWidget);
    expect(find.text('Search DuckDuckGo'), findsOneWidget);
  });

  testWidgets('typing an address opens it and shows the lock', (tester) async {
    final h = await pumpBrowser(tester);
    await typeAndGo(tester, 'example.com');
    expect(h.engine.loads.single, Uri.parse('https://example.com/'));

    await h.engine.finish(Uri.parse('https://example.com/'), title: 'Example');
    await settle(tester);
    expect(find.text('PAGE https://example.com/'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'example.com'), findsOneWidget);
    expect(find.byTooltip('Connection is secure'), findsOneWidget);
  });

  testWidgets('suggestions come from history while typing', (tester) async {
    final h = await pumpBrowser(tester);
    await typeAndGo(tester, 'example.com');
    await h.engine.finish(Uri.parse('https://example.com/'), title: 'Example Domain');
    await settle(tester);

    await tester.tap(find.byKey(const Key('address')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('address')), 'exam');
    await tester.pump();
    expect(find.text('Example Domain'), findsOneWidget);
    expect(find.text('Search with DuckDuckGo'), findsOneWidget);
  });

  testWidgets('bookmark a page from the menu, see it on the new tab page',
      (tester) async {
    final h = await pumpBrowser(tester);
    await typeAndGo(tester, 'example.com');
    await h.engine.finish(Uri.parse('https://example.com/'), title: 'Example');
    await settle(tester);

    await tester.tap(find.byTooltip('Menu'));
    await settle(tester);
    await tester.tap(find.text('Bookmark this page'));
    await settle(tester);
    expect(h.state.bookmarks.single.title, 'Example');

    await tester.tap(find.byTooltip('Home'));
    await settle(tester);
    expect(find.text('Bookmarks'), findsOneWidget);
    expect(find.text('Example'), findsWidgets);
  });

  testWidgets('site without HTTPS: warning page, then continue', (tester) async {
    final h = await pumpBrowser(tester);
    await typeAndGo(tester, 'http://neverssl.com');
    h.engine.fail(Uri.parse('https://neverssl.com/'), PageLoadErrorKind.connect);
    await settle(tester);
    expect(find.text('Secure connection not available'), findsOneWidget);

    await tester.tap(find.text('Continue (not secure)'));
    await settle(tester);
    expect(h.engine.loads.last, Uri.parse('http://neverssl.com'));
    await h.engine.finish(Uri.parse('http://neverssl.com/'));
    await settle(tester);
    expect(find.byTooltip('Not secure'), findsOneWidget);
  });

  testWidgets('certificate warning dialog defaults to going back', (tester) async {
    final h = await pumpBrowser(tester);
    await typeAndGo(tester, 'bank.example');
    var cancelled = false;
    h.tab.onCertificateProblem(CertificateProblem(
      host: 'bank.example',
      description: 'The certificate is not trusted',
      proceed: () async {},
      cancel: () async => cancelled = true,
    ));
    await settle(tester);
    expect(find.text('Certificate not trusted'), findsOneWidget);
    await tester.tap(find.text('Go back (safe)'));
    await settle(tester);
    expect(cancelled, isTrue);
    expect(find.text('This connection isn\'t private'), findsOneWidget);
  });

  testWidgets('site info lists blocked trackers', (tester) async {
    final h = await pumpBrowser(tester);
    await typeAndGo(tester, 'news.example.com');
    await h.engine.finish(Uri.parse('https://news.example.com/'),
        scan: '["www.google-analytics.com","static.criteo.net"]');
    await settle(tester);

    await tester.tap(find.byTooltip('Connection is secure'));
    await settle(tester);
    expect(find.text('2 trackers blocked on this page'), findsOneWidget);
    expect(find.text('google-analytics.com'), findsOneWidget);
    expect(find.text('criteo.net'), findsOneWidget);
  });

  testWidgets('tabs page opens and closes tabs', (tester) async {
    final h = await pumpBrowser(tester);
    await tester.tap(find.byTooltip('Tabs'));
    await settle(tester);
    expect(find.text('Tabs (1)'), findsOneWidget);
    await tester.tap(find.text('New tab').last);
    await settle(tester);
    expect(h.state.tabs, hasLength(2));

    await tester.tap(find.byTooltip('Tabs'));
    await settle(tester);
    await tester.tap(find.byTooltip('Close tab').first);
    await settle(tester);
    expect(h.state.tabs, hasLength(1));
  });

  testWidgets('settings change the search engine and protections',
      (tester) async {
    final h = await pumpBrowser(tester);
    await tester.tap(find.byTooltip('Menu'));
    await settle(tester);
    await tester.tap(find.text('Settings'));
    await settle(tester);

    await tester.tap(find.text('Block trackers'));
    await settle(tester);
    expect(h.state.settings.blockTrackers, isFalse);

    await tester.scrollUntilVisible(find.text('Startpage'), 200);
    await tester.tap(find.text('Startpage'));
    await settle(tester);
    expect(h.state.settings.searchEngine.label, 'Startpage');
  });

  testWidgets('Android back button goes back in the page history',
      (tester) async {
    final h = await pumpBrowser(tester);
    await typeAndGo(tester, 'example.com');
    await h.engine.finish(Uri.parse('https://example.com/'));
    await h.engine.finish(Uri.parse('https://example.com/next'));
    await settle(tester);
    expect(h.tab.canGoBack, isTrue);

    final handled = await tester.binding.handlePopRoute();
    await settle(tester);
    expect(handled, isTrue);
    expect(h.tab.url, Uri.parse('https://example.com/'));
    expect(h.state.tabs.single.error, isNull);
    expect(h.tab, isA<BrowserTab>());
  });
}
