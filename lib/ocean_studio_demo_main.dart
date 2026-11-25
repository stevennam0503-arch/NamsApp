import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'l10n/app_localizations.dart';
import 'presentation/demo/ocean_demo_studio.dart';
import 'presentation/ocean/audit_mode_controller.dart';
import 'presentation/ocean/ocean_design_system.dart';
import 'presentation/ocean_waves.dart' show oceanWaveRouteObserver;

/// Standalone entrypoint for the 6-depth Ocean Art Demo Studio (`nam_lab.apk`).
///
/// Build & install side-by-side without touching production `nam.apk`:
/// `$env:OCEAN_EYE_DEMO = "true"; flutter build apk --release -t lib/ocean_studio_demo_main.dart`
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OceanStudioDemoApp());
}

class OceanStudioDemoApp extends StatelessWidget {
  const OceanStudioDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = OceanAppTheme.dark();
    return ChangeNotifierProvider<AuditModeController>(
      create: (_) => AuditModeController(),
      child: MaterialApp(
        title: 'NamsApp Ocean Studio',
        debugShowCheckedModeBanner: false,
        navigatorObservers: [oceanWaveRouteObserver],
        theme: theme,
        darkTheme: theme,
        themeMode: ThemeMode.dark,
        themeAnimationDuration: Duration.zero,
        locale: const Locale('vi'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const OceanDemoStudioHome(),
      ),
    );
  }
}
