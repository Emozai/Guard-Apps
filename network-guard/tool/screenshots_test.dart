// Renders the app's screens to PNG files in screenshots/.
// Run with: flutter test tool/screenshots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_network_guard/main.dart';
import 'package:home_network_guard/models/device.dart';
import 'package:home_network_guard/models/finding.dart';
import 'package:home_network_guard/models/scan_report.dart';
import 'package:home_network_guard/state/app_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../test/fixtures.dart';
import '../test/widget_test.dart' show FakeNetworkInfo;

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
  await (FontLoader('MaterialIcons')
        ..addFont(read('MaterialIcons-Regular.otf')))
      .load();
}

ScanReport demoReport() => sampleReport(
      routerPorts: [23, 53, 80, 443, 7547],
      upnp: true,
      mappings: const [
        PortMapping(
            protocol: 'TCP',
            externalPort: 3389,
            internalClient: '192.168.1.15',
            internalPort: 3389,
            description: 'RDP'),
        PortMapping(
            protocol: 'UDP',
            externalPort: 3074,
            internalClient: '192.168.1.31',
            internalPort: 3074,
            description: 'Xbox'),
      ],
      extraDevices: [
        NetworkDevice(
            ip: '192.168.1.12',
            names: {NameSource.mdns: 'Johns-iPhone.local'},
            openPorts: [62078],
            type: DeviceType.phone),
        NetworkDevice(
            ip: '192.168.1.20',
            names: {NameSource.dns: 'HP-OfficeJet-Pro.lan'},
            openPorts: [80, 443, 631, 9100],
            type: DeviceType.printer),
        NetworkDevice(
            ip: '192.168.1.31',
            names: {NameSource.dns: 'XboxOne.lan'},
            type: DeviceType.console),
        NetworkDevice(
            ip: '192.168.1.66',
            openPorts: [5555, 8080],
            type: DeviceType.tv),
      ],
      dns: const [
        CheckResult(
            id: 'dns-cloudflare',
            title: 'DNS gives genuine answers (Cloudflare test)',
            status: CheckStatus.pass,
            detail: 'one.one.one.one → 1.1.1.1, 1.0.0.1, which is correct.'),
        CheckResult(
            id: 'dns-google',
            title: 'DNS gives genuine answers (Google test)',
            status: CheckStatus.pass,
            detail: 'dns.google → 8.8.8.8, 8.8.4.4, which is correct.'),
        CheckResult(
            id: 'dns-nxdomain',
            title: 'Made-up web addresses are not redirected',
            status: CheckStatus.pass,
            detail: 'A non-existent address correctly failed to resolve.'),
        CheckResult(
            id: 'dns-resolver',
            title: 'Who answers your DNS lookups',
            status: CheckStatus.info,
            detail: 'Your lookups are answered by 75.75.77.98 '
                '(cdns01.comcast.net).'),
      ],
      https: const [
        CheckResult(
            id: 'https-www.google.com',
            title: 'Secure connection to Google',
            status: CheckStatus.pass,
            detail: 'Certificate is genuine (issued by Google Trust Services).'),
        CheckResult(
            id: 'https-www.paypal.com',
            title: 'Secure connection to PayPal',
            status: CheckStatus.pass,
            detail: 'Certificate is genuine (issued by DigiCert Inc).'),
      ],
    );

Future<AppState> stateWith(ScanReport? r, {bool reviewed = false}) async {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();
  final storage = await Storage.open();
  if (r != null) await storage.saveReports(r, r);
  final state = AppState(storage: storage, networkInfo: FakeNetworkInfo())
    ..load();
  await state.refreshNetwork();
  if (reviewed && r != null) {
    final keep = r.otherDevices.where((d) => d.ip != '192.168.1.66');
    await state.trustAll(keep);
    final tv = r.devices.firstWhere((d) => d.ip == '192.168.1.10');
    await state.rename(tv, 'Living room TV');
  }
  return state;
}

void main() {
  final key = GlobalKey();
  final outDir = Directory('screenshots')..createSync();

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('${outDir.path}/$name.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  Future<void> pump(WidgetTester tester, AppState state,
      {bool dark = false}) async {
    tester.view.physicalSize = const Size(412 * 3, 892 * 3);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.platformBrightnessTestValue =
        dark ? Brightness.dark : Brightness.light;
    await tester.pumpWidget(
        RepaintBoundary(key: key, child: NetworkGuardApp(state: state)));
  }

  setUpAll(loadFonts);

  testWidgets('screens', (tester) async {
    await pump(tester, await stateWith(null));
    await shot(tester, '1_welcome');

    final state = await stateWith(demoReport(), reviewed: true);
    await pump(tester, state);
    await shot(tester, '2_overview_threats');

    await tester.tap(find.text('Devices'));
    await shot(tester, '3_devices');

    await tester.tap(find.text('Unnamed device'));
    await shot(tester, '4_device_detail');
    await tester.tapAt(const Offset(200, 40));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Router'));
    await shot(tester, '5_router');

    await tester.tap(find.text('Guide'));
    await shot(tester, '6_guide');

    final clean = sampleReport();
    final calm = await stateWith(clean);
    await calm.trustAll(clean.otherDevices);
    await pump(tester, calm, dark: true);
    await tester.tap(find.text('Overview'));
    await shot(tester, '7_overview_clean_dark');

    addTearDown(tester.view.reset);
  });
}
