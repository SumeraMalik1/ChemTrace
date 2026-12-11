import 'dart:ui' show AppExitResponse;
import 'package:material_ui/material_ui.dart';

import 'core/app_state.dart';
import 'core/db.dart';
import 'ui/mobile/mobile_shell.dart';
import 'ui/mobile/onboarding.dart';
import 'ui/edition.dart';
import 'ui/scope.dart';
import 'ui/setup/setup.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

/// The everyday ChemTrace app: no lab setup and no IT console in it.
Future<void> main() => runChemTrace();

Future<void> runChemTrace() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await AppDb.open();
  final app = AppState(db);
  runApp(ChemTraceApp(app: app));
  // Wipe the temporary copies of opened files when ChemTrace closes.
  AppLifecycleListener(
    onExitRequested: () async {
      await app.wipeOpenCopies();
      return AppExitResponse.exit;
    },
    onDetach: app.wipeOpenCopies,
  );
  await app.boot();
}

class ChemTraceApp extends StatelessWidget {
  const ChemTraceApp({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: app,
      child: MaterialApp(title: appTitle, debugShowCheckedModeBanner: false, theme: buildTheme(), scaffoldMessengerKey: app.messenger, home: const _Root()),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (!app.introSeen && app.phase != Phase.loading) return const Onboarding(key: ValueKey('intro'));
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: switch (app.phase) {
        Phase.loading => const Scaffold(
          key: ValueKey('loading'),
          body: Center(child: CircularProgressIndicator()),
        ),
        Phase.signIn => const SignInScreen(key: ValueKey('signin')),
        Phase.needLab => const SignInScreen(key: ValueKey('needlab'), needLab: true),
        Phase.waiting => const WaitingScreen(key: ValueKey('wait')),
        Phase.declined => const DeclinedScreen(key: ValueKey('declined')),
        Phase.ready => isPhoneLayout(context) ? const MobileShell(key: ValueKey('mshell')) : const Shell(key: ValueKey('shell')),
      },
    );
  }
}
