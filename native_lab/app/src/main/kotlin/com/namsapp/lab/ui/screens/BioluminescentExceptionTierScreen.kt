package com.namsapp.lab.ui.screens

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Bolt
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.DoNotDisturbOff
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.Waves
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.changedToDown
import androidx.compose.ui.input.pointer.changedToUp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.namsapp.lab.audio.MusicController
import com.namsapp.lab.audio.MusicUiState
import com.namsapp.lab.domain.LeastPlayedExceptionTier
import com.namsapp.lab.domain.LeastPlayedRules
import com.namsapp.lab.domain.Song
import com.namsapp.lab.ui.ocean.BioluminescentTideBackground
import com.namsapp.lab.ui.ocean.BioluminescentTideController
import com.namsapp.lab.ui.theme.ExceptionTier1Amber
import com.namsapp.lab.ui.theme.ExceptionTier2MilkTea
import com.namsapp.lab.ui.theme.ExceptionTier3Cobalt
import com.namsapp.lab.ui.theme.NamsStrings
import com.namsapp.lab.ui.theme.exceptionTierColor

// Exact *Sea of Stars* palette from `demoUI` (`lib/presentation/ocean/ocean_design_system.dart`)
private val BioAbyssBlack = Color(0xFF020710)
private val BioElectric = Color(0xFF38BDF8)
private val BioAqua = Color(0xFF4BE6DA)
private val BioSunlitCyan = Color(0xFF67E8F9)
private val BioFoamPrimary = Color(0xF5EFFAFF)
private val BioMistSecondary = Color(0xC2B8DCF0)
private val BioSubtleTertiary = Color(0x8A87B2CA)
private val BioGlassFill = Color(0x82041326)
private val BioGlassFillDeep = Color(0xA6030E1D)
private val BioGlassBorder = Color(0x3666EEEC)

/**
 * *Sea of Stars* (Bãi Biển Tảo Phát Quang from `demoUI`) hosting the 3-Tier Least-Played Exception
 * Sanctuary, opened by long-pressing the Exception chip in `NowPlayingScreen` (or tapping an item in
 * `LeastPlayedExceptionsScreen`).
 *
 * - Tier 1 (`MIN_PLUS_ONE`): Lowest exception (`0.5 * lowestRatio` above `minViews`)
 * - Tier 2 (`REGULAR_AVERAGE`): Balanced exception (mean eligible regular weight — invariant fair share)
 * - Tier 3 (`MIN_VIEWS`): Peak exception (`1.0` equal to `minViews`, legacy priority)
 */
@Composable
fun BioluminescentExceptionTierScreen(
    songId: Long,
    uiState: MusicUiState,
    controller: MusicController,
    strings: NamsStrings,
    isTopRoute: Boolean = true,
    onSelectOtherSong: (Song) -> Unit,
    onBack: () -> Unit,
) {
    val haptics = LocalHapticFeedback.current
    val tideController = remember { BioluminescentTideController() }
    val listState = rememberLazyListState()
    val scrolling = listState.isScrollInProgress

    val song = remember(uiState.songs, songId, uiState.currentSong) {
        uiState.songs.firstOrNull { it.id == songId } ?: uiState.currentSong
    }

    val activeMoods = remember(uiState.shuffleMode, uiState.selectedMoods) {
        if (uiState.shuffleMode.requiresMoods) uiState.selectedMoods else emptySet()
    }
    val rules = remember(uiState.songs, activeMoods, uiState.settings.leastPlayedMaxGap) {
        LeastPlayedRules(
            songs = uiState.songs,
            moods = activeMoods,
            maxGap = uiState.settings.leastPlayedMaxGap,
        )
    }
    val allExceptionSongs = remember(uiState.songs) {
        uiState.songs
            .filter { it.isLeastPlayedException }
            .sortedWith(
                compareByDescending<Song> { it.leastPlayedExceptionTier.dbValue }
                    .thenByDescending { it.playCount },
            )
    }

    val liveChance = remember(song, rules) {
        song?.let { rules.selectionProbability(it) } ?: 0.0
    }
    val songEffViews = remember(song, rules) {
        song?.let { rules.effectiveCountOf(it) } ?: 0
    }
    val isCurrentlyAtOrBelowMin = song != null && songEffViews <= rules.minViews

    val tier1Prob = remember(song, rules) {
        song?.let { rules.previewTierProbability(it, LeastPlayedExceptionTier.MIN_PLUS_ONE, steadyStateOverMin = true) } ?: 0.0
    }
    val tier2Prob = remember(song, rules) {
        song?.let { rules.previewTierProbability(it, LeastPlayedExceptionTier.REGULAR_AVERAGE, steadyStateOverMin = true) } ?: 0.0
    }
    val tier3Prob = remember(song, rules) {
        song?.let { rules.previewTierProbability(it, LeastPlayedExceptionTier.MIN_VIEWS, steadyStateOverMin = true) } ?: 0.0
    }
    val regularProb = remember(song, rules) {
        song?.let { rules.previewTierProbability(it, LeastPlayedExceptionTier.NONE, steadyStateOverMin = false) } ?: 0.0
    }

    val scrimBrush = remember {
        Brush.verticalGradient(
            0.00f to Color(0x66020710),
            0.22f to Color(0x14020710),
            0.50f to Color(0x58020710),
            1.00f to Color(0xCC020710),
        )
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(BioAbyssBlack)
            .pointerInput(Unit) {
                awaitPointerEventScope {
                    while (true) {
                        val event = awaitPointerEvent(PointerEventPass.Initial)
                        val change = event.changes.firstOrNull() ?: continue
                        when {
                            change.changedToDown() -> tideController.ignitePlankton(change.position.x, change.position.y)
                            change.changedToUp() -> tideController.releasePlankton()
                            change.pressed -> tideController.dragPlankton(change.position.x, change.position.y)
                        }
                    }
                }
            },
    ) {
        val boxWPx = constraints.maxWidth.toFloat().coerceAtLeast(1f)
        val boxHPx = constraints.maxHeight.toFloat().coerceAtLeast(1f)
        val shoreWindowHeight = (maxHeight * 0.21f).coerceIn(120.dp, 184.dp)

        // 1. Live 1:1 *Sea of Stars* Bioluminescent Tide backdrop (AGSL shader API 33+, Canvas fallback API 26-32)
        BioluminescentTideBackground(
            animate = isTopRoute && uiState.appForeground && uiState.settings.animatedBackgroundEnabled && !scrolling,
            controller = tideController,
            modifier = Modifier.fillMaxSize(),
        )

        // 2. Subtle readability veil preserving the glowing diagonal volcanic shoreline window
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(scrimBrush),
        )

        Column(
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .navigationBarsPadding(),
        ) {
            // 3. Editorial transparent Center-Aligned AppBar matching `demo_surface_screens.dart:493-512`
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(56.dp)
                    .padding(horizontal = 4.dp),
            ) {
                IconButton(
                    onClick = onBack,
                    modifier = Modifier.align(Alignment.CenterStart),
                ) {
                    Icon(
                        Icons.AutoMirrored.Rounded.ArrowBack,
                        contentDescription = "Back",
                        tint = BioFoamPrimary,
                    )
                }
                Text(
                    text = strings.exceptionTierScreenTitle,
                    color = BioFoamPrimary,
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.Medium,
                    letterSpacing = 2.8.sp,
                    maxLines = 1,
                    modifier = Modifier.align(Alignment.Center),
                )
            }

            if (song == null) {
                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Text(strings.noSongSelected, color = BioMistSecondary)
                }
                return@Column
            }

            LazyColumn(
                state = listState,
                contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 2.dp, bottom = 32.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxSize(),
            ) {
                // 4. Open volcanic shoreline window (touch or sweep anywhere to stir electric-blue plankton!)
                item(key = "shore-window") {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(shoreWindowHeight),
                        contentAlignment = Alignment.BottomCenter,
                    ) {
                        OceanShoreGlassPill(
                            icon = Icons.Rounded.AutoAwesome,
                            label = strings.bioluminescentShoreHint,
                            accent = BioElectric,
                            onClick = {
                                haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                tideController.ignitePlankton(boxWPx * 0.52f, boxHPx * 0.24f)
                            },
                            modifier = Modifier.padding(bottom = 8.dp),
                        )
                    }
                }

                // 5. Focused song status card
                item(key = "song-summary") {
                    val scopeLabel = if (activeMoods.isEmpty()) {
                        if (strings.isEn) "All songs" else "Toàn thư viện"
                    } else {
                        activeMoods.joinToString(", ")
                    }
                    Surface(
                        shape = RoundedCornerShape(20.dp),
                        color = BioGlassFillDeep,
                        border = BorderStroke(1.dp, BioGlassBorder),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Column(modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Box(
                                    modifier = Modifier
                                        .size(38.dp)
                                        .clip(RoundedCornerShape(12.dp))
                                        .background(BioElectric.copy(alpha = 0.14f))
                                        .border(1.dp, BioElectric.copy(alpha = 0.36f), RoundedCornerShape(12.dp)),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Icon(
                                        Icons.Rounded.MusicNote,
                                        contentDescription = null,
                                        tint = BioSunlitCyan,
                                        modifier = Modifier.size(19.dp),
                                    )
                                }
                                Spacer(Modifier.width(12.dp))
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        text = song.title,
                                        style = MaterialTheme.typography.titleSmall,
                                        fontWeight = FontWeight.Bold,
                                        color = BioFoamPrimary,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    Spacer(Modifier.height(2.dp))
                                    Text(
                                        text = "${song.artist} · ${strings.viewsCount(songEffViews)} · min ${rules.minViews}",
                                        style = MaterialTheme.typography.bodySmall.copy(fontFeatureSettings = "tnum"),
                                        color = BioMistSecondary,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                            }
                            Spacer(Modifier.height(10.dp))
                            val activeTierColor = if (song.isLeastPlayedException) {
                                exceptionTierColor(song.leastPlayedExceptionTier, isDark = true)
                            } else {
                                BioSubtleTertiary
                            }
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(
                                    text = "$scopeLabel · ${strings.exceptionTierShort(song.leastPlayedExceptionTier)}",
                                    style = MaterialTheme.typography.labelMedium,
                                    color = activeTierColor,
                                    fontWeight = FontWeight.SemiBold,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f),
                                )
                                Spacer(Modifier.width(8.dp))
                                Text(
                                    text = formatChancePercent(liveChance),
                                    style = MaterialTheme.typography.labelLarge.copy(fontFeatureSettings = "tnum"),
                                    color = if (song.isLeastPlayedException) activeTierColor else BioAqua,
                                    fontWeight = FontWeight.Bold,
                                )
                            }
                            if (isCurrentlyAtOrBelowMin) {
                                Spacer(Modifier.height(6.dp))
                                Text(
                                    text = if (strings.isEn) {
                                        "Currently at/below min views (${rules.minViews}), so it temporarily keeps peak priority. Percentages below preview its rate once above min views."
                                    } else {
                                        "Bài này đang ở đáy min views (${rules.minViews}) nên tạm giữ mức ưu tiên đỉnh. Tỷ lệ trên 3 tầng bên dưới là mức ổn định khi bài vượt qua min views."
                                    },
                                    fontSize = 11.5.sp,
                                    lineHeight = 15.sp,
                                    color = BioSubtleTertiary,
                                )
                            }
                        }
                    }
                }

                // 6. Tier 1 — Lowest Exception (`min + 1`) — Amber (Hổ phách)
                item(key = "tier-1") {
                    ExceptionTierGlassCard(
                        title = strings.exceptionTier1Title,
                        badge = strings.exceptionTier1Badge,
                        description = strings.exceptionTier1Desc,
                        probabilityText = formatChancePercent(tier1Prob),
                        ratioHint = if (strings.isEn) {
                            "Weight: 0.5 × lowestRatio (${"%.4f".format(0.5 * rules.lowestRatio)})"
                        } else {
                            "Trọng số: 0.5 × lowestRatio (${"%.4f".format(0.5 * rules.lowestRatio)})"
                        },
                        icon = Icons.Rounded.Waves,
                        accent = ExceptionTier1Amber,
                        selected = song.leastPlayedExceptionTier == LeastPlayedExceptionTier.MIN_PLUS_ONE,
                        onClick = {
                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            tideController.ignitePlankton(boxWPx * 0.38f, boxHPx * 0.44f)
                            controller.setLeastPlayedExceptionTier(song, LeastPlayedExceptionTier.MIN_PLUS_ONE)
                        },
                    )
                }

                // 7. Tier 2 — Balanced Exception (Regular Average) — Milk Tea Brown (Nâu trà sữa)
                item(key = "tier-2") {
                    ExceptionTierGlassCard(
                        title = strings.exceptionTier2Title,
                        badge = strings.exceptionTier2Badge,
                        description = strings.exceptionTier2Desc,
                        probabilityText = formatChancePercent(tier2Prob),
                        ratioHint = if (strings.isEn) {
                            "Weight: avg regular (${"%.4f".format(rules.regularAverageWeight)})"
                        } else {
                            "Trọng số: trung bình thường (${"%.4f".format(rules.regularAverageWeight)})"
                        },
                        icon = Icons.Rounded.AutoAwesome,
                        accent = ExceptionTier2MilkTea,
                        selected = song.leastPlayedExceptionTier == LeastPlayedExceptionTier.REGULAR_AVERAGE,
                        onClick = {
                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            tideController.ignitePlankton(boxWPx * 0.52f, boxHPx * 0.58f)
                            controller.setLeastPlayedExceptionTier(song, LeastPlayedExceptionTier.REGULAR_AVERAGE)
                        },
                    )
                }

                // 8. Tier 3 — Peak Exception (`min views`, legacy 1.0) — Cobalt Blue (Xanh cô-ban)
                item(key = "tier-3") {
                    ExceptionTierGlassCard(
                        title = strings.exceptionTier3Title,
                        badge = strings.exceptionTier3Badge,
                        description = strings.exceptionTier3Desc,
                        probabilityText = formatChancePercent(tier3Prob),
                        ratioHint = if (strings.isEn) "Weight: 1.0000 (equal to min views)" else "Trọng số: 1.0000 (ngang min views)",
                        icon = Icons.Rounded.Bolt,
                        accent = ExceptionTier3Cobalt,
                        selected = song.leastPlayedExceptionTier == LeastPlayedExceptionTier.MIN_VIEWS,
                        onClick = {
                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            tideController.ignitePlankton(boxWPx * 0.66f, boxHPx * 0.72f)
                            controller.setLeastPlayedExceptionTier(song, LeastPlayedExceptionTier.MIN_VIEWS)
                        },
                    )
                }

                // 9. Turn off exception / return to regular song
                item(key = "tier-off") {
                    val isOff = !song.isLeastPlayedException
                    Surface(
                        onClick = {
                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            controller.setLeastPlayedExceptionTier(song, LeastPlayedExceptionTier.NONE)
                        },
                        shape = RoundedCornerShape(16.dp),
                        color = if (isOff) BioGlassFillDeep else Color(0x52030E1D),
                        border = BorderStroke(
                            width = if (isOff) 1.2.dp else 0.85.dp,
                            color = if (isOff) BioMistSecondary.copy(alpha = 0.55f) else BioGlassBorder,
                        ),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 14.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.DoNotDisturbOff,
                                contentDescription = null,
                                tint = if (isOff) BioFoamPrimary else BioMistSecondary,
                                modifier = Modifier.size(18.dp),
                            )
                            Spacer(Modifier.width(10.dp))
                            Text(
                                text = if (isOff) strings.exceptionTierNoneLabel else strings.disableExceptionAction,
                                style = MaterialTheme.typography.labelLarge,
                                color = if (isOff) BioFoamPrimary else BioMistSecondary,
                                modifier = Modifier.weight(1f),
                            )
                            Text(
                                text = if (regularProb <= 0.0) {
                                    if (strings.isEn) "Blocked" else "Bị chặn"
                                } else {
                                    formatChancePercent(regularProb)
                                },
                                style = MaterialTheme.typography.labelMedium.copy(fontFeatureSettings = "tnum"),
                                color = BioSubtleTertiary,
                            )
                        }
                    }
                }

                // 10. All exception songs currently in the library (quick inline T1/T2/T3 switcher)
                if (allExceptionSongs.isNotEmpty()) {
                    item(key = "other-exceptions-header") {
                        Text(
                            text = "${strings.exceptionSongsInLibrary} (${allExceptionSongs.size})",
                            style = MaterialTheme.typography.labelSmall,
                            color = BioElectric,
                            letterSpacing = 1.6.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier.padding(start = 4.dp, top = 8.dp, bottom = 2.dp),
                        )
                    }
                    items(allExceptionSongs, key = { "exc-${it.id}" }) { excSong ->
                        val isFocused = excSong.id == song.id
                        Surface(
                            onClick = { onSelectOtherSong(excSong) },
                            shape = RoundedCornerShape(16.dp),
                            color = if (isFocused) Color(0x9607223C) else BioGlassFill,
                            border = BorderStroke(
                                width = if (isFocused) 1.15.dp else 0.8.dp,
                                color = if (isFocused) BioElectric.copy(alpha = 0.65f) else BioGlassBorder,
                            ),
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        text = excSong.title,
                                        style = MaterialTheme.typography.bodyMedium,
                                        fontWeight = if (isFocused) FontWeight.Bold else FontWeight.Medium,
                                        color = BioFoamPrimary,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    Text(
                                        text = "${strings.viewsCount(excSong.playCount)} · ${formatChancePercent(rules.selectionProbability(excSong))}",
                                        style = MaterialTheme.typography.bodySmall.copy(fontFeatureSettings = "tnum"),
                                        color = BioSubtleTertiary,
                                        maxLines = 1,
                                    )
                                }
                                Spacer(Modifier.width(8.dp))
                                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                    MiniTierPill(
                                        label = "T1",
                                        active = excSong.leastPlayedExceptionTier == LeastPlayedExceptionTier.MIN_PLUS_ONE,
                                        accent = ExceptionTier1Amber,
                                        onClick = {
                                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                            controller.setLeastPlayedExceptionTier(excSong, LeastPlayedExceptionTier.MIN_PLUS_ONE)
                                        },
                                    )
                                    MiniTierPill(
                                        label = "T2",
                                        active = excSong.leastPlayedExceptionTier == LeastPlayedExceptionTier.REGULAR_AVERAGE,
                                        accent = ExceptionTier2MilkTea,
                                        onClick = {
                                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                            controller.setLeastPlayedExceptionTier(excSong, LeastPlayedExceptionTier.REGULAR_AVERAGE)
                                        },
                                    )
                                    MiniTierPill(
                                        label = "T3",
                                        active = excSong.leastPlayedExceptionTier == LeastPlayedExceptionTier.MIN_VIEWS,
                                        accent = ExceptionTier3Cobalt,
                                        onClick = {
                                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                            controller.setLeastPlayedExceptionTier(excSong, LeastPlayedExceptionTier.MIN_VIEWS)
                                        },
                                    )
                                    Box(
                                        modifier = Modifier
                                            .size(28.dp)
                                            .clip(CircleShape)
                                            .background(Color(0x22FFFFFF))
                                            .clickable {
                                                haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                                controller.setLeastPlayedExceptionTier(excSong, LeastPlayedExceptionTier.NONE)
                                            },
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Icon(
                                            Icons.Rounded.Close,
                                            contentDescription = strings.off,
                                            tint = BioMistSecondary,
                                            modifier = Modifier.size(14.dp),
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun OceanShoreGlassPill(
    icon: ImageVector,
    label: String,
    accent: Color,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(999.dp),
        color = BioGlassFill,
        border = BorderStroke(1.dp, accent.copy(alpha = 0.42f)),
        modifier = modifier,
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(7.dp),
        ) {
            Icon(icon, contentDescription = null, tint = accent, modifier = Modifier.size(15.dp))
            Text(
                text = label,
                style = MaterialTheme.typography.labelMedium,
                color = BioFoamPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun ExceptionTierGlassCard(
    title: String,
    badge: String,
    description: String,
    probabilityText: String,
    ratioHint: String,
    icon: ImageVector,
    accent: Color,
    badgeAccent: Color = accent,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val borderColor by animateColorAsState(
        targetValue = if (selected) accent.copy(alpha = 0.88f) else BioGlassBorder,
        animationSpec = tween(220),
        label = "tierBorder",
    )
    val fillColor by animateColorAsState(
        targetValue = if (selected) Color(0x9A072440) else BioGlassFill,
        animationSpec = tween(220),
        label = "tierFill",
    )

    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(20.dp),
        color = fillColor,
        border = BorderStroke(if (selected) 1.5.dp else 1.dp, borderColor),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(
                    modifier = Modifier
                        .size(40.dp)
                        .clip(RoundedCornerShape(14.dp))
                        .background(accent.copy(alpha = if (selected) 0.24f else 0.14f))
                        .border(1.dp, accent.copy(alpha = if (selected) 0.70f else 0.36f), RoundedCornerShape(14.dp)),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(icon, contentDescription = null, tint = accent, modifier = Modifier.size(20.dp))
                }
                Spacer(Modifier.width(12.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = title,
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold,
                        color = accent,
                    )
                    Spacer(Modifier.height(2.dp))
                    Text(
                        text = badge,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Bold,
                        letterSpacing = 1.1.sp,
                        color = badgeAccent.copy(alpha = 0.86f),
                    )
                }
                if (selected) {
                    Icon(
                        Icons.Rounded.CheckCircle,
                        contentDescription = null,
                        tint = accent,
                        modifier = Modifier.size(22.dp),
                    )
                }
            }
            Spacer(Modifier.height(10.dp))
            Text(
                text = description,
                style = MaterialTheme.typography.bodySmall,
                lineHeight = 17.sp,
                color = BioMistSecondary,
            )
            Spacer(Modifier.height(10.dp))
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = ratioHint,
                    fontSize = 11.sp,
                    color = BioSubtleTertiary,
                    style = MaterialTheme.typography.bodySmall.copy(fontFeatureSettings = "tnum"),
                )
                Surface(
                    shape = RoundedCornerShape(999.dp),
                    color = accent.copy(alpha = 0.16f),
                    border = BorderStroke(0.8.dp, accent.copy(alpha = 0.45f)),
                ) {
                    Text(
                        text = probabilityText,
                        style = MaterialTheme.typography.labelMedium.copy(fontFeatureSettings = "tnum"),
                        color = accent,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 3.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun MiniTierPill(
    label: String,
    active: Boolean,
    accent: Color,
    onClick: () -> Unit,
) {
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(999.dp))
            .background(if (active) accent.copy(alpha = 0.24f) else Color(0x18FFFFFF))
            .border(
                width = if (active) 1.1.dp else 0.7.dp,
                color = if (active) accent.copy(alpha = 0.80f) else Color(0x28FFFFFF),
                shape = RoundedCornerShape(999.dp),
            )
            .clickable(onClick = onClick)
            .padding(horizontal = 8.dp, vertical = 4.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            fontSize = 11.sp,
            fontWeight = if (active) FontWeight.Bold else FontWeight.Medium,
            color = if (active) accent else BioMistSecondary,
        )
    }
}

private fun formatChancePercent(probability: Double): String {
    val pct = (probability * 100.0).coerceIn(0.0, 100.0)
    return when {
        pct >= 1.0 -> "${"%.2f".format(pct)}%"
        pct >= 0.01 -> "${"%.3f".format(pct)}%"
        else -> "${"%.4f".format(pct)}%"
    }
}
