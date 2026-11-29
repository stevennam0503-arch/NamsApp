package com.namsapp.lab

import androidx.compose.ui.graphics.Color
import com.namsapp.lab.domain.LeastPlayedExceptionTier
import com.namsapp.lab.ui.theme.ExceptionTier1Amber
import com.namsapp.lab.ui.theme.ExceptionTier1AmberLight
import com.namsapp.lab.ui.theme.ExceptionTier2MilkTea
import com.namsapp.lab.ui.theme.ExceptionTier2MilkTeaLight
import com.namsapp.lab.ui.theme.ExceptionTier3Cobalt
import com.namsapp.lab.ui.theme.ExceptionTier3CobaltLight
import com.namsapp.lab.ui.theme.NamsDarkColorScheme
import com.namsapp.lab.ui.theme.NamsLightColorScheme
import com.namsapp.lab.ui.theme.OceanAqua
import com.namsapp.lab.ui.theme.OceanAquaTextLight
import com.namsapp.lab.ui.theme.OceanDeep
import com.namsapp.lab.ui.theme.OceanLightBg
import com.namsapp.lab.ui.theme.OceanLightCard
import com.namsapp.lab.ui.theme.OceanMintTextLight
import com.namsapp.lab.ui.theme.exceptionTierColor
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/**
 * Mathematical WCAG 2.1 contrast verification for NamsTheme (Dark & Light Ocean palettes)
 * ensuring text, subtitles, accent labels, buttons, and snackbars never blend into backgrounds.
 */
class NamsThemeContrastTest {

    private fun srgbToLinear(c: Float): Double {
        val v = c.toDouble()
        return if (v <= 0.03928) v / 12.92 else ((v + 0.055) / 1.055).pow(2.4)
    }

    private fun relativeLuminance(color: Color): Double =
        0.2126 * srgbToLinear(color.red) +
            0.7152 * srgbToLinear(color.green) +
            0.0722 * srgbToLinear(color.blue)

    private fun contrastRatio(fg: Color, bg: Color): Double {
        val l1 = relativeLuminance(fg)
        val l2 = relativeLuminance(bg)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    private fun assertContrastAtLeast(label: String, fg: Color, bg: Color, minRatio: Double) {
        val ratio = contrastRatio(fg, bg)
        assertTrue(
            "$label contrast ratio was %.2f:1 (expected >= %.2f:1)".format(ratio, minRatio),
            ratio >= minRatio,
        )
    }

    @Test
    fun darkOceanSchemeMeetsHighContrast() {
        val s = NamsDarkColorScheme
        assertContrastAtLeast("Dark onSurface/surface", s.onSurface, s.surface, 12.0)
        assertContrastAtLeast("Dark onSurfaceVariant/surface", s.onSurfaceVariant, s.surface, 9.0)
        assertContrastAtLeast("Dark onSurfaceVariant/surfaceContainer", s.onSurfaceVariant, s.surfaceContainer, 8.0)
        assertContrastAtLeast("Dark OceanAqua/OceanDeep", OceanAqua, OceanDeep, 10.0)
        assertContrastAtLeast("Dark onPrimary/primary", s.onPrimary, s.primary, 10.0)
        assertContrastAtLeast("Dark onPrimaryContainer/primaryContainer", s.onPrimaryContainer, s.primaryContainer, 6.5)
        assertContrastAtLeast("Dark inverseOnSurface/inverseSurface", s.inverseOnSurface, s.inverseSurface, 10.0)
        assertContrastAtLeast("Dark inversePrimary/inverseSurface", s.inversePrimary, s.inverseSurface, 8.0)
    }

    @Test
    fun lightOceanSchemeMeetsWcagAAAndHighContrast() {
        val s = NamsLightColorScheme
        assertContrastAtLeast("Light onSurface/surface", s.onSurface, s.surface, 14.0)
        assertContrastAtLeast("Light onSurfaceVariant/surface", s.onSurfaceVariant, s.surface, 7.0)
        assertContrastAtLeast("Light onSurfaceVariant/surfaceContainer", s.onSurfaceVariant, s.surfaceContainer, 6.5)
        assertContrastAtLeast("Light OceanAquaTextLight/OceanLightBg", OceanAquaTextLight, OceanLightBg, 4.5)
        assertContrastAtLeast("Light OceanAquaTextLight/OceanLightCard", OceanAquaTextLight, OceanLightCard, 4.5)
        assertContrastAtLeast("Light OceanMintTextLight/OceanLightBg", OceanMintTextLight, OceanLightBg, 4.5)
        assertContrastAtLeast("Light onPrimary/primary", s.onPrimary, s.primary, 10.0)
        assertContrastAtLeast("Light onPrimaryContainer/primaryContainer", s.onPrimaryContainer, s.primaryContainer, 10.0)
        assertContrastAtLeast("Light inverseOnSurface/inverseSurface", s.inverseOnSurface, s.inverseSurface, 12.0)
        assertContrastAtLeast("Light inversePrimary/inverseSurface", s.inversePrimary, s.inverseSurface, 10.0)
    }

    @Test
    fun exceptionTierSignatureColorsMeetWcagAAInDarkAndLight() {
        val bioGlass = Color(0xFF041326)
        assertContrastAtLeast("Dark Tier1 Amber / OceanDeep", ExceptionTier1Amber, OceanDeep, 8.0)
        assertContrastAtLeast("Dark Tier1 Amber / BioGlass", ExceptionTier1Amber, bioGlass, 8.0)
        assertContrastAtLeast("Dark Tier2 MilkTea / OceanDeep", ExceptionTier2MilkTea, OceanDeep, 6.5)
        assertContrastAtLeast("Dark Tier2 MilkTea / BioGlass", ExceptionTier2MilkTea, bioGlass, 6.5)
        assertContrastAtLeast("Dark Tier3 Cobalt / OceanDeep", ExceptionTier3Cobalt, OceanDeep, 5.0)
        assertContrastAtLeast("Dark Tier3 Cobalt / BioGlass", ExceptionTier3Cobalt, bioGlass, 5.0)

        assertContrastAtLeast("Light Tier1 Amber / OceanLightBg", ExceptionTier1AmberLight, OceanLightBg, 4.5)
        assertContrastAtLeast("Light Tier1 Amber / OceanLightCard", ExceptionTier1AmberLight, OceanLightCard, 4.5)
        assertContrastAtLeast("Light Tier2 MilkTea / OceanLightBg", ExceptionTier2MilkTeaLight, OceanLightBg, 4.5)
        assertContrastAtLeast("Light Tier2 MilkTea / OceanLightCard", ExceptionTier2MilkTeaLight, OceanLightCard, 4.5)
        assertContrastAtLeast("Light Tier3 Cobalt / OceanLightBg", ExceptionTier3CobaltLight, OceanLightBg, 4.5)
        assertContrastAtLeast("Light Tier3 Cobalt / OceanLightCard", ExceptionTier3CobaltLight, OceanLightCard, 4.5)

        // Ensure all 3 tiers map cleanly to distinct colors
        val darkSet = setOf(
            exceptionTierColor(LeastPlayedExceptionTier.MIN_PLUS_ONE, isDark = true),
            exceptionTierColor(LeastPlayedExceptionTier.REGULAR_AVERAGE, isDark = true),
            exceptionTierColor(LeastPlayedExceptionTier.MIN_VIEWS, isDark = true),
        )
        assertTrue("Expected 3 distinct dark tier colors", darkSet.size == 3)
    }
}
