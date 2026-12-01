// Renders the browser's screens to PNG files in screenshots/.
// Run with: flutter test tool/screenshots_test.dart
// Web pages are drawn by a stand-in, because real web views can't run in
// tests.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guard_browser/engine/page_engine.dart';
import 'package:guard_browser/main.dart';
import 'package:material_ui/material_ui.dart';

import '../test/fakes.dart';

Future<void> loadFonts() async {
  final dir = '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}'
      '/bin/cache/artifacts/material_fonts';
  Future<ByteData> read(String f) async =>
      ByteData.sublistView(await File('$dir/$f').readAsBytes());
  final roboto = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold', 'Light']) {
    roboto.addFont(read('Roboto-$w.ttf'));
  }
  await roboto.load();
  await (FontLoader('MaterialIcons')..addFont(read('MaterialIcons-Regular.otf')))
      .load();
}

/// A stand-in web page.
Widget mockPage(Uri? url) {
  return Container(
    color: Colors.white,
    child: ListView(
      padding: EdgeInsets.zero,
      children: [
        Container(
          color: const Color(0xFF1F2A44),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Text(url?.host == 'neverssl.com' ? 'NeverSSL' : 'The Morning Ledger',
              style: const TextStyle(
                  color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
        ),
        Container(height: 180, color: const Color(0xFFCFD8DC),
            child: const Icon(Icons.landscape, size: 64, color: Colors.white)),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text('City council approves new bike lanes along the river',
              style: TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w700, color: Colors.black)),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'The plan adds 12 km of protected lanes and links the two main '
            'parks. Work is expected to start in the spring and finish before '
            'the end of next year, the council said on Tuesday.',
            style: TextStyle(fontSize: 16, height: 1.5, color: Color(0xFF37474F)),
          ),
        ),
        for (var i = 0; i < 4; i++)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Row(children: [
              Container(width: 96, height: 64, color: const Color(0xFFE0E0E0)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(height: 12, color: const Color(0xFFBDBDBD)),
                    const SizedBox(height: 8),
                    Container(height: 12, width: 140, color: const Color(0xFFE0E0E0)),
                  ],
                ),
              ),
            ]),
          ),
      ],
    ),
  );
}

void main() {
  final key = GlobalKey();
  final out = Directory('screenshots')..createSync();

  Future<void> shot(WidgetTester tester, String name) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('${out.path}/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  setUpAll(loadFonts);

  testWidgets('screens', (tester) async {
    tester.view.physicalSize = const Size(412 * 3, 892 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final h = await Harness.create(viewBuilder: mockPage);
    // Some history and bookmarks, as after a few days of use.
    for (final (url, title) in [
      ('https://www.wikipedia.org/', 'Wikipedia'),
      ('https://github.com/', 'GitHub'),
      ('https://www.bbc.com/news', 'BBC News'),
      ('https://weather.example.com/', 'Weather'),
    ]) {
      await h.tab.open(Uri.parse(url));
      await h.engine.finish(Uri.parse(url), title: title);
      await h.state.toggleBookmark(h.tab);
    }
    h.state.countBlocked(1243);
    h.tab.goHome();

    await tester.pumpWidget(RepaintBoundary(
        key: key, child: GuardBrowserApp(state: h.state)));
    await shot(tester, '1_new_tab');

    // A page with trackers blocked.
    await h.tab.open(Uri.parse('https://news.example.com/'));
    await h.engine.finish(Uri.parse('https://news.example.com/'),
        title: 'The Morning Ledger',
        scan: '["www.google-analytics.com","securepubads.g.doubleclick.net",'
            '"static.criteo.net","connect.facebook.net","cdn.taboola.com",'
            '"script.hotjar.com","news.example.com"]');
    await shot(tester, '2_page');

    await tester.tap(find.byTooltip('Connection is secure'));
    await shot(tester, '3_site_info');
    await tester.tapAt(const Offset(200, 60));
    await settle(tester);

    await tester.tap(find.byKey(const Key('address')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('address')), 'wiki');
    await shot(tester, '4_suggestions');
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(tester);

    await tester.tap(find.byTooltip('Menu'));
    await shot(tester, '5_menu');
    await tester.tapAt(const Offset(200, 60));
    await settle(tester);

    // A site without HTTPS.
    await h.tab.openInput('http://neverssl.com');
    h.engine.fail(Uri.parse('https://neverssl.com/'), PageLoadErrorKind.connect);
    await shot(tester, '6_https_unavailable');

    // A certificate problem.
    await h.tab.open(Uri.parse('https://bank.example/'));
    h.tab.onCertificateProblem(CertificateProblem(
      host: 'bank.example',
      description: 'The certificate is not trusted (self-signed).',
      proceed: () async {},
      cancel: () async {},
    ));
    await shot(tester, '7_certificate_warning');
    await tester.tap(find.text('Go back (safe)'));
    await settle(tester);

    h.state.newTab(open: Uri.parse('https://github.com/'));
    await h.engine.finish(Uri.parse('https://github.com/'), title: 'GitHub');
    await tester.tap(find.byTooltip('Tabs'));
    await shot(tester, '8_tabs');
    await tester.pageBack();
    await settle(tester);

    await tester.tap(find.byTooltip('Menu'));
    await settle(tester);
    await tester.tap(find.text('Settings'));
    await shot(tester, '9_settings');
  });
}
