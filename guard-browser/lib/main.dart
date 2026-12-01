import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core/store.dart';
import 'engine/content_blocker.dart';
import 'engine/webview_engine.dart';
import 'state/browser_state.dart';
import 'ui/browser_screen.dart';
import 'ui/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = BrowserState(
    store: await BrowserStore.open(),
    engineFactory: WebViewPageEngine.create,
    blocker: ContentBlocker(),
    launcher: _launchExternal,
    clearCookies: clearAllCookies,
  );
  await state.init();
  runApp(GuardBrowserApp(state: state));
}

/// Hands mailto:, tel:, app-store and similar links to other apps.
Future<bool> _launchExternal(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

class GuardBrowserApp extends StatelessWidget {
  const GuardBrowserApp({super.key, required this.state});

  final BrowserState state;

  static ThemeData theme(Brightness b) => ThemeData(
        colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF2E5AAC), brightness: b),
        cardTheme: const CardThemeData(elevation: 0),
      );

  @override
  Widget build(BuildContext context) {
    return BrowserScope(
      state: state,
      child: MaterialApp(
        title: 'Guard Browser',
        debugShowCheckedModeBanner: false,
        theme: theme(Brightness.light),
        darkTheme: theme(Brightness.dark),
        home: const BrowserScreen(),
      ),
    );
  }
}
