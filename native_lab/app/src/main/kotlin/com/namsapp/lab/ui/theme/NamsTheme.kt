package com.namsapp.lab.ui.theme

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.ButtonColors
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CheckboxColors
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.SwitchColors
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.TextFieldColors
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.namsapp.lab.domain.LeastPlayedExceptionTier
import com.namsapp.lab.domain.ThemePreference

/**
 * Exact 1:1 color palette from `nam.apk` (`lib/core/app_theme.dart`),
 * tuned for crisp WCAG AA+ contrast in both Dark and Light modes without
 * unpredictable Material You wallpaper color bleed.
 */
val OceanDeep = Color(0xFF06162D)
val OceanRaised = Color(0xFF0A1E38)
val OceanCard = Color(0xFF0E2747)
val OceanAqua = Color(0xFF43E0D3)
val OceanBlue = Color(0xFF20B9D5)
val OceanMint = Color(0xFF5DE2A5)
val OceanLightBg = Color(0xFFF4FBFC)
val OceanLightCard = Color(0xFFEAF6F7)
val OceanBackdropTop = Color(0xFF061E36)
val OceanBackdropMid = Color(0xFF051529)
val OceanBackdropBottom = Color(0xFF030C18)

/** High-contrast aqua & mint text tints for Light mode surfaces (`#F4FBFC` / `#EAF6F7`). */
val OceanAquaTextLight = Color(0xFF0A7A89)
val OceanMintTextLight = Color(0xFF0C7B5A)

/**
 * Distinct 3-Tier Least-Played Exception colors (WCAG AA+ on both Dark Ocean & Light surfaces):
 * - Tier 1 (`min + 1`): Warm Amber (Hổ phách)
 * - Tier 2 (Regular Average): Milk Tea Brown (Nâu trà sữa)
 * - Tier 3 (`min views`): Cobalt Blue (Xanh cô-ban)
 */
val ExceptionTier1Amber = Color(0xFFFFB326)
val ExceptionTier1AmberLight = Color(0xFF9B5300)
val ExceptionTier2MilkTea = Color(0xFFD2A47E)
val ExceptionTier2MilkTeaLight = Color(0xFF7E5233)
val ExceptionTier3Cobalt = Color(0xFF4D8EFF)
val ExceptionTier3CobaltLight = Color(0xFF0047AB)

fun exceptionTierColor(
    tier: LeastPlayedExceptionTier,
    isDark: Boolean = true,
): Color = when (tier) {
    LeastPlayedExceptionTier.MIN_PLUS_ONE -> if (isDark) ExceptionTier1Amber else ExceptionTier1AmberLight
    LeastPlayedExceptionTier.REGULAR_AVERAGE -> if (isDark) ExceptionTier2MilkTea else ExceptionTier2MilkTeaLight
    LeastPlayedExceptionTier.MIN_VIEWS -> if (isDark) ExceptionTier3Cobalt else ExceptionTier3CobaltLight
    LeastPlayedExceptionTier.NONE -> if (isDark) OceanAqua else OceanAquaTextLight
}

/** Tracks whether the current composition subtree uses the Dark Ocean palette. */
val LocalNamsIsDark = staticCompositionLocalOf { true }

val NamsDarkColorScheme = darkColorScheme(
    primary = OceanAqua,
    onPrimary = OceanDeep,
    primaryContainer = Color(0xFF10374F),
    onPrimaryContainer = OceanAqua,
    secondary = OceanBlue,
    onSecondary = OceanDeep,
    secondaryContainer = Color(0xFF123650),
    onSecondaryContainer = Color(0xFFD6F8FF),
    tertiary = OceanMint,
    onTertiary = OceanDeep,
    tertiaryContainer = Color(0xFF103B36),
    onTertiaryContainer = Color(0xFFBFF5DC),
    background = OceanDeep,
    onBackground = Color(0xFFEEF7FC),
    surface = OceanDeep,
    onSurface = Color(0xFFEEF7FC),
    surfaceVariant = OceanRaised,
    onSurfaceVariant = Color(0xFFBDD5E6),
    surfaceTint = Color.Transparent,
    surfaceContainerLowest = Color(0xFF040E1C),
    surfaceContainerLow = Color(0xFF071930),
    surfaceContainer = OceanRaised,
    surfaceContainerHigh = OceanCard,
    surfaceContainerHighest = Color(0xFF143258),
    outline = Color(0x3D43E0D3),
    outlineVariant = Color(0x3B66B4D0),
    scrim = Color(0x99020B17),
    inverseSurface = Color(0xFF102A49),
    inverseOnSurface = Color(0xFFEEF7FC),
    inversePrimary = OceanAqua,
    error = Color(0xFFFF6B7A),
    onError = Color(0xFF2B0008),
    errorContainer = Color(0xFF5C1120),
    onErrorContainer = Color(0xFFFFD9DE),
)

val NamsLightColorScheme = lightColorScheme(
    primary = OceanAqua,
    onPrimary = OceanDeep,
    primaryContainer = Color(0xFFC9F2F7),
    onPrimaryContainer = OceanDeep,
    secondary = OceanBlue,
    onSecondary = OceanDeep,
    secondaryContainer = Color(0xFFD3F0F4),
    onSecondaryContainer = OceanDeep,
    tertiary = OceanMint,
    onTertiary = OceanDeep,
    tertiaryContainer = Color(0xFFCFF4E4),
    onTertiaryContainer = Color(0xFF063829),
    background = OceanLightBg,
    onBackground = Color(0xFF071C2E),
    surface = OceanLightBg,
    onSurface = Color(0xFF071C2E),
    surfaceVariant = OceanLightCard,
    onSurfaceVariant = Color(0xFF345468),
    surfaceTint = Color.Transparent,
    surfaceContainerLowest = Color.White,
    surfaceContainerLow = OceanLightBg,
    surfaceContainer = OceanLightCard,
    surfaceContainerHigh = Color(0xFFDCF0F3),
    surfaceContainerHighest = Color(0xFFCEE9EE),
    outline = Color(0x5243E0D3),
    outlineVariant = Color(0x4D28586E),
    scrim = Color(0x88020B17),
    inverseSurface = OceanDeep,
    inverseOnSurface = Color(0xFFEEF7FC),
    inversePrimary = OceanAqua,
    error = Color(0xFFC62839),
    onError = Color.White,
    errorContainer = Color(0xFFFFDAD9),
    onErrorContainer = Color(0xFF410006),
)

@Composable
fun NamsTheme(
    preference: ThemePreference,
    content: @Composable () -> Unit,
) {
    val useDark = when (preference) {
        ThemePreference.DARK -> true
        ThemePreference.LIGHT -> false
        ThemePreference.SYSTEM -> isSystemInDarkTheme()
    }
    CompositionLocalProvider(LocalNamsIsDark provides useDark) {
        MaterialTheme(
            colorScheme = if (useDark) NamsDarkColorScheme else NamsLightColorScheme,
            content = content,
        )
    }
}

/**
 * Forces the Dark Ocean palette for NowPlaying overlays (bottom sheets, dropdown menus, dialogs)
 * so they remain cohesive and razor-sharp over the dark Ocean Eye even when the app uses Light theme.
 */
@Composable
fun NamsDarkOceanTheme(
    content: @Composable () -> Unit,
) {
    CompositionLocalProvider(LocalNamsIsDark provides true) {
        MaterialTheme(
            colorScheme = NamsDarkColorScheme,
            content = content,
        )
    }
}

@Composable
fun namsAccentTextColor(isDark: Boolean = LocalNamsIsDark.current): Color =
    if (isDark) OceanAqua else OceanAquaTextLight

@Composable
fun namsSpaceAccentTextColor(isDark: Boolean = LocalNamsIsDark.current): Color =
    if (isDark) OceanMint else OceanMintTextLight

@Composable
fun namsSubtleAqua(isDark: Boolean = LocalNamsIsDark.current): Color =
    OceanAqua.copy(alpha = if (isDark) 0.24f else 0.34f)

@Composable
fun namsCardFill(isDark: Boolean = LocalNamsIsDark.current): Color =
    if (isDark) OceanRaised.copy(alpha = 0.82f) else OceanLightCard

@Composable
fun namsInputFill(isDark: Boolean = LocalNamsIsDark.current): Color =
    if (isDark) OceanRaised.copy(alpha = 0.65f) else OceanLightCard

@Composable
fun namsButtonColors(): ButtonColors = ButtonDefaults.buttonColors(
    containerColor = OceanAqua,
    contentColor = OceanDeep,
    disabledContainerColor = OceanAqua.copy(alpha = 0.26f),
    disabledContentColor = OceanDeep.copy(alpha = 0.55f),
)

@Composable
fun namsTextButtonColors(isDark: Boolean = LocalNamsIsDark.current): ButtonColors =
    ButtonDefaults.textButtonColors(
        contentColor = namsAccentTextColor(isDark),
        disabledContentColor = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.38f),
    )

@Composable
fun namsOutlinedButtonColors(isDark: Boolean = LocalNamsIsDark.current): ButtonColors =
    ButtonDefaults.outlinedButtonColors(
        contentColor = namsAccentTextColor(isDark),
        disabledContentColor = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.38f),
    )

@Composable
fun namsOutlinedButtonBorder(isDark: Boolean = LocalNamsIsDark.current): BorderStroke =
    BorderStroke(
        width = 1.dp,
        color = if (isDark) OceanAqua.copy(alpha = 0.48f) else OceanAquaTextLight.copy(alpha = 0.45f),
    )

@Composable
fun namsTextFieldColors(isDark: Boolean = LocalNamsIsDark.current): TextFieldColors {
    val accentText = namsAccentTextColor(isDark)
    return OutlinedTextFieldDefaults.colors(
        focusedTextColor = MaterialTheme.colorScheme.onSurface,
        unfocusedTextColor = MaterialTheme.colorScheme.onSurface,
        focusedContainerColor = namsInputFill(isDark),
        unfocusedContainerColor = namsInputFill(isDark),
        focusedBorderColor = OceanAqua,
        unfocusedBorderColor = namsSubtleAqua(isDark),
        focusedLabelColor = accentText,
        unfocusedLabelColor = MaterialTheme.colorScheme.onSurfaceVariant,
        focusedLeadingIconColor = accentText,
        unfocusedLeadingIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
        focusedTrailingIconColor = accentText,
        unfocusedTrailingIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
        focusedPlaceholderColor = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.78f),
        unfocusedPlaceholderColor = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.78f),
        focusedSupportingTextColor = MaterialTheme.colorScheme.onSurfaceVariant,
        unfocusedSupportingTextColor = MaterialTheme.colorScheme.onSurfaceVariant,
        cursorColor = accentText,
    )
}

@Composable
fun namsSwitchColors(isDark: Boolean = LocalNamsIsDark.current): SwitchColors =
    SwitchDefaults.colors(
        checkedThumbColor = OceanDeep,
        checkedTrackColor = OceanAqua,
        checkedBorderColor = OceanAqua,
        uncheckedThumbColor = if (isDark) Color(0xFF9EBBD0) else Color(0xFF47697E),
        uncheckedTrackColor = if (isDark) OceanCard else Color(0xFFD5E9EE),
        uncheckedBorderColor = if (isDark) Color(0xFF3E617D) else Color(0xFF6B8EA3),
    )

@Composable
fun namsCheckboxColors(isDark: Boolean = LocalNamsIsDark.current): CheckboxColors =
    CheckboxDefaults.colors(
        checkedColor = OceanAqua,
        checkmarkColor = OceanDeep,
        uncheckedColor = if (isDark) Color(0xFF8EB1C7) else Color(0xFF3B6075),
        disabledCheckedColor = OceanAqua.copy(alpha = 0.35f),
        disabledUncheckedColor = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.38f),
    )

@Composable
fun namsTonalButtonColors(): ButtonColors = ButtonDefaults.filledTonalButtonColors(
    containerColor = MaterialTheme.colorScheme.secondaryContainer,
    contentColor = MaterialTheme.colorScheme.onSecondaryContainer,
    disabledContainerColor = MaterialTheme.colorScheme.secondaryContainer.copy(alpha = 0.40f),
    disabledContentColor = MaterialTheme.colorScheme.onSecondaryContainer.copy(alpha = 0.45f),
)
