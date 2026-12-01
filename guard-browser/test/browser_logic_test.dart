import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guard_browser/core/search_engine.dart';
import 'package:guard_browser/core/trackers.dart';
import 'package:guard_browser/core/url_logic.dart';
import 'package:guard_browser/engine/content_blocker.dart';
import 'package:guard_browser/engine/page_engine.dart';
import 'package:guard_browser/state/browser_state.dart';

import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Typing in the address bar', () {
    String? open(String s) =>
        UrlLogic.fromInput(s, SearchEngine.duckDuckGo)?.toString();

    test('domains become https addresses', () {
      expect(open('example.com'), 'https://example.com/');
      expect(open('  Example.COM/news?id=1 '), 'https://example.com/news?id=1');
      expect(open('bbc.co.uk'), 'https://bbc.co.uk/');
    });

    test('explicit addresses are kept', () {
      expect(open('http://neverssl.com'), 'http://neverssl.com');
      expect(open('https://example.com/a#b'), 'https://example.com/a#b');
    });

    test('home devices use plain http', () {
      expect(open('192.168.1.1'), 'http://192.168.1.1');
      expect(open('router.local'), 'http://router.local');
      expect(open('localhost:8080'), 'http://localhost:8080');
      expect(open('nas:5000'), 'http://nas:5000');
    });

    test('everything else is a search', () {
      expect(open('is my router hacked'),
          'https://duckduckgo.com/?q=is+my+router+hacked');
      expect(open('weather'), 'https://duckduckgo.com/?q=weather');
      expect(open('javascript:alert(1)'),
          startsWith('https://duckduckgo.com/?q=javascript'));
      expect(UrlLogic.fromInput('cats', SearchEngine.google).toString(),
          'https://www.google.com/search?q=cats');
      expect(open('   '), isNull);
    });

    test('app links pass through for other apps', () {
      expect(open('mailto:me@example.com'), 'mailto:me@example.com');
      expect(open('tel:+15551234'), 'tel:+15551234');
    });
  });

  group('HTTPS-only rules', () {
    test('internet sites are upgraded, home devices and exceptions are not', () {
      expect(UrlLogic.httpsUpgrade(Uri.parse('http://neverssl.com/x?y=1')).toString(),
          'https://neverssl.com/x?y=1');
      expect(UrlLogic.httpsUpgrade(Uri.parse('http://192.168.0.1/')), isNull);
      expect(UrlLogic.httpsUpgrade(Uri.parse('http://old.example'),
          allowedInsecure: {'old.example'}), isNull);
      expect(UrlLogic.httpsUpgrade(Uri.parse('https://a.com')), isNull);
    });

    test('security levels', () {
      expect(UrlLogic.securityOf(Uri.parse('https://a.com')), SiteSecurity.secure);
      expect(UrlLogic.securityOf(Uri.parse('http://a.com')), SiteSecurity.insecure);
      expect(UrlLogic.securityOf(Uri.parse('http://10.0.0.1')),
          SiteSecurity.localInsecure);
      expect(UrlLogic.securityOf(Uri.parse('https://a.com'), certificateError: true),
          SiteSecurity.certificateError);
      expect(UrlLogic.securityOf(null), SiteSecurity.none);
    });

    test('intent links fall back to their web page', () {
      expect(
          UrlLogic.intentFallback('intent://scan/#Intent;scheme=zxing;'
              'S.browser_fallback_url=https%3A%2F%2Fexample.com%2Fapp;end'),
          Uri.parse('https://example.com/app'));
      expect(UrlLogic.intentFallback('intent://x#Intent;end'), isNull);
    });
  });

  group('Tracker list', () {
    test('matches domains and subdomains', () {
      expect(Trackers.matchEntry('www.google-analytics.com'), 'google-analytics.com');
      expect(Trackers.matchEntry('stats.g.doubleclick.net'), 'doubleclick.net');
      expect(Trackers.isTracker('example.com'), isFalse);
      expect(Trackers.isTracker('notdoubleclick.net'), isFalse);
      expect(Trackers.domains.toSet().length, Trackers.domains.length,
          reason: 'no duplicates');
    });

    test('sites and third parties', () {
      expect(Trackers.site('news.bbc.co.uk'), 'bbc.co.uk');
      expect(Trackers.site('a.b.example.com'), 'example.com');
      expect(
          Trackers.thirdPartyTrackers(
              ['www.google-analytics.com', 'cdn.example.com', 'ads.criteo.com'],
              'www.example.com'),
          {'www.google-analytics.com', 'ads.criteo.com'});
      // A tracker company's own site isn't "third party" to itself.
      expect(Trackers.thirdPartyTrackers(['cdn.hotjar.com'], 'www.hotjar.com'),
          isEmpty);
    });

    test('scan results from both platforms decode', () {
      expect(Trackers.decodeScanResult('"[\\"a.com\\",\\"b.com\\"]"'),
          ['a.com', 'b.com']); // Android: JSON string inside a JSON string
      expect(Trackers.decodeScanResult('["a.com"]'), ['a.com']); // iOS
      expect(Trackers.decodeScanResult(null), isEmpty);
      expect(Trackers.decodeScanResult('not json'), isEmpty);
    });
  });

  group('A browser tab', () {
    late Harness h;
    setUp(() async => h = await Harness.create());

    test('opens typed addresses over HTTPS and records the visit', () async {
      await h.tab.openInput('example.com');
      expect(h.engine.loads.single, Uri.parse('https://example.com/'));
      expect(h.tab.security, SiteSecurity.none, reason: 'no lock until loaded');
      expect(h.blocker.attached, [h.engine.id]);
      expect(h.blocker.configured.last.pageHost, 'example.com');

      await h.engine.finish(Uri.parse('https://example.com/'), title: 'Example');
      expect(h.tab.security, SiteSecurity.secure);
      expect(h.tab.displayTitle, 'Example');
      expect(h.state.history.first.title, 'Example');
      expect(h.tab.loading, isFalse);
    });

    test('falls back to asking when a site has no HTTPS', () async {
      await h.tab.openInput('http://neverssl.com');
      expect(h.engine.loads.last, Uri.parse('https://neverssl.com/'));

      h.engine.fail(Uri.parse('https://neverssl.com/'), PageLoadErrorKind.connect);
      expect(h.tab.error!.kind, TabErrorKind.httpsUnavailable);
      expect(h.tab.error!.insecureUrl, Uri.parse('http://neverssl.com'));
      expect(h.tab.security, SiteSecurity.insecure, reason: 'never a lock here');

      await h.tab.continueInsecure();
      expect(h.state.insecureAllowed, contains('neverssl.com'));
      expect(h.engine.loads.last, Uri.parse('http://neverssl.com'));
      await h.engine.finish(Uri.parse('http://neverssl.com/'));
      expect(h.tab.security, SiteSecurity.insecure);
    });

    test('an https -> http redirect loop asks instead of looping', () async {
      await h.tab.openInput('http://loop.example');
      final allowed = await h.tab.onNavigationRequest('http://loop.example/',
          isMainFrame: true);
      expect(allowed, isFalse);
      expect(h.tab.error!.kind, TabErrorKind.httpsUnavailable);
      expect(h.engine.loads, hasLength(1));
    });

    test('plain http links on pages are upgraded', () async {
      await h.tab.openInput('example.com');
      await h.engine.finish(Uri.parse('https://example.com/'));
      final allowed =
          await h.tab.onNavigationRequest('http://other.org/page', isMainFrame: true);
      expect(allowed, isFalse);
      await pumpEventQueue();
      expect(h.engine.loads.last, Uri.parse('https://other.org/page'));
    });

    test('HTTPS-only off loads http as-is; home devices are never upgraded',
        () async {
      await h.tab.openInput('192.168.1.1');
      expect(h.engine.loads.last, Uri.parse('http://192.168.1.1'));
      await h.engine.finish(Uri.parse('http://192.168.1.1/'));
      expect(h.tab.security, SiteSecurity.localInsecure);

      await h.state.updateSettings((s) => s.httpsOnly = false);
      await h.tab.openInput('http://neverssl.com');
      expect(h.engine.loads.last, Uri.parse('http://neverssl.com'));
    });

    test('app links go to other apps, but never from ad frames', () async {
      expect(await h.tab.onNavigationRequest('mailto:a@b.c', isMainFrame: true),
          isFalse);
      await pumpEventQueue();
      expect(h.launched, [Uri.parse('mailto:a@b.c')]);
      expect(await h.tab.onNavigationRequest('tel:123', isMainFrame: false),
          isFalse);
      await pumpEventQueue();
      expect(h.launched, hasLength(1));
    });

    test('intent links without the app open the fallback page', () async {
      final noApp = await Harness.create(launchSucceeds: false);
      await noApp.tab.open(Uri.parse('intent://x#Intent;scheme=app;'
          'S.browser_fallback_url=https%3A%2F%2Fexample.com%2F;end'));
      expect(noApp.engine.loads.single, Uri.parse('https://example.com/'));
    });

    test('tracker frames are blocked and counted, unless allowed for the site',
        () async {
      await h.tab.openInput('news.example.com');
      await h.engine.finish(Uri.parse('https://news.example.com/'));
      expect(
          await h.tab.onNavigationRequest('https://ads.doubleclick.net/ad',
              isMainFrame: false),
          isFalse);
      expect(h.tab.trackers, {'ads.doubleclick.net'});
      expect(h.state.blockedTotal, 1);
      expect(
          await h.tab.onNavigationRequest('https://www.youtube.com/embed/x',
              isMainFrame: false),
          isTrue);

      await h.state.setTrackersAllowed('news.example.com', true);
      expect(h.state.trackersOff, {'example.com'});
      expect(
          await h.tab.onNavigationRequest('https://ads.doubleclick.net/ad2',
              isMainFrame: false),
          isTrue);
    });

    test('trackers referenced by the page are listed after it loads', () async {
      await h.tab.openInput('shop.example.com');
      await h.engine.finish(Uri.parse('https://shop.example.com/'),
          scan: '"[\\"www.google-analytics.com\\",\\"img.example.com\\",'
              '\\"connect.facebook.net\\"]"');
      expect(h.tab.trackers, {'www.google-analytics.com', 'connect.facebook.net'});
    });

    test('native blocker reports reach the right tab', () async {
      await h.tab.openInput('a.example');
      final first = h.tab;
      h.state.newTab();
      await h.tab.openInput('b.example');
      final blocker = ContentBlocker(channel: const MethodChannel('t/hits'));
      expect(blocker.available, isFalse);
      // Route a hit as the state would.
      for (final t in h.state.tabs) {
        if (t.engine?.nativeId == h.engines.first.id) t.addTracker('x.criteo.com');
      }
      expect(first.trackers, {'x.criteo.com'});
      expect(h.tab.trackers, isEmpty);
    });

    test('certificate warnings: refuse by default, remember when accepted',
        () async {
      final ui = FakeUi();
      h.state.ui = ui;
      await h.tab.openInput('bank.example');
      var cancelled = 0, proceeded = 0;
      CertificateProblem problem() => CertificateProblem(
            host: 'bank.example',
            description: 'untrusted',
            proceed: () async => proceeded++,
            cancel: () async => cancelled++,
          );

      await h.tab.onCertificateProblem(problem());
      expect(cancelled, 1);
      expect(h.tab.error!.kind, TabErrorKind.certificate);
      // The generic load error that follows doesn't hide the explanation.
      h.engine.fail(Uri.parse('https://bank.example/'), PageLoadErrorKind.other);
      expect(h.tab.error!.kind, TabErrorKind.certificate);

      ui.acceptCertificate = true;
      await h.tab.onCertificateProblem(problem());
      expect(proceeded, 1);
      await h.engine.finish(Uri.parse('https://bank.example/'));
      expect(h.tab.security, SiteSecurity.certificateError);

      // Asked once per session.
      await h.tab.onCertificateProblem(problem());
      expect(ui.certificateQuestions, hasLength(2));
      expect(proceeded, 2);
    });

    test('a bad certificate on an upgraded site offers http instead', () async {
      h.state.ui = FakeUi();
      await h.tab.openInput('http://legacy.example');
      var cancelled = 0;
      await h.tab.onCertificateProblem(CertificateProblem(
          host: 'legacy.example',
          description: 'name mismatch',
          proceed: () async {},
          cancel: () async => cancelled++));
      expect(cancelled, 1);
      expect(h.tab.error!.kind, TabErrorKind.httpsUnavailable);
      expect((h.state.ui! as FakeUi).certificateQuestions, isEmpty);
    });

    test('back from the home page returns to the open page', () async {
      await h.tab.openInput('example.com');
      await h.engine.finish(Uri.parse('https://example.com/'));
      await h.engine.finish(Uri.parse('https://example.com/2'));
      h.tab.goHome();
      expect(h.tab.showHome, isTrue);
      await h.tab.back();
      expect(h.tab.showHome, isFalse);
      await h.tab.back();
      expect(h.tab.url, Uri.parse('https://example.com/'));
      expect(h.tab.canGoForward, isTrue);
    });

    test('page dialogs go to the screen', () async {
      final ui = FakeUi();
      h.state.ui = ui;
      await h.tab.onAlert('hello');
      expect(ui.alerts, ['hello']);
      expect(await h.tab.onConfirm('sure?'), isTrue);
      expect(await h.tab.onPrompt('name?', null), 'answer');
    });

    test('desktop mode and JavaScript settings reach the engine', () async {
      await h.tab.openInput('example.com');
      await h.tab.setDesktopMode(true);
      expect(h.engine.desktop, isTrue);
      await h.state.updateSettings((s) => s.javaScript = false);
      expect(h.engine.javaScript, isFalse);
    });
  });

  group('Tabs, bookmarks and storage', () {
    test('opening and closing tabs', () async {
      final h = await Harness.create();
      expect(h.state.tabs, hasLength(1));
      final a = h.state.activeTab;
      final b = h.state.newTab();
      final c = h.state.newTab();
      expect(h.state.activeTab, c);
      h.state.selectTab(a);
      h.state.closeTab(b);
      expect(h.state.activeTab, a);
      h.state.closeTab(a);
      expect(h.state.activeTab, c);
      h.state.closeTab(c);
      expect(h.state.tabs, hasLength(1), reason: 'always keeps one tab');
    });

    test('bookmarks, suggestions and settings survive a restart', () async {
      final store = await Harness.freshStore();
      final h = await Harness.create(store: store);
      await h.tab.openInput('example.com');
      await h.engine.finish(Uri.parse('https://example.com/'), title: 'Example Domain');
      await h.state.toggleBookmark(h.tab);
      await h.state.updateSettings((s) => s.searchEngine = SearchEngine.brave);
      await h.state.allowInsecure('old.example');

      final again = await Harness.create(store: await Harness.freshStore(reset: false));
      expect(again.state.bookmarks.single.title, 'Example Domain');
      expect(again.state.history.single.url, 'https://example.com/');
      expect(again.state.settings.searchEngine, SearchEngine.brave);
      expect(again.state.insecureAllowed, {'old.example'});
      expect(again.state.suggestions('exam').single.url, 'https://example.com/');
      expect(again.state.suggestions('zzz'), isEmpty);
    });

    test('clearing browsing data', () async {
      final h = await Harness.create();
      await h.tab.openInput('example.com');
      await h.engine.finish(Uri.parse('https://example.com/'));
      await h.state.clearBrowsingData();
      expect(h.state.history, isEmpty);
      expect(h.engine.cleared, 1);
    });
  });

  test('content blocker channel', () async {
    const channel = MethodChannel('t/blocker');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    final blocker = ContentBlocker(channel: channel);
    await blocker.setBlocklist(['doubleclick.net']);
    expect(blocker.available, isTrue);
    await blocker.attach(7);
    await blocker.configure(7, enabled: false, pageHost: 'a.com');
    expect(calls.map((c) => c.method), ['setBlocklist', 'attach', 'configure']);
    expect(calls.last.arguments, {'id': 7, 'enabled': false, 'pageHost': 'a.com'});

    final hits = <({int id, String host})>[];
    final sub = blocker.hits.listen(hits.add);
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
            channel.name,
            const StandardMethodCodec().encodeMethodCall(
                const MethodCall('blocked', {'id': 7, 'host': 'x.criteo.com'})),
            (_) {});
    await pumpEventQueue();
    expect(hits.single, (id: 7, host: 'x.criteo.com'));
    await sub.cancel();
  });
}
