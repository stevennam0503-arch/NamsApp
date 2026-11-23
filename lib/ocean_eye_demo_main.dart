import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/app_theme.dart';
import 'l10n/app_localizations.dart';
import 'presentation/demo/ocean_eye_demo_screen.dart';
import 'presentation/ocean_waves.dart' show oceanWaveRouteObserver;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OceanEyeDemoApp());
}

/// Ứng dụng trình diễn độc lập chỉ gồm giao diện màn hình [OceanEyeDemoScreen].
class OceanEyeDemoApp extends StatelessWidget {
  const OceanEyeDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = AppTheme.from(
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF43E0D3),
        brightness: Brightness.dark,
      ),
    );
    return MaterialApp(
      title: 'Ocean Eye Demo',
      debugShowCheckedModeBanner: false,
      navigatorObservers: [oceanWaveRouteObserver],
      theme: theme,
      darkTheme: theme,
      themeMode: ThemeMode.dark,
      themeAnimationDuration: Duration.zero,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const OceanEyeDemoScreen(),
    );
  }
}
