import 'package:flutter_test/flutter_test.dart';
import 'package:home_network_guard/main.dart';
import 'package:home_network_guard/models/device.dart';
import 'package:home_network_guard/models/scan_report.dart';
import 'package:home_network_guard/services/network_info_service.dart';
import 'package:home_network_guard/state/app_state.dart';
import 'package:home_network_guard/ui/router_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'fixtures.dart';

class FakeNetworkInfo extends NetworkInfoService {
  @override
  Future<LocalNetwork?> read() async => const LocalNetwork(
      ip: '192.168.1.23', gateway: '192.168.1.1', mask: '255.255.255.0');
}

Future<AppState> makeState({ScanReport? report}) async {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();
  final storage = await Storage.open();
  if (report != null) await storage.saveReports(report, null);
  final state = AppState(storage: storage, networkInfo: FakeNetworkInfo())
    ..load();
  await state.refreshNetwork();
  return state;
}

void main() {
  testWidgets('first launch shows the intro and scan button', (tester) async {
    final state = await makeState();
    await tester.pumpWidget(NetworkGuardApp(state: state));
    expect(find.text('Not scanned yet'), findsOneWidget);
    expect(find.text('Scan my network'), findsOneWidget);
    expect(find.text('What the scan does'), findsOneWidget);
    expect(find.text('This phone 192.168.1.23'), findsOneWidget);
  });

  testWidgets('results, devices, router and guide tabs render',
      (tester) async {
    final report = sampleReport(
      routerPorts: [23, 53, 80],
      upnp: true,
      mappings: const [
        PortMapping(
            protocol: 'TCP',
            externalPort: 3389,
            internalClient: '192.168.1.15',
            internalPort: 3389,
            description: 'RDP'),
      ],
      extraDevices: [NetworkDevice(ip: '192.168.1.66', openPorts: [5555])],
    );
    final state = await makeState(report: report);
    await tester.pumpWidget(NetworkGuardApp(state: state));

    expect(find.text('Possible threat found'), findsOneWidget);
    expect(find.textContaining('Router has Telnet remote login open'),
        findsOneWidget);

    // Devices tab: first scan, nothing trusted yet.
    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();
    expect(find.text('Devices (5)'), findsOneWidget);
    expect(find.text('Living-Room-TV'), findsOneWidget);

    // Trust the TV from its detail sheet.
    await tester.tap(find.text('Living-Room-TV'));
    await tester.pumpAndSettle();
    expect(find.text('I recognize this device'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(state.known.values.single.trusted, isTrue);
    await tester.tapAt(const Offset(10, 10)); // close the sheet
    await tester.pumpAndSettle();

    // Once something is trusted, the remaining strangers become warnings.
    expect(
        state.findings.where((f) => f.id.startsWith('device-unknown')).length,
        2);

    await tester.tap(find.text('Router'));
    await tester.pumpAndSettle();
    expect(find.text('NETGEAR R7000'), findsOneWidget);
    await tester.scrollUntilVisible(
        find.textContaining('Internet port 3389/TCP'), 200,
        scrollable: find
            .descendant(
                of: find.byType(RouterPage), matching: find.byType(Scrollable))
            .first);
    expect(find.textContaining('Internet port 3389/TCP'), findsOneWidget);

    await tester.tap(find.text('Guide'));
    await tester.pumpAndSettle();
    expect(find.text('Lock down your router'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(state.checklist['admin-password'], isTrue);
  });
}
