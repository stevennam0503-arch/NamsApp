import 'package:flutter/material.dart';

/// Unified Oceanic Dark-First color palette spanning all 6 ocean depth tiers
/// from sunlit aerial intertwining seas down to the pitch-black abyssal trench.
abstract final class OceanPalette {
  // Depth tiers
  static const Color abyssBlack = Color(0xFF020710);
  static const Color trenchInk = Color(0xFF030F1F);
  static const Color deepOcean = Color(0xFF06162D);
  static const Color pelagicNavy = Color(0xFF092340);
  static const Color currentTeal = Color(0xFF0E3E5C);
  static const Color reefLagoon = Color(0xFF0B3553);

  // Bioluminescent & atmospheric accents
  static const Color biolumAqua = Color(0xFF4BE6DA);
  static const Color sunlitCyan = Color(0xFF67E8F9);
  static const Color diverBeam = Color(0xFF9CCEDB);
  static const Color bioElectric = Color(0xFF38BDF8);
  static const Color deepIndigoCurrent = Color(0xFF1D4D8F);
  static const Color lanternGlow = Color(0xFF7AFBF0);
  static const Color warmAmber = Color(0xFFFFD166);

  // Typography & airy translucent glass surfaces (never heavy opaque slabs)
  static const Color foamPrimary = Color(0xF5EFFAFF);
  static const Color mistSecondary = Color(0xC2B8DCF0);
  static const Color subtleTertiary = Color(0x8A87B2CA);
  static const Color glassFill = Color(0x7A041326);
  static const Color glassFillDeep = Color(0xA6030E1D);
  static const Color glassBorder = Color(0x3266EEEC);
  static const Color glassBorderActive = Color(0x8867F3EA);
}

/// Cleans raw audio metadata so placeholder values like "Unknown artist" are
/// cleanly omitted from the art-first UI instead of repeating hundreds of times.
String? formatOceanArtist(String? rawArtist) {
  if (rawArtist == null) return null;
  final trimmed = rawArtist.trim();
  if (trimmed.isEmpty) return null;
  final lower = trimmed.toLowerCase();
  if (lower == 'unknown artist' ||
      lower == '<unknown>' ||
      lower == 'unknown' ||
      lower == 'nghệ sĩ không xác định') {
    return null;
  }
  return trimmed;
}

/// Enforces monospaced tabular digits on timestamps, play counts, and telemetry
/// numbers so live counters never jitter horizontally.
TextStyle oceanTabularStyle(TextStyle? base, {Color? color}) =>
    (base ?? const TextStyle()).copyWith(
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

/// Unified Oceanic Dark-First theme eliminating pale/inconsistent Material
/// surfaces across all 6 depth tiers.
abstract final class OceanAppTheme {
  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: OceanPalette.biolumAqua,
      brightness: Brightness.dark,
    ).copyWith(
      primary: OceanPalette.biolumAqua,
      onPrimary: OceanPalette.abyssBlack,
      secondary: OceanPalette.sunlitCyan,
      onSecondary: OceanPalette.abyssBlack,
      surface: OceanPalette.deepOcean,
      onSurface: OceanPalette.foamPrimary,
      surfaceContainerHighest: OceanPalette.pelagicNavy,
      outline: OceanPalette.glassBorder,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: OceanPalette.abyssBlack,
      visualDensity: VisualDensity.adaptivePlatformDensity,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: OceanPalette.foamPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: OceanPalette.glassFill,
        elevation: 0,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: OceanPalette.glassBorder),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: OceanPalette.glassFill,
        hintStyle: const TextStyle(color: OceanPalette.subtleTertiary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: const BorderSide(color: OceanPalette.glassBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: const BorderSide(color: OceanPalette.glassBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide:
              const BorderSide(color: OceanPalette.biolumAqua, width: 1.4),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: OceanPalette.glassFillDeep,
        indicatorColor: OceanPalette.biolumAqua.withValues(alpha: 0.16),
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: OceanPalette.biolumAqua.withValues(alpha: 0.30),
          ),
        ),
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected
                ? OceanPalette.foamPrimary
                : OceanPalette.subtleTertiary,
          );
        }),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 2.6,
        activeTrackColor: OceanPalette.biolumAqua,
        inactiveTrackColor: OceanPalette.sunlitCyan.withValues(alpha: 0.16),
        thumbColor: OceanPalette.foamPrimary,
        overlayColor: OceanPalette.biolumAqua.withValues(alpha: 0.16),
      ),
      dividerTheme: DividerThemeData(
        color: OceanPalette.sunlitCyan.withValues(alpha: 0.12),
        thickness: 0.8,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: OceanPalette.glassFillDeep,
        contentTextStyle: const TextStyle(color: OceanPalette.foamPrimary),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: OceanPalette.glassBorder),
        ),
      ),
    );
  }
}

/// Editorial signature wordmark (`N A M S A P P`) meant to float airily over
/// the aerial intertwining seas header without heavy boxed chrome.
class OceanWordmark extends StatelessWidget {
  const OceanWordmark({
    super.key,
    this.subtitle,
    this.centered = false,
  });

  final String? subtitle;
  final bool centered;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment:
            centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          Text(
            'NAMSAPP',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: OceanPalette.foamPrimary,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 4.2,
                  shadows: [
                    Shadow(
                      color: OceanPalette.biolumAqua.withValues(alpha: 0.45),
                      blurRadius: 14,
                    ),
                  ],
                ),
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: OceanPalette.mistSecondary,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w400,
                  ),
            ),
          ],
        ],
      );
}

/// Reusable dark translucent ocean-glass surface with crisp legible contrast.
class OceanGlassSurface extends StatelessWidget {
  const OceanGlassSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.borderRadius = 20,
    this.deep = false,
    this.highlighted = false,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final bool deep;
  final bool highlighted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    final decoration = BoxDecoration(
      borderRadius: radius,
      color: deep ? OceanPalette.glassFillDeep : OceanPalette.glassFill,
      border: Border.all(
        color: highlighted
            ? OceanPalette.glassBorderActive
            : OceanPalette.glassBorder,
        width: highlighted ? 1.15 : 0.9,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: deep ? 0.36 : 0.22),
          blurRadius: deep ? 22 : 14,
          offset: const Offset(0, 6),
        ),
      ],
    );

    final body = Container(
      margin: margin,
      decoration: decoration,
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: onTap == null
            ? Padding(padding: padding, child: child)
            : InkWell(
                borderRadius: radius,
                onTap: onTap,
                child: Padding(padding: padding, child: child),
              ),
      ),
    );
    return body;
  }
}

/// Compact pill button / status badge shared across all 6 ocean screens.
class OceanGlassPill extends StatelessWidget {
  const OceanGlassPill({
    super.key,
    required this.label,
    this.icon,
    this.accent = OceanPalette.biolumAqua,
    this.primary = false,
    this.compact = false,
    this.onTap,
  });

  final String label;
  final IconData? icon;
  final Color accent;
  final bool primary;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(999);
    final horizontal = compact ? 12.0 : 16.0;
    final vertical = compact ? 6.0 : 10.0;
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: horizontal,
            vertical: vertical,
          ),
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: primary
                ? LinearGradient(
                    colors: [accent, OceanPalette.sunlitCyan],
                  )
                : null,
            color: primary ? null : OceanPalette.glassFillDeep,
            border: Border.all(
              color: primary
                  ? OceanPalette.lanternGlow.withValues(alpha: 0.72)
                  : accent.withValues(alpha: 0.36),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: compact ? 14 : 17,
                  color: primary ? OceanPalette.abyssBlack : accent,
                ),
                SizedBox(width: compact ? 6 : 7),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (compact
                          ? Theme.of(context).textTheme.labelSmall
                          : Theme.of(context).textTheme.labelLarge)
                      ?.copyWith(
                    color: primary
                        ? OceanPalette.abyssBlack
                        : OceanPalette.foamPrimary,
                    fontWeight: primary ? FontWeight.w700 : FontWeight.w600,
                    letterSpacing: compact ? 0.3 : 0.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
