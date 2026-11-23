import 'dart:developer' as developer;

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/app_theme.dart';
import 'data/audio_engine_adapter.dart';
import 'domain/app_settings.dart';
import 'l10n/app_localizations.dart';
import 'presentation/home_screen.dart';
import 'presentation/music_controller.dart';
import 'presentation/ocean_waves.dart';

const String _configuredAudioEngine = String.fromEnvironment(
  'AUDIO_ENGINE',
  defaultValue: 'soloud',
);

AudioEngineAdapter? _createConfiguredAudioEngine() {
  final backend = audioBackendKindFromName(_configuredAudioEngine);
  if (backend == AudioBackendKind.media3) {
    developer.log(
      'AUDIO_ENGINE=media3 requested (Stage 0 scaffold active; Media3 backend '
      'connects in Stage 1, using SoLoud fallback for now).',
      name: 'NamsApp.Media3',
    );
  }
  return null;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = MusicController(
    audioEngine: _createConfiguredAudioEngine(),
  );
  runApp(
    ChangeNotifierProvider.value(
      value: controller,
      child: const EightDPulseApp(),
    ),
  );
}

class EightDPulseApp extends StatefulWidget {
  const EightDPulseApp({super.key});

  @override
  State<EightDPulseApp> createState() => _EightDPulseAppState();
}

class _EightDPulseAppState extends State<EightDPulseApp> {
  final Map<(Color, Brightness), ThemeData> _themes = {};

  ThemeData _theme(Color seed, Brightness brightness) {
    final key = (seed, brightness);
    final cached = _themes[key];
    if (cached != null) return cached;
    if (_themes.length >= 4) _themes.clear();
    return _themes[key] = AppTheme.from(
      ColorScheme.fromSeed(seedColor: seed, brightness: brightness),
    );
  }

  @override
  Widget build(BuildContext context) =>
      Selector<MusicController, (String, ThemePreference, Color?)>(
        selector: (_, controller) => (
          controller.settings.languageCode,
          controller.settings.themePreference,
          controller.albumArtSeedColor,
        ),
        builder: (context, selection, _) {
          final (languageCode, themePreference, albumArtSeedColor) = selection;
          final locale = languageCode == 'system' ? null : Locale(languageCode);
          return DynamicColorBuilder(
            builder: (lightDynamic, darkDynamic) {
              final lightSeed = albumArtSeedColor ??
                  lightDynamic?.primary ??
                  const Color(0xFF7562F5);
              final darkSeed =
                  albumArtSeedColor ?? darkDynamic?.primary ?? lightSeed;
              return MaterialApp(
                title: 'NamsApp',
                debugShowCheckedModeBanner: false,
                navigatorObservers: [oceanWaveRouteObserver],
                theme: _theme(lightSeed, Brightness.light),
                darkTheme: _theme(darkSeed, Brightness.dark),
                themeMode: switch (themePreference) {
                  ThemePreference.system => ThemeMode.system,
                  ThemePreference.light => ThemeMode.light,
                  ThemePreference.dark => ThemeMode.dark,
                },
                themeAnimationDuration: Duration.zero,
                locale: locale,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                home: const HomeScreen(),
              );
            },
          );
        },
      );
}
