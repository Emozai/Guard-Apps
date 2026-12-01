import 'package:material_ui/material_ui.dart';

import 'state/app_state.dart';
import 'ui/common.dart';
import 'ui/devices_page.dart';
import 'ui/guide_page.dart';
import 'ui/overview_page.dart';
import 'ui/router_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState(storage: await Storage.open())..load();
  runApp(NetworkGuardApp(state: state));
  state.refreshNetwork();
}

class NetworkGuardApp extends StatelessWidget {
  const NetworkGuardApp({super.key, required this.state});

  final AppState state;

  static ThemeData _theme(Brightness brightness) => ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00696B),
          brightness: brightness,
        ),
        cardTheme: const CardThemeData(elevation: 0),
      );

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: MaterialApp(
        title: 'Network Guard',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: const HomeShell(),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _pages = [
    OverviewPage(),
    DevicesPage(),
    RouterPage(),
    GuidePage(),
  ];

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final unknown = state.untrustedCount;
    return Scaffold(
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.shield_outlined),
            selectedIcon: Icon(Icons.shield),
            label: 'Overview',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: unknown > 0,
              label: Text('$unknown'),
              child: const Icon(Icons.devices_other_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: unknown > 0,
              label: Text('$unknown'),
              child: const Icon(Icons.devices_other),
            ),
            label: 'Devices',
          ),
          const NavigationDestination(
            icon: Icon(Icons.router_outlined),
            selectedIcon: Icon(Icons.router),
            label: 'Router',
          ),
          const NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: 'Guide',
          ),
        ],
      ),
    );
  }
}
