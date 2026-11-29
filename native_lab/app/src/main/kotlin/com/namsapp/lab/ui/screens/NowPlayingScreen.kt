package com.namsapp.lab.ui.screens

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.AutoMode
import androidx.compose.material.icons.rounded.Bedtime
import androidx.compose.material.icons.rounded.Bolt
import androidx.compose.material.icons.rounded.BookmarkAdd
import androidx.compose.material.icons.rounded.BookmarkAdded
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Cyclone
import androidx.compose.material.icons.rounded.DoNotDisturbOn
import androidx.compose.material.icons.rounded.FastForward
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Groups
import androidx.compose.material.icons.rounded.Hearing
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.LockOpen
import androidx.compose.material.icons.rounded.Lyrics
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Repeat
import androidx.compose.material.icons.rounded.RepeatOne
import androidx.compose.material.icons.rounded.Sensors
import androidx.compose.material.icons.rounded.Shuffle
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.SkipPrevious
import androidx.compose.material.icons.rounded.SpatialAudio
import androidx.compose.material.icons.rounded.SpatialAudioOff
import androidx.compose.material.icons.rounded.Speaker
import androidx.compose.material.icons.rounded.SpeakerGroup
import androidx.compose.material.icons.rounded.Stadium
import androidx.compose.material.icons.rounded.SurroundSound
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.rounded.Water
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.changedToDown
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.example.eight_d_pulse_player.FszScene
import com.example.eight_d_pulse_player.SpatialCarSeat
import com.example.eight_d_pulse_player.SpatialLiveRoomPreset
import com.example.eight_d_pulse_player.SpatialLiveTonePreset
import com.example.eight_d_pulse_player.SpatialOutputProfile
import com.example.eight_d_pulse_player.SpatialPatternKind
import com.namsapp.lab.audio.MusicController
import com.namsapp.lab.audio.MusicUiState
import com.namsapp.lab.domain.AppSettings
import com.namsapp.lab.domain.FszDirectorTelemetry
import com.namsapp.lab.domain.LIVE_SPACE_MAX_SPEED
import com.namsapp.lab.domain.LIVE_SPACE_MIN_SPEED
import com.namsapp.lab.domain.LeastPlayedRules
import com.namsapp.lab.domain.LyricLine
import com.namsapp.lab.domain.RepeatMode
import com.namsapp.lab.domain.ShuffleMode
import com.namsapp.lab.domain.Song
import com.namsapp.lab.domain.activeLyricLineIndex
import com.namsapp.lab.ui.components.AudioTelemetryDiagnosticCard
import com.namsapp.lab.ui.components.NamsChoiceChip
import com.namsapp.lab.ui.components.NamsDropdownMenu
import com.namsapp.lab.ui.components.NamsModalBottomSheet
import com.namsapp.lab.ui.components.NamsSheetContainer
import com.namsapp.lab.ui.components.NamsSlider
import com.namsapp.lab.ui.components.ShuffleModeBottomSheet
import com.namsapp.lab.ui.components.SongTagsBottomSheet
import com.namsapp.lab.ui.components.formatDurationPadded
import com.namsapp.lab.ui.components.namsSegmentedButtonColors
import com.namsapp.lab.ui.ocean.OceanEyeNativeBackground
import com.namsapp.lab.ui.ocean.OceanEyeNativeController
import com.namsapp.lab.ui.theme.NamsDarkOceanTheme
import com.namsapp.lab.ui.theme.NamsStrings
import com.namsapp.lab.ui.theme.OceanAqua
import com.namsapp.lab.ui.theme.OceanDeep
import com.namsapp.lab.ui.theme.OceanMint
import com.namsapp.lab.ui.theme.OceanRaised
import com.namsapp.lab.ui.theme.exceptionTierColor
import com.namsapp.lab.ui.theme.namsButtonColors
import com.namsapp.lab.ui.theme.namsTextButtonColors
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.StateFlow
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.roundToInt

/**
 * 1:1 Native Android port of `NowPlayingScreen` (`lib/presentation/now_playing_screen.dart`).
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)
@Composable
fun NowPlayingScreen(
    uiState: MusicUiState,
    controller: MusicController,
    strings: NamsStrings,
    isTopRoute: Boolean = true,
    routeSettled: Boolean = true,
    onBack: () -> Unit,
    onOpenLyrics: () -> Unit,
    onOpenQueue: () -> Unit,
    onOpenNamsIdea: () -> Unit,
    onOpenMoodShuffle: () -> Unit,
    onOpenExceptionTiers: (Song) -> Unit = {},
    onSetRingtone: (Song, Boolean) -> Unit,
) {
    val song = uiState.currentSong
    val settings = uiState.settings
    val eff = uiState.effectiveConfig
    val haptics = LocalHapticFeedback.current
    val eyeController = remember { OceanEyeNativeController() }

    var scrubbing by remember { mutableStateOf(false) }
    var showTelemetrySheet by remember { mutableStateOf(false) }
    var showShuffleSheet by remember { mutableStateOf(false) }
    var showSleepSheet by remember { mutableStateOf(false) }
    var showEightDSheet by remember { mutableStateOf(false) }
    var showSpaceSheet by remember { mutableStateOf(false) }
    var showFszDeckSheet by remember { mutableStateOf(false) }
    var showTagSheet by remember { mutableStateOf(false) }
    var showClearPresetDialog by remember { mutableStateOf(false) }
    var overflowMenu by remember { mutableStateOf(false) }

    val modalOpen = showTelemetrySheet || showShuffleSheet || showSleepSheet ||
        showEightDSheet || showSpaceSheet || showFszDeckSheet || showTagSheet || showClearPresetDialog

    val durationMs = uiState.durationMs.coerceAtLeast(song?.durationMs ?: 1L).coerceAtLeast(1L)

    val leastPlayedProb = remember(song, uiState.songs, uiState.shuffleMode, uiState.selectedMoods, settings.leastPlayedMaxGap) {
        if (song != null && uiState.shuffleMode.isLeastPlayed) {
            LeastPlayedRules(
                uiState.songs,
                moods = if (uiState.shuffleMode.requiresMoods) uiState.selectedMoods else emptySet(),
                maxGap = settings.leastPlayedMaxGap,
            ).selectionProbability(song)
        } else {
            -1.0
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF030C18))
            // Mirror Flutter `Listener(behavior: HitTestBehavior.translucent, onPointerDown: eye.triggerTap)`!
            .pointerInput(Unit) {
                awaitPointerEventScope {
                    while (true) {
                        val event = awaitPointerEvent(PointerEventPass.Initial)
                        val down = event.changes.firstOrNull { it.changedToDown() }
                        if (down != null) {
                            if (eyeController.triggerTap(down.position)) {
                                haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            }
                        }
                    }
                }
            },
    ) {
        // 1. Exact 1:1 Ocean Eye Demo Background (with merged ambient + bottom readability scrim bitmap)
        OceanEyeNativeBackground(
            retainVideo = isTopRoute && uiState.appForeground && settings.animatedBackgroundEnabled,
            animate = isTopRoute && uiState.appForeground && settings.animatedBackgroundEnabled && uiState.isPlaying && !modalOpen && !scrubbing,
            screenLive = isTopRoute && uiState.appForeground,
            routeSettled = routeSettled,
            includeBottomScrim = true,
            controller = eyeController,
            modifier = Modifier.fillMaxSize(),
        )

        if (song == null) {
            Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text(strings.noSongSelected, color = Color(0xDCE6F8FF))
            }
            return@Box
        }

        Column(
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .navigationBarsPadding(),
        ) {
            // 3. Clean transparent Center-Aligned AppBar matching `nam.apk` 1:1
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
                        tint = Color(0xCCE0F4FF),
                    )
                }
                Text(
                    text = strings.nowPlaying.uppercase(),
                    color = Color(0xDCE6F8FF),
                    fontSize = 14.5.sp,
                    fontWeight = FontWeight.Medium,
                    letterSpacing = 2.6.sp,
                    maxLines = 1,
                    modifier = Modifier.align(Alignment.Center),
                )
                Row(
                    modifier = Modifier.align(Alignment.CenterEnd),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    IconButton(onClick = onOpenLyrics) {
                        Icon(
                            Icons.Rounded.Lyrics,
                            contentDescription = strings.lyrics,
                            tint = Color(0xCCE0F4FF),
                        )
                    }
                    IconButton(onClick = { showSleepSheet = true }) {
                        Icon(
                            Icons.Rounded.Bedtime,
                            contentDescription = strings.sleepTimer,
                            tint = if (uiState.sleepRemainingSeconds != null || uiState.sleepAtTrackEnd) {
                                OceanAqua
                            } else {
                                Color(0xCCE0F4FF)
                            },
                        )
                    }
                    Box {
                        IconButton(onClick = { overflowMenu = true }) {
                            Icon(
                                Icons.Rounded.MoreVert,
                                contentDescription = "Options",
                                tint = Color(0xCCE0F4FF),
                            )
                        }
                        NamsDarkOceanTheme {
                            NamsDropdownMenu(
                                expanded = overflowMenu,
                                onDismissRequest = { overflowMenu = false },
                            ) {
                                val menuTextColor = MaterialTheme.colorScheme.onSurface
                                DropdownMenuItem(
                                    text = { Text(strings.setRingtone, color = menuTextColor) },
                                    onClick = { overflowMenu = false; onSetRingtone(song, false) },
                                )
                                DropdownMenuItem(
                                    text = { Text(strings.setAlarm, color = menuTextColor) },
                                    onClick = { overflowMenu = false; onSetRingtone(song, true) },
                                )
                                DropdownMenuItem(
                                    text = { Text(if (strings.isEn) "Test drifting plastic bag" else "Thử hiệu ứng bịch nilon", color = menuTextColor) },
                                    onClick = {
                                        overflowMenu = false
                                        eyeController.triggerTrashNow()
                                    },
                                )
                                DropdownMenuItem(
                                    text = { Text(if (strings.isEn) "Offload / RAM diagnostics" else "Chẩn đoán Offload / RAM", color = menuTextColor) },
                                    onClick = {
                                        overflowMenu = false
                                        showTelemetrySheet = true
                                    },
                                )
                            }
                        }
                    }
                }
            }

            // 4. Open Ocean Eye breathing space (`Expanded`)
            Spacer(modifier = Modifier.weight(1f))

            // 5. Lower deck (`padding: horizontal 28dp`, exact `now_playing_screen.dart` lines 371-701)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 28.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(
                    text = song.title,
                    style = MaterialTheme.typography.headlineSmall,
                    color = Color(0xF5F0FAFF),
                    letterSpacing = 0.25.sp,
                    textAlign = TextAlign.Center,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                Spacer(Modifier.height(5.dp))
                Text(
                    text = song.artist,
                    style = MaterialTheme.typography.titleMedium,
                    color = Color(0xC2CBE8F6),
                    fontWeight = FontWeight.Normal,
                    textAlign = TextAlign.Center,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Spacer(Modifier.height(4.dp))
                Text(
                    text = if (leastPlayedProb >= 0.0) {
                        "${strings.viewsCount(song.playCount)} · ${strings.leastPlayedChance("${"%.4f".format(leastPlayedProb * 100.0)}%")}"
                    } else {
                        strings.viewsCount(song.playCount)
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = Color(0x88A6CADE),
                    textAlign = TextAlign.Center,
                )
                Spacer(Modifier.height(12.dp))

                // Horizontal frosted-glass pill chip strip (Exception + Mood tags with X + Add tag)
                Row(
                    modifier = Modifier
                        .height(36.dp)
                        .horizontalScroll(rememberScrollState()),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    FrostedPillChip(
                        label = strings.exceptionChipLabel(song.leastPlayedExceptionTier),
                        selected = song.isLeastPlayedException,
                        accentColor = exceptionTierColor(song.leastPlayedExceptionTier, isDark = true),
                        leadingIcon = Icons.Rounded.DoNotDisturbOn,
                        onClick = { controller.toggleLeastPlayedException(song) },
                        onLongClick = {
                            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                            onOpenExceptionTiers(song)
                        },
                    )
                    song.moodTags.forEach { tagName ->
                        FrostedPillChip(
                            label = tagName,
                            selected = false,
                            trailingClose = true,
                            onClick = null,
                            onCloseClick = { controller.toggleSongSingleTag(song, tagName) },
                        )
                    }
                    FrostedPillChip(
                        label = strings.addTag,
                        selected = false,
                        leadingIcon = Icons.Rounded.Add,
                        onClick = { showTagSheet = true },
                    )
                }

                Spacer(Modifier.height(14.dp))

                // Isolated leaf progress deck: slider reads position only in Draw phase, mm:ss recomposes at 1Hz
                NowPlayingProgressDeck(
                    durationMs = durationMs,
                    displayDurationMs = song.durationMs,
                    positionMsFlow = controller.positionMs,
                    onScrubbingChanged = { scrubbing = it },
                    onSeek = { controller.seekTo(it) },
                )

                Spacer(Modifier.height(4.dp))

                // Playback controls row (Repeat | Prev | LiquidOceanPlayButton 72dp | Next | NamsIdea Bookmark)
                val presetMatches = remember(song, settings) {
                    controller.currentSongSpatialPresetMatchesSettings()
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceEvenly,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(modifier = Modifier.size(44.dp), contentAlignment = Alignment.Center) {
                        IconButton(onClick = { controller.cycleRepeatMode() }) {
                            RepeatModeIcon(mode = settings.repeatMode)
                        }
                    }
                    IconButton(onClick = { controller.previous() }) {
                        Icon(
                            Icons.Rounded.SkipPrevious,
                            contentDescription = "Previous",
                            tint = Color(0xE8E8F8FF),
                            modifier = Modifier.size(34.dp),
                        )
                    }
                    LiquidOceanPlayButton(
                        isPlaying = uiState.isPlaying,
                        onClick = { controller.togglePlayPause() },
                    )
                    IconButton(onClick = { controller.next() }) {
                        Icon(
                            Icons.Rounded.SkipNext,
                            contentDescription = "Next",
                            tint = Color(0xE8E8F8FF),
                            modifier = Modifier.size(34.dp),
                        )
                    }
                    Box(
                        modifier = Modifier
                            .size(44.dp)
                            .clip(CircleShape)
                            .combinedClickable(
                                onClick = onOpenNamsIdea,
                                onLongClick = {
                                    if (song.hasSpatialPreset) {
                                        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                        showClearPresetDialog = true
                                    }
                                },
                            ),
                        contentAlignment = Alignment.Center,
                    ) {
                        SongPresetBookmarkIcon(
                            hasPreset = song.hasSpatialPreset,
                            matchesSettings = presetMatches,
                        )
                    }
                }

                Spacer(Modifier.height(4.dp))

                // Side-by-side 8D & SPACE frosted pill buttons (tap toggle, long-press tuning sheet!)
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    SpatialModePillButton(
                        enabled = eff.eightDEnabled,
                        title = strings.eightDShort,
                        activeSubtitle = strings.spatialPatternLabel(eff.spatialPattern).uppercase(),
                        icon = if (eff.eightDEnabled) Icons.Rounded.SpatialAudio else Icons.Rounded.SpatialAudioOff,
                        activeColor = OceanAqua,
                        onTap = {
                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            controller.toggleEightD()
                        },
                        onLongPress = {
                            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                            showEightDSheet = true
                        },
                        modifier = Modifier.weight(1f),
                    )
                    SpatialModePillButton(
                        enabled = eff.liveSpaceEnabled,
                        title = strings.spaceLabel,
                        activeSubtitle = strings.liveSpacePresetLabel(eff.liveSpacePreset, compact = true).uppercase(),
                        icon = Icons.Rounded.Stadium,
                        activeColor = Color(0xFF48DFC8),
                        onTap = {
                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            controller.toggleLiveSpace()
                        },
                        onLongPress = {
                            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                            showSpaceSheet = true
                        },
                        modifier = Modifier.weight(1f),
                    )
                }

                Spacer(Modifier.height(8.dp))

                // Bottom row: Shuffle | Centered 64dp live Lyric preview | Queue (Dolphin Reef)
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    IconButton(onClick = { showShuffleSheet = true }) {
                        Icon(
                            Icons.Rounded.Shuffle,
                            contentDescription = strings.shuffleMode,
                            tint = if (uiState.shuffleMode != ShuffleMode.OFF) OceanAqua else Color(0xB8C6E4F4),
                        )
                    }
                    NowPlayingLyricPreview(
                        lyrics = uiState.lyrics,
                        positionMsFlow = controller.positionMs,
                        emptyLabel = strings.lyricsNotFound,
                        onClick = onOpenLyrics,
                        modifier = Modifier
                            .weight(1f)
                            .height(64.dp),
                    )
                    IconButton(onClick = onOpenQueue) {
                        Icon(
                            Icons.AutoMirrored.Rounded.QueueMusic,
                            contentDescription = strings.queue,
                            tint = Color(0xB8C6E4F4),
                        )
                    }
                }
                Spacer(Modifier.height(20.dp))
            }
        }
    }

    // ---- Modal Sheets & Dialogs (All cohesive Dark Ocean over Ocean Eye) ----

    if (showSleepSheet) {
        NamsModalBottomSheet(onDismissRequest = { showSleepSheet = false }) {
            NamsDarkOceanTheme {
                NamsSheetContainer {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .navigationBarsPadding()
                            .padding(top = 4.dp, bottom = 18.dp),
                    ) {
                        SleepOptionRow(strings.timer15Minutes) { controller.setSleepTimerMinutes(15); showSleepSheet = false }
                        SleepOptionRow(strings.timer30Minutes) { controller.setSleepTimerMinutes(30); showSleepSheet = false }
                        SleepOptionRow(strings.timer60Minutes) { controller.setSleepTimerMinutes(60); showSleepSheet = false }
                        SleepOptionRow(strings.atTrackEnd) { controller.setSleepAtTrackEnd(true); showSleepSheet = false }
                        SleepOptionRow(strings.cancelTimer) { controller.cancelSleepTimer(); showSleepSheet = false }
                    }
                }
            }
        }
    }

    if (showShuffleSheet) {
        ShuffleModeBottomSheet(
            currentMode = uiState.shuffleMode,
            strings = strings,
            onSelectMode = { mode -> controller.setShuffleMode(mode) },
            onOpenMoodShuffleScreen = onOpenMoodShuffle,
            onDismiss = { showShuffleSheet = false },
            forceDarkOcean = true,
        )
    }

    if (showTagSheet && song != null) {
        SongTagsBottomSheet(
            song = song,
            allTags = uiState.tags,
            strings = strings,
            controller = controller,
            onDismiss = { showTagSheet = false },
            forceDarkOcean = true,
        )
    }

    if (showClearPresetDialog && song != null) {
        NamsDarkOceanTheme {
            AlertDialog(
                onDismissRequest = { showClearPresetDialog = false },
                containerColor = OceanRaised,
                title = { Text(strings.clearPresetTitle) },
                text = { Text(strings.clearPresetConfirmation(song.title)) },
                confirmButton = {
                    Button(
                        colors = namsButtonColors(),
                        onClick = {
                            controller.saveSongSpatialPreset(song.id, null)
                            showClearPresetDialog = false
                        },
                    ) { Text(strings.delete) }
                },
                dismissButton = {
                    TextButton(
                        onClick = { showClearPresetDialog = false },
                        colors = namsTextButtonColors(isDark = true),
                    ) { Text(strings.cancel) }
                },
            )
        }
    }

    if (showEightDSheet) {
        EightDTuningBottomSheet(
            initialSettings = settings,
            controller = controller,
            strings = strings,
            fszDeckOpen = showFszDeckSheet,
            onOpenFszDeck = { showFszDeckSheet = true },
            onDismiss = { showEightDSheet = false },
        )
    }

    if (showSpaceSheet) {
        SpaceTuningBottomSheet(
            initialSettings = settings,
            controller = controller,
            strings = strings,
            onDismiss = { showSpaceSheet = false },
        )
    }

    if (showFszDeckSheet) {
        FszDirectorDeckBottomSheet(
            controller = controller,
            onDismiss = { showFszDeckSheet = false },
        )
    }

    if (showTelemetrySheet) {
        LaunchedEffect(Unit) { controller.refreshAudioTelemetry() }
        val telemetry by controller.audioTelemetry.collectAsState()
        NamsModalBottomSheet(onDismissRequest = { showTelemetrySheet = false }) {
            NamsDarkOceanTheme {
                NamsSheetContainer {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .navigationBarsPadding()
                            .padding(horizontal = 16.dp, vertical = 12.dp),
                    ) {
                        AudioTelemetryDiagnosticCard(
                            telemetry = telemetry,
                            strings = strings,
                            animatedBackgroundEnabled = settings.animatedBackgroundEnabled,
                        )
                        Spacer(Modifier.height(16.dp))
                    }
                }
            }
        }
    }
}

@Composable
private fun SleepOptionRow(label: String, onClick: () -> Unit) {
    ListItem(
        colors = ListItemDefaults.colors(
            containerColor = Color.Transparent,
            headlineColor = MaterialTheme.colorScheme.onSurface,
        ),
        headlineContent = { Text(label) },
        modifier = Modifier.fillMaxWidth().clickable(onClick = onClick),
    )
}

@Composable
private fun RepeatModeIcon(mode: RepeatMode) {
    val color = if (mode == RepeatMode.OFF) Color(0xB8C6E4F4) else OceanAqua
    val icon = if (mode == RepeatMode.ONCE) Icons.Rounded.RepeatOne else Icons.Rounded.Repeat
    Box(contentAlignment = Alignment.Center) {
        Icon(icon, contentDescription = "Repeat", tint = color)
        if (mode == RepeatMode.FOREVER) {
            Text(
                text = "∞",
                color = color,
                fontSize = 11.sp,
                fontWeight = FontWeight.Bold,
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .offset(x = 5.dp, y = (-6).dp),
            )
        }
    }
}

@Composable
private fun SongPresetBookmarkIcon(
    hasPreset: Boolean,
    matchesSettings: Boolean,
) {
    if (!hasPreset) {
        Icon(
            Icons.Rounded.BookmarkAdd,
            contentDescription = "NamsIdea",
            tint = Color(0xB8C6E4F4),
        )
        return
    }
    Box(contentAlignment = Alignment.Center) {
        Icon(
            imageVector = if (matchesSettings) Icons.Rounded.BookmarkAdded else Icons.Rounded.BookmarkAdd,
            contentDescription = "NamsIdea",
            tint = OceanAqua,
        )
        if (!matchesSettings) {
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .offset(x = 3.dp, y = (-3).dp)
                    .size(7.dp)
                    .clip(CircleShape)
                    .background(OceanAqua),
            )
        }
    }
}

@Composable
private fun NowPlayingProgressDeck(
    durationMs: Long,
    displayDurationMs: Long,
    positionMsFlow: StateFlow<Long>,
    onScrubbingChanged: (Boolean) -> Unit,
    onSeek: (Long) -> Unit,
) {
    val livePosState = positionMsFlow.collectAsState()
    var scrubbing by remember { mutableStateOf(false) }
    var scrubValue by remember { mutableFloatStateOf(0f) }
    var scrubHoldTargetMs by remember { mutableStateOf<Long?>(null) }
    var scrubHoldUntilMs by remember { mutableLongStateOf(0L) }

    fun effectivePositionMs(): Long {
        if (scrubbing) return (scrubValue * durationMs).toLong().coerceIn(0L, durationMs)
        val live = livePosState.value
        val hold = scrubHoldTargetMs
        if (hold != null) {
            val nowMs = android.os.SystemClock.elapsedRealtime()
            if (nowMs < scrubHoldUntilMs && abs(live - hold) > 1500L) {
                return hold
            }
            scrubHoldTargetMs = null
        }
        return live.coerceIn(0L, durationMs)
    }

    // Recompose elapsed mm:ss label at most once per second (or smoothly while dragging)
    val shownElapsedSeconds by remember(durationMs) {
        derivedStateOf { effectivePositionMs() / 1000L }
    }
    val totalDurationText = remember(displayDurationMs) { formatDurationPadded(displayDurationMs) }

    BioluminescentSlider(
        progressProvider = {
            if (scrubbing) scrubValue else (effectivePositionMs().toFloat() / durationMs.toFloat()).coerceIn(0f, 1f)
        },
        onValueChange = {
            if (!scrubbing) {
                scrubbing = true
                onScrubbingChanged(true)
            }
            scrubValue = it
        },
        onValueChangeFinished = {
            val targetMs = (scrubValue * durationMs).toLong().coerceIn(0L, durationMs)
            scrubHoldTargetMs = targetMs
            scrubHoldUntilMs = android.os.SystemClock.elapsedRealtime() + 1500L
            onSeek(targetMs)
            scrubbing = false
            onScrubbingChanged(false)
        },
    )
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(
            text = formatDurationPadded(shownElapsedSeconds * 1000L),
            style = MaterialTheme.typography.bodySmall.copy(fontFeatureSettings = "tnum"),
            color = Color(0xB8C6E6F6),
        )
        Text(
            text = totalDurationText,
            style = MaterialTheme.typography.bodySmall.copy(fontFeatureSettings = "tnum"),
            color = Color(0xB8C6E6F6),
        )
    }
}

@Composable
private fun NowPlayingLyricPreview(
    lyrics: List<LyricLine>,
    positionMsFlow: StateFlow<Long>,
    emptyLabel: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Box(
        modifier = modifier
            .clip(RoundedCornerShape(12.dp))
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        if (lyrics.isEmpty()) {
            Text(
                text = emptyLabel,
                style = MaterialTheme.typography.bodySmall,
                color = Color(0x99B4D6E8),
                textAlign = TextAlign.Center,
            )
        } else {
            val posState = positionMsFlow.collectAsState()
            val activeLineText by remember(lyrics) {
                derivedStateOf {
                    val idx = activeLyricLineIndex(lyrics, posState.value).coerceAtLeast(0)
                    lyrics.getOrNull(idx)?.text.orEmpty().ifBlank { "♪" }
                }
            }
            Text(
                text = activeLineText,
                style = MaterialTheme.typography.titleMedium,
                color = Color(0xEBEDF9FF),
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/**
 * Exact 1:1 port of `_LiquidOceanPlayButton` (`72x72dp`, radial 4-stop cyan orb `radius: 0.92`,
 * elliptical specular white glass crest on top, dual cyan + deep-blue radial blooms).
 */
@Composable
private fun LiquidOceanPlayButton(
    isPlaying: Boolean,
    onClick: () -> Unit,
) {
    val density = androidx.compose.ui.platform.LocalDensity.current
    val buttonPx = with(density) { 72.dp.toPx() }
    val glowProgress by animateFloatAsState(
        targetValue = if (isPlaying) 1f else 0.45f,
        animationSpec = tween(320),
        label = "playGlow",
    )
    val orbBrush = remember(buttonPx) {
        Brush.radialGradient(
            0.00f to Color(0xFF8CFBF2),
            0.42f to Color(0xFF43E0D3),
            0.82f to Color(0xFF1898AA),
            1.00f to Color(0xFF0C5A70),
            center = Offset(0.36f * buttonPx, 0.32f * buttonPx),
            radius = 0.92f * buttonPx,
        )
    }
    val highlightBrush = remember {
        Brush.verticalGradient(listOf(Color(0x58FFFFFF), Color(0x00FFFFFF)))
    }
    Box(
        modifier = Modifier
            .size(72.dp)
            .drawWithCache {
                val baseR1 = size.width * 0.84f
                val bloom1Brush = Brush.radialGradient(
                    0.00f to Color(0xFF42E6DA).copy(alpha = 0.36f),
                    0.55f to Color(0xFF42E6DA).copy(alpha = 0.14f),
                    1.00f to Color.Transparent,
                    center = Offset.Zero,
                    radius = baseR1,
                )
                val deepOffsetY = 6.dp.toPx()
                val bloomR2 = size.width * 0.66f
                val bloom2Brush = Brush.radialGradient(
                    0.00f to Color(0xFF148CB8).copy(alpha = 0.28f),
                    0.60f to Color(0xFF148CB8).copy(alpha = 0.10f),
                    1.00f to Color.Transparent,
                    center = Offset(size.width * 0.5f, size.height * 0.5f + deepOffsetY),
                    radius = bloomR2,
                )
                onDrawBehind {
                    val gp = glowProgress
                    val scale1 = (0.64f + 0.20f * gp) / 0.84f
                    withTransform({
                        translate(left = center.x, top = center.y)
                        scale(scaleX = scale1, scaleY = scale1, pivot = Offset.Zero)
                    }) {
                        drawCircle(
                            brush = bloom1Brush,
                            radius = baseR1,
                            center = Offset.Zero,
                            alpha = gp,
                        )
                    }
                    val deepCenter = Offset(center.x, center.y + deepOffsetY)
                    drawCircle(
                        brush = bloom2Brush,
                        radius = bloomR2,
                        center = deepCenter,
                        alpha = gp,
                    )
                }
            }
            .clip(CircleShape)
            .background(orbBrush)
            .border(1.dp, Color(0x88C8FCFF), CircleShape)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        // Specular top glass highlight matching Flutter's `44 x 16` elliptical crest at `Alignment(0, -0.74)`
        Box(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .padding(top = 6.dp)
                .width(44.dp)
                .height(16.dp)
                .clip(RoundedCornerShape(50))
                .background(highlightBrush),
        )
        Icon(
            imageVector = if (isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
            contentDescription = "Play/Pause",
            tint = Color(0xFF031826),
            modifier = Modifier.size(36.dp),
        )
    }
}

/**
 * Exact 1:1 port of `_BioluminescentSliderTrackShape` + `_BioluminescentThumbShape`
 * with unified tap/drag scrubbing, translucent `16dp` aqua press overlay, and 0 per-draw Brush allocations.
 */
@Composable
private fun BioluminescentSlider(
    progressProvider: () -> Float,
    onValueChange: (Float) -> Unit,
    onValueChangeFinished: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val density = androidx.compose.ui.platform.LocalDensity.current
    val padPx = with(density) { 12.dp.toPx() }
    var widthPx by remember { mutableFloatStateOf(1f) }
    var isDragging by remember { mutableStateOf(false) }
    val latestOnChange by rememberUpdatedState(onValueChange)
    val latestOnFinished by rememberUpdatedState(onValueChangeFinished)
    val latestProgressProvider by rememberUpdatedState(progressProvider)

    val pressOverlay by animateFloatAsState(
        targetValue = if (isDragging) 1f else 0f,
        animationSpec = tween(140),
        label = "bioPress",
    )

    fun fracForX(x: Float): Float {
        val span = (widthPx - padPx * 2f).coerceAtLeast(1f)
        return ((x - padPx) / span).coerceIn(0f, 1f)
    }

    Box(
        modifier = modifier
            .fillMaxWidth()
            .height(30.dp)
            .onSizeChanged { widthPx = it.width.toFloat().coerceAtLeast(1f) }
            .pointerInput(padPx) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    isDragging = true
                    down.consume()
                    latestOnChange(fracForX(down.position.x))
                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        if (!change.pressed) break
                        change.consume()
                        latestOnChange(fracForX(change.position.x))
                    }
                    isDragging = false
                    latestOnFinished()
                }
            }
            .drawWithCache {
                val padX = 12.dp.toPx()
                val trackLeft = padX
                val trackRight = (size.width - padX).coerceAtLeast(trackLeft + 1f)
                val trackSpan = trackRight - trackLeft
                val trackH = 2.6.dp.toPx()
                val centerY = size.height * 0.5f
                val top = centerY - trackH * 0.5f
                val corner = CornerRadius(trackH * 0.5f, trackH * 0.5f)
                val glowPad = 2.2.dp.toPx()
                val glowCorner = CornerRadius(trackH + glowPad * 2f, trackH + glowPad * 2f)
                val haloR = 12.dp.toPx()
                val baseCoreR = 5.8.dp.toPx()
                val pressMaxR = 16.dp.toPx()

                val activeGlowBrush = Brush.horizontalGradient(
                    colors = listOf(Color(0x241A96C6), Color(0x4C5AF4EA)),
                    startX = trackLeft,
                    endX = trackRight,
                )
                val activeTrackBrush = Brush.horizontalGradient(
                    colors = listOf(Color(0xFF1EA2CC), Color(0xFF66F6EC)),
                    startX = trackLeft,
                    endX = trackRight,
                )
                val thumbHaloBrush = Brush.radialGradient(
                    0.0f to Color(0x5A6CF8EE),
                    0.55f to Color(0x1E38CBE0),
                    1.0f to Color(0x00105064),
                    center = Offset.Zero,
                    radius = haloR,
                )
                val thumbCoreBrush = Brush.radialGradient(
                    0.0f to Color(0xFFE6FFFE),
                    0.55f to Color(0xFF56EBE0),
                    1.0f to Color(0xFF1A96AA),
                    center = Offset(-1.74.dp.toPx(), -2.03.dp.toPx()),
                    radius = baseCoreR,
                )

                onDrawBehind {
                    val clamped = latestProgressProvider().coerceIn(0f, 1f)
                    val po = pressOverlay

                    // Inactive track
                    drawRoundRect(
                        color = Color(0x2884DCF2),
                        topLeft = Offset(trackLeft, top),
                        size = Size(trackSpan, trackH),
                        cornerRadius = corner,
                    )

                    val thumbX = trackLeft + trackSpan * clamped
                    if (thumbX > trackLeft) {
                        val activeW = thumbX - trackLeft
                        // Bioluminescent outer glow
                        drawRoundRect(
                            brush = activeGlowBrush,
                            topLeft = Offset(trackLeft - glowPad, top - glowPad),
                            size = Size(activeW + glowPad * 2f, trackH + glowPad * 2f),
                            cornerRadius = glowCorner,
                        )
                        // Active gradient track
                        drawRoundRect(
                            brush = activeTrackBrush,
                            topLeft = Offset(trackLeft, top),
                            size = Size(activeW, trackH),
                            cornerRadius = corner,
                        )
                    }

                    // Translucent 16dp press overlay (`now_playing_screen.dart:1108`)
                    if (po > 0.01f) {
                        drawCircle(
                            color = Color(0x2843E0D3).copy(alpha = 0.20f * po),
                            radius = pressMaxR * (0.75f + 0.25f * po),
                            center = Offset(thumbX, centerY),
                        )
                    }

                    // Cached thumb halo + pearlescent core translated to thumbX (0 alloc/frame!)
                    withTransform({ translate(left = thumbX, top = centerY) }) {
                        drawCircle(
                            brush = thumbHaloBrush,
                            radius = haloR,
                            center = Offset.Zero,
                        )
                        if (po > 0.01f) {
                            val coreScale = 1f + (0.6f / 5.8f) * po
                            withTransform({ scale(scaleX = coreScale, scaleY = coreScale, pivot = Offset.Zero) }) {
                                drawCircle(
                                    brush = thumbCoreBrush,
                                    radius = baseCoreR,
                                    center = Offset.Zero,
                                )
                            }
                        } else {
                            drawCircle(
                                brush = thumbCoreBrush,
                                radius = baseCoreR,
                                center = Offset.Zero,
                            )
                        }
                    }
                }
            },
        contentAlignment = Alignment.Center,
    ) {}
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun FrostedPillChip(
    label: String,
    selected: Boolean,
    accentColor: Color = OceanAqua,
    leadingIcon: ImageVector? = null,
    trailingClose: Boolean = false,
    onClick: (() -> Unit)? = null,
    onLongClick: (() -> Unit)? = null,
    onCloseClick: (() -> Unit)? = null,
) {
    val shape = RoundedCornerShape(999.dp)
    val content: @Composable () -> Unit = {
        Row(
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp),
        ) {
            if (leadingIcon != null) {
                Icon(
                    imageVector = leadingIcon,
                    contentDescription = null,
                    tint = if (selected) accentColor else Color(0xD6EBF8FF),
                    modifier = Modifier.size(15.dp),
                )
            }
            Text(
                text = label,
                style = MaterialTheme.typography.labelMedium,
                color = if (selected) accentColor else Color(0xD6EBF8FF),
                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                letterSpacing = 0.15.sp,
                maxLines = 1,
            )
            if (trailingClose) {
                Icon(
                    imageVector = Icons.Rounded.Close,
                    contentDescription = "Remove",
                    tint = Color(0x9AEBF8FF),
                    modifier = Modifier
                        .size(16.dp)
                        .clip(CircleShape)
                        .then(
                            if (onCloseClick != null) Modifier.clickable(onClick = onCloseClick)
                            else Modifier,
                        ),
                )
            }
        }
    }
    val clickModifier = if (onClick != null || onLongClick != null) {
        Modifier
            .clip(shape)
            .combinedClickable(
                onClick = { onClick?.invoke() },
                onLongClick = onLongClick,
            )
    } else {
        Modifier
    }
    Surface(
        shape = shape,
        color = if (selected) accentColor.copy(alpha = 0.18f) else Color(0x14A2E8FA),
        border = BorderStroke(
            width = if (selected) 1.0.dp else 0.85.dp,
            color = if (selected) accentColor.copy(alpha = 0.65f) else Color(0x288CE4F8),
        ),
        modifier = clickModifier,
        content = content,
    )
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun SpatialModePillButton(
    enabled: Boolean,
    title: String,
    activeSubtitle: String,
    icon: ImageVector,
    activeColor: Color,
    onTap: () -> Unit,
    onLongPress: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val interactionSource = remember { MutableInteractionSource() }
    val pressed by interactionSource.collectIsPressedAsState()
    val activeProgress by animateFloatAsState(
        targetValue = if (enabled) 1f else 0f,
        animationSpec = tween(280),
        label = "pillGlow",
    )
    val pressScale by animateFloatAsState(
        targetValue = if (pressed) 0.975f else 1f,
        animationSpec = tween(120),
        label = "pillPressScale",
    )
    val scale = (1f + 0.015f * activeProgress) * pressScale
    val color = if (enabled) activeColor else OceanAqua
    Box(
        modifier = modifier
            .heightIn(min = 48.dp)
            .scale(scale)
            .drawWithCache {
                val pad1 = 7.dp.toPx()
                val pad2 = 4.dp.toPx()
                val c1 = CornerRadius(34.dp.toPx(), 34.dp.toPx())
                val c2 = CornerRadius(30.dp.toPx(), 30.dp.toPx())
                val outerBrush = Brush.radialGradient(
                    0.0f to color.copy(alpha = 0.22f),
                    0.65f to color.copy(alpha = 0.08f),
                    1.0f to Color.Transparent,
                    center = Offset(size.width * 0.5f, size.height * 0.5f),
                    radius = (size.width * 0.68f).coerceAtLeast(1f),
                )
                val innerBrush = Brush.radialGradient(
                    0.0f to OceanAqua.copy(alpha = 0.11f),
                    1.0f to Color.Transparent,
                    center = Offset(size.width * 0.5f, size.height * 0.5f + 3.dp.toPx()),
                    radius = (size.width * 0.58f).coerceAtLeast(1f),
                )
                onDrawBehind {
                    val ap = activeProgress
                    if (ap > 0.01f) {
                        drawRoundRect(
                            brush = outerBrush,
                            topLeft = Offset(-pad1, -pad1),
                            size = Size(size.width + pad1 * 2f, size.height + pad1 * 2f),
                            cornerRadius = c1,
                            alpha = ap,
                        )
                        drawRoundRect(
                            brush = innerBrush,
                            topLeft = Offset(-pad2, -pad2),
                            size = Size(size.width + pad2 * 2f, size.height + pad2 * 2f),
                            cornerRadius = c2,
                            alpha = ap,
                        )
                    }
                }
            }
            .clip(RoundedCornerShape(28.dp))
            .background(
                if (enabled) color.copy(alpha = 0.14f) else Color(0xFFA0E6FA).copy(alpha = 0.055f),
            )
            .border(
                width = (0.85f + 0.35f * activeProgress).dp,
                color = color.copy(alpha = 0.30f + 0.42f * activeProgress),
                shape = RoundedCornerShape(28.dp),
            )
            .combinedClickable(
                interactionSource = interactionSource,
                indication = androidx.compose.material3.ripple(color = color.copy(alpha = 0.35f)),
                onClick = onTap,
                onLongClick = onLongPress,
            )
            .padding(horizontal = 11.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.Center,
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = if (enabled) color else Color(0xB8C6E4F4),
                modifier = Modifier.size(20.dp),
            )
            Spacer(Modifier.width(7.dp))
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.Center,
            ) {
                Text(
                    text = title,
                    style = MaterialTheme.typography.labelLarge,
                    lineHeight = 15.sp,
                    color = Color(0xF0EDF9FF),
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (enabled) {
                    Text(
                        text = activeSubtitle,
                        color = color.copy(alpha = 0.94f),
                        fontSize = 9.8.sp,
                        lineHeight = 12.sp,
                        letterSpacing = 0.25.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            Spacer(Modifier.width(4.dp))
            Icon(
                imageVector = Icons.Rounded.Tune,
                contentDescription = null,
                tint = color.copy(alpha = 0.85f),
                modifier = Modifier.size(15.dp),
            )
        }
    }
}

/**
 * 1:1 port of `_EightDTuningSheet` from `lib/presentation/now_playing_screen.dart` lines 1794-2117.
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
private fun EightDTuningBottomSheet(
    initialSettings: AppSettings,
    controller: MusicController,
    strings: NamsStrings,
    fszDeckOpen: Boolean,
    onOpenFszDeck: () -> Unit,
    onDismiss: () -> Unit,
) {
    var draft by remember { mutableStateOf(initialSettings) }
    var applied by remember { mutableStateOf(false) }
    val haptics = LocalHapticFeedback.current
    val accent = OceanAqua

    DisposableEffect(Unit) {
        onDispose {
            if (!applied) controller.endSpatialSettingsPreview()
        }
    }

    fun updateDraft(transform: (AppSettings) -> AppSettings) {
        draft = transform(draft)
        controller.previewSpatialSettings(draft)
    }

    val profiles = listOf(
        SpatialOutputProfile.TWS,
        SpatialOutputProfile.HEADPHONES,
        SpatialOutputProfile.SPEAKER,
        SpatialOutputProfile.CAR,
        SpatialOutputProfile.AUTO,
    )

    NamsModalBottomSheet(onDismissRequest = onDismiss) {
        NamsDarkOceanTheme {
            NamsSheetContainer(accentColor = accent) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .navigationBarsPadding()
                        .verticalScroll(rememberScrollState())
                        .padding(start = 22.dp, top = 6.dp, end = 22.dp, bottom = 24.dp),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Rounded.SpatialAudio, contentDescription = null, tint = accent)
                        Spacer(Modifier.width(10.dp))
                        Text(
                            strings.eightDTuning,
                            style = MaterialTheme.typography.titleLarge,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.onSurface,
                        )
                    }
                    Spacer(Modifier.height(18.dp))

                    Text(
                        strings.spaceOutputProfile,
                        style = MaterialTheme.typography.titleSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(Modifier.height(8.dp))
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        profiles.forEach { profile ->
                            NamsChoiceChip(
                                selected = draft.outputProfile == profile,
                                label = strings.outputProfileLabel(profile),
                                accentColor = accent,
                                onClick = { updateDraft { it.copy(outputProfile = profile) } },
                            )
                        }
                    }

                    if (draft.outputProfile == SpatialOutputProfile.CAR) {
                        Spacer(Modifier.height(16.dp))
                        Text(
                            strings.carSeatPosition,
                            style = MaterialTheme.typography.titleSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.height(8.dp))
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            SpatialCarSeat.entries.forEach { seat ->
                                NamsChoiceChip(
                                    selected = draft.carSeatPosition == seat,
                                    label = strings.carSeatLabel(seat),
                                    accentColor = accent,
                                    onClick = { updateDraft { it.copy(carSeatPosition = seat) } },
                                )
                            }
                        }
                    }

                    Spacer(Modifier.height(18.dp))
                    Text(
                        strings.spacePattern,
                        style = MaterialTheme.typography.titleSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(Modifier.height(8.dp))
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        SpatialPatternKind.entries.forEach { pattern ->
                            val sel = draft.spatialPattern == pattern
                            if (pattern == SpatialPatternKind.FSZ) {
                                val fszLocked = remember(draft, fszDeckOpen) {
                                    controller.readFszDirectorTelemetry().lockedScene != null
                                }
                                NamsChoiceChip(
                                    selected = sel,
                                    label = strings.spatialPatternLabel(pattern),
                                    leadingIcon = if (fszLocked) Icons.Rounded.Lock else Icons.Rounded.GraphicEq,
                                    accentColor = accent,
                                    onClick = { updateDraft { it.copy(spatialPattern = pattern) } },
                                    onLongClick = {
                                        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                        updateDraft {
                                            it.copy(
                                                eightDEnabled = true,
                                                liveSpaceEnabled = false,
                                                spatialPattern = SpatialPatternKind.FSZ,
                                            )
                                        }
                                        onOpenFszDeck()
                                    },
                                )
                            } else {
                                NamsChoiceChip(
                                    selected = sel,
                                    label = strings.spatialPatternLabel(pattern),
                                    leadingIcon = if (pattern == SpatialPatternKind.WILD_BREEZE) Icons.Rounded.AutoAwesome else null,
                                    accentColor = accent,
                                    onClick = { updateDraft { it.copy(spatialPattern = pattern) } },
                                )
                            }
                        }
                    }

                    if (draft.spatialPattern == SpatialPatternKind.FSZ) {
                        Spacer(Modifier.height(8.dp))
                        Row(
                            modifier = Modifier
                                .clip(RoundedCornerShape(10.dp))
                                .clickable {
                                    updateDraft {
                                        it.copy(
                                            eightDEnabled = true,
                                            liveSpaceEnabled = false,
                                            spatialPattern = SpatialPatternKind.FSZ,
                                        )
                                    }
                                    onOpenFszDeck()
                                }
                                .padding(horizontal = 8.dp, vertical = 4.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Icon(Icons.Rounded.Tune, contentDescription = null, tint = accent, modifier = Modifier.size(15.dp))
                            Spacer(Modifier.width(6.dp))
                            Text(
                                text = "Giữ đè fsz hoặc chạm đây để soi & nghe thử 7 chiêu Đạo diễn",
                                style = MaterialTheme.typography.bodySmall,
                                color = accent,
                            )
                        }
                    }

                    Spacer(Modifier.height(16.dp))
                    Text(
                        "${strings.orbitSpeed} · ${draft.orbitSpeedSeconds}s",
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                    NamsSlider(
                        value = draft.orbitSpeedSeconds.toFloat().coerceIn(4f, 30f),
                        onValueChange = { v -> updateDraft { it.copy(orbitSpeedSeconds = v.roundToInt()) } },
                        valueRange = 4f..30f,
                        steps = 25,
                        activeColor = accent,
                    )

                    val twsLimited = draft.outputProfile == SpatialOutputProfile.TWS &&
                        draft.spatialPattern != SpatialPatternKind.WILD_BREEZE &&
                        draft.spatialPattern != SpatialPatternKind.FSZ
                    val minW = if (twsLimited) 0.15f else 0f
                    val maxW = if (twsLimited) 0.88f else 1f
                    Text(
                        "${strings.spaceWidth} · ${"%.2f".format(draft.panWidth)}",
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                    NamsSlider(
                        value = draft.panWidth.toFloat().coerceIn(minW, maxW),
                        onValueChange = { v -> updateDraft { it.copy(panWidth = v.toDouble()) } },
                        valueRange = minW..maxW,
                        activeColor = accent,
                    )

                    Text(
                        "${strings.spaceWarmth} · ${"%.2f".format(draft.warmth)} dB",
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                    NamsSlider(
                        value = draft.warmth.toFloat().coerceIn(-3f, 3f),
                        onValueChange = { v -> updateDraft { it.copy(warmth = v.toDouble()) } },
                        valueRange = -3f..3f,
                        activeColor = accent,
                    )

                    Spacer(Modifier.height(12.dp))
                    Button(
                        onClick = {
                            applied = true
                            controller.updateSettings(draft)
                            onDismiss()
                        },
                        colors = namsButtonColors(),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Icon(Icons.Rounded.Check, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(strings.apply, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }
    }
}

/**
 * 1:1 port of `_SpaceTuningSheet` from `lib/presentation/now_playing_screen.dart` lines 2119-2483.
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
private fun SpaceTuningBottomSheet(
    initialSettings: AppSettings,
    controller: MusicController,
    strings: NamsStrings,
    onDismiss: () -> Unit,
) {
    var draft by remember { mutableStateOf(initialSettings) }
    var applied by remember { mutableStateOf(false) }
    val accent = OceanMint

    DisposableEffect(Unit) {
        onDispose {
            if (!applied) controller.endSpatialSettingsPreview()
        }
    }

    fun updateDraft(transform: (AppSettings) -> AppSettings) {
        draft = transform(draft)
        controller.previewSpatialSettings(draft)
    }

    val profiles = listOf(
        SpatialOutputProfile.TWS,
        SpatialOutputProfile.HEADPHONES,
        SpatialOutputProfile.SPEAKER,
        SpatialOutputProfile.CAR,
        SpatialOutputProfile.AUTO,
    )

    NamsModalBottomSheet(onDismissRequest = onDismiss) {
        NamsDarkOceanTheme {
            NamsSheetContainer(accentColor = accent) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .navigationBarsPadding()
                        .verticalScroll(rememberScrollState())
                        .padding(start = 22.dp, top = 6.dp, end = 22.dp, bottom = 24.dp),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Rounded.Stadium, contentDescription = null, tint = accent)
                        Spacer(Modifier.width(10.dp))
                        Text(
                            strings.spaceTuning,
                            style = MaterialTheme.typography.titleLarge,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.onSurface,
                        )
                    }
                    Spacer(Modifier.height(18.dp))

                    Text(
                        strings.spaceOutputProfile,
                        style = MaterialTheme.typography.titleSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(Modifier.height(8.dp))
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        profiles.forEach { profile ->
                            NamsChoiceChip(
                                selected = draft.outputProfile == profile,
                                label = strings.outputProfileLabel(profile),
                                accentColor = accent,
                                onClick = { updateDraft { it.copy(outputProfile = profile) } },
                            )
                        }
                    }

                    if (draft.outputProfile == SpatialOutputProfile.CAR) {
                        Spacer(Modifier.height(16.dp))
                        Text(
                            strings.carSeatPosition,
                            style = MaterialTheme.typography.titleSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.height(8.dp))
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            SpatialCarSeat.entries.forEach { seat ->
                                NamsChoiceChip(
                                    selected = draft.carSeatPosition == seat,
                                    label = strings.carSeatLabel(seat),
                                    accentColor = accent,
                                    onClick = { updateDraft { it.copy(carSeatPosition = seat) } },
                                )
                            }
                        }
                    }

                    Spacer(Modifier.height(18.dp))
                    Text(
                        strings.spaceLivePreset,
                        style = MaterialTheme.typography.titleSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(Modifier.height(8.dp))
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        SpatialLiveRoomPreset.entries.forEach { room ->
                            NamsChoiceChip(
                                selected = draft.liveSpacePreset == room,
                                label = strings.liveSpacePresetLabel(room),
                                accentColor = accent,
                                onClick = { updateDraft { it.withLiveSpacePreset(room) } },
                            )
                        }
                    }

                    if (draft.liveSpaceEnabled && draft.liveSpacePreset != SpatialLiveRoomPreset.UNDERWATER) {
                        Spacer(Modifier.height(16.dp))
                        Text(
                            strings.spaceLiveTone,
                            style = MaterialTheme.typography.titleSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.height(8.dp))
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            listOf(
                                Triple(SpatialLiveTonePreset.BALANCED, strings.liveSpaceToneLabel(SpatialLiveTonePreset.BALANCED), Icons.Rounded.Tune),
                                Triple(SpatialLiveTonePreset.ACOUSTIC, strings.liveSpaceToneLabel(SpatialLiveTonePreset.ACOUSTIC), Icons.Rounded.MusicNote),
                                Triple(SpatialLiveTonePreset.BASS_BOOST, strings.liveSpaceToneLabel(SpatialLiveTonePreset.BASS_BOOST), Icons.Rounded.Speaker),
                            ).forEach { (tone, label, icon) ->
                                NamsChoiceChip(
                                    selected = draft.liveSpaceTone == tone,
                                    label = label,
                                    leadingIcon = icon,
                                    accentColor = accent,
                                    onClick = { updateDraft { it.copy(liveSpaceTone = tone) } },
                                )
                            }
                        }
                    }

                    Spacer(Modifier.height(16.dp))
                    Text(
                        "${strings.spaceLiveWidth} · ${"%.2f".format(draft.liveSpaceWidth)}",
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                    NamsSlider(
                        value = draft.liveSpaceWidth.toFloat().coerceIn(0f, 1f),
                        onValueChange = { v -> updateDraft { it.copy(liveSpaceWidth = v.toDouble()) } },
                        valueRange = 0f..1f,
                        activeColor = accent,
                    )

                    val depthLabel = if (draft.liveSpacePreset == SpatialLiveRoomPreset.UNDERWATER) {
                        strings.spaceLiveUnderwaterDepth
                    } else {
                        strings.spaceLiveDepth
                    }
                    Text(
                        "$depthLabel · ${"%.2f".format(draft.liveSpaceDepth)}",
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                    NamsSlider(
                        value = draft.liveSpaceDepth.toFloat().coerceIn(0f, 1f),
                        onValueChange = { v -> updateDraft { it.copy(liveSpaceDepth = v.toDouble()) } },
                        valueRange = 0f..1f,
                        activeColor = accent,
                    )

                    Spacer(Modifier.height(10.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                "${strings.spaceLiveSpeed} · ${"%.2f".format(draft.liveSpaceSpeed)}x",
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurface,
                            )
                            NamsSlider(
                                value = draft.liveSpaceSpeed.toFloat().coerceIn(LIVE_SPACE_MIN_SPEED.toFloat(), LIVE_SPACE_MAX_SPEED.toFloat()),
                                onValueChange = { v -> updateDraft { it.copy(liveSpaceSpeed = v.toDouble()) } },
                                valueRange = LIVE_SPACE_MIN_SPEED.toFloat()..LIVE_SPACE_MAX_SPEED.toFloat(),
                                steps = 14,
                                activeColor = accent,
                            )
                        }
                        Spacer(Modifier.width(8.dp))
                        TextButton(
                            onClick = { updateDraft { it.copy(liveSpaceSpeed = 1.0) } },
                            colors = ButtonDefaults.textButtonColors(contentColor = accent),
                        ) {
                            Text(strings.spaceLiveSpeedReset)
                        }
                    }
                    Spacer(Modifier.height(6.dp))
                    SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
                        SegmentedButton(
                            selected = !draft.liveSpacePreservePitch,
                            onClick = { updateDraft { it.copy(liveSpacePreservePitch = false) } },
                            shape = SegmentedButtonDefaults.itemShape(0, 2),
                            colors = namsSegmentedButtonColors(isDark = true, accentColor = accent),
                        ) { Text(strings.spaceLivePitchDistort) }
                        SegmentedButton(
                            selected = draft.liveSpacePreservePitch,
                            onClick = { updateDraft { it.copy(liveSpacePreservePitch = true) } },
                            shape = SegmentedButtonDefaults.itemShape(1, 2),
                            colors = namsSegmentedButtonColors(isDark = true, accentColor = accent),
                        ) { Text(strings.spaceLivePitchPreserve) }
                    }
                    Spacer(Modifier.height(6.dp))
                    val isNeutral = abs(draft.liveSpaceSpeed - 1.0) < 0.005
                    Text(
                        text = if (isNeutral) strings.spaceLivePitchNeutralHint else strings.spaceLivePitchHint,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = if (isNeutral) 0.72f else 1f),
                    )

                    Spacer(Modifier.height(14.dp))
                    Button(
                        onClick = {
                            applied = true
                            controller.updateSettings(draft)
                            onDismiss()
                        },
                        colors = ButtonDefaults.buttonColors(
                            containerColor = accent,
                            contentColor = OceanDeep,
                        ),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Icon(Icons.Rounded.Check, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(strings.apply, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }
    }
}

private data class FszEffectItem(
    val id: String,
    val title: String,
    val subtitle: String,
    val icon: ImageVector,
    val color: Color,
)

private val FSZ_CATALOG = listOf(
    FszEffectItem("whisper", "Sát tai", "ASMR khô tuyệt đối dí sát vành tai", Icons.Rounded.Hearing, Color(0xFF43E0D3)),
    FszEffectItem("hollowTwin", "Hát bè", "Tắt xoay · Dò tone bè quãng 3 & đáp cuối câu", Icons.Rounded.Groups, Color(0xFF7CE8FF)),
    FszEffectItem("abyss", "Hố đen hút xa", "Rút bass vào hang sâu rồi bung mạnh", Icons.Rounded.Cyclone, Color(0xFF8C9EFF)),
    FszEffectItem("underwater", "Dưới nước", "Chuẩn Dưới nước Live Space, ngoi lên khi Drop", Icons.Rounded.Water, Color(0xFF26C6DA)),
    FszEffectItem("beatGravity", "Nhịp đập theo bass", "Vòm cao + sub đập mạnh theo kick", Icons.Rounded.GraphicEq, Color(0xFFFF6E91)),
    FszEffectItem("bandSurround", "Ngồi giữa ban nhạc", "Ca sĩ đứng trước · nhạc cụ xoay 8D", Icons.Rounded.SurroundSound, Color(0xFF69F0AE)),
    FszEffectItem("studioMonitors", "Loa phòng thu trước mặt", "Tắt xoay 8D · cặp loa cách mặt 1.8m", Icons.Rounded.SpeakerGroup, Color(0xFFFFB74D)),
)

private fun fszSceneDisplayName(sceneId: String): String {
    if (sceneId == "core") return "Nền 6D Cốt lõi"
    return FSZ_CATALOG.firstOrNull { it.id == sceneId }?.title ?: sceneId
}

private fun fszArchetypeName(raw: String?): String = when (raw) {
    "balladVocal" -> "Ballad · Vocal xuyên suốt"
    "edmDrop" -> "EDM · Bass Drop"
    "rapHipHop" -> "Rap · Hip-Hop"
    "fullBand" -> "Pop · Ban nhạc"
    "instrumental" -> "Hòa tấu · Không lời"
    else -> "Phân tích toàn bài"
}

private fun fszSectionName(raw: String?): String = when (raw) {
    "intro" -> "Intro"
    "verseIntimate" -> "Phiên khúc lắng"
    "verseGroove" -> "Phiên khúc nhịp"
    "preChorusBuild" -> "Build-up"
    "dropImpact" -> "Cú Drop!"
    "chorusPeak" -> "Điệp khúc"
    "bridgeBreakdown" -> "Bridge · Lắng sâu"
    "instrumentalSolo" -> "Solo nhạc cụ"
    "outro" -> "Outro"
    else -> ""
}

/**
 * Exact 1:1 port of `_FszDirectorDeckSheet` (`lib/presentation/now_playing_screen.dart` lines 2593-3089).
 * Polls `SpatialAudioProcessor.readFszTelemetryMap()` at 250ms ONLY while open (manual taps update immediately).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun FszDirectorDeckBottomSheet(
    controller: MusicController,
    onDismiss: () -> Unit,
) {
    var telemetry by remember { mutableStateOf(controller.readFszDirectorTelemetry()) }
    val haptics = LocalHapticFeedback.current
    val accent = OceanAqua

    LaunchedEffect(Unit) {
        while (true) {
            telemetry = controller.readFszDirectorTelemetry()
            delay(250L)
        }
    }

    fun selectScene(sceneId: String?) {
        haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        controller.setFszLockedScene(FszScene.fromWireName(sceneId))
        telemetry = controller.readFszDirectorTelemetry()
    }

    val isAuto = telemetry.lockedScene == null
    val beatGlow = telemetry.beatPulse.toFloat().coerceIn(0f, 1f)

    NamsModalBottomSheet(onDismissRequest = onDismiss) {
        NamsDarkOceanTheme {
            NamsSheetContainer(accentColor = accent) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .navigationBarsPadding()
                        .verticalScroll(rememberScrollState())
                        .padding(start = 20.dp, top = 6.dp, end = 20.dp, bottom = 24.dp),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(
                            modifier = Modifier
                                .size(11.dp)
                                .drawWithCache {
                                    val maxHaloR = 19.dp.toPx()
                                    val haloBrush = Brush.radialGradient(
                                        0.0f to accent.copy(alpha = 0.65f),
                                        1.0f to Color.Transparent,
                                        center = Offset.Zero,
                                        radius = maxHaloR,
                                    )
                                    onDrawBehind {
                                        val haloScale = (9f + 10f * beatGlow) / 19f
                                        withTransform({
                                            translate(left = center.x, top = center.y)
                                            scale(scaleX = haloScale, scaleY = haloScale, pivot = Offset.Zero)
                                        }) {
                                            drawCircle(
                                                brush = haloBrush,
                                                radius = maxHaloR,
                                                center = Offset.Zero,
                                                alpha = (0.35f + 0.65f * beatGlow).coerceIn(0f, 1f),
                                            )
                                        }
                                    }
                                }
                                .clip(CircleShape)
                                .background(accent.copy(alpha = (0.55f + 0.45f * beatGlow).coerceIn(0f, 1f))),
                        )
                        Spacer(Modifier.width(10.dp))
                        Text(
                            text = "Đạo diễn fsz · 7 Hiệu ứng",
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onSurface,
                            modifier = Modifier.weight(1f),
                        )
                        val badgeColor = if (isAuto) accent else Color(0xFFFFB74D)
                        Surface(
                            shape = RoundedCornerShape(999.dp),
                            color = badgeColor.copy(alpha = 0.16f),
                            border = BorderStroke(1.dp, badgeColor.copy(alpha = 0.55f)),
                        ) {
                            Text(
                                text = if (isAuto) "TỰ ĐỘNG" else "KHÓA THỬ",
                                style = MaterialTheme.typography.labelSmall,
                                color = badgeColor,
                                fontWeight = FontWeight.Bold,
                                letterSpacing = 0.6.sp,
                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                            )
                        }
                    }

                    Spacer(Modifier.height(10.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            text = "Đang chạy: ${fszSceneDisplayName(telemetry.activeScene)}",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.weight(1f),
                        )
                        Spacer(Modifier.width(8.dp))
                        NamsChoiceChip(
                            selected = isAuto,
                            label = "Tự động",
                            leadingIcon = if (isAuto) Icons.Rounded.AutoMode else Icons.Rounded.LockOpen,
                            accentColor = accent,
                            onClick = { selectScene(null) },
                        )
                    }

                    if (isAuto) {
                        Spacer(Modifier.height(10.dp))
                        FszProducerScriptStrip(telemetry = telemetry, accent = accent)
                    }

                    Spacer(Modifier.height(14.dp))
                    val rows = FSZ_CATALOG.chunked(2)
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        rows.forEach { pair ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(10.dp),
                            ) {
                                pair.forEach { item ->
                                    FszEffectTile(
                                        item = item,
                                        weight = telemetry.weightOf(item.id).toFloat(),
                                        isActive = telemetry.activeScene == item.id,
                                        isLocked = telemetry.lockedScene == item.id,
                                        onClick = { selectScene(if (telemetry.lockedScene == item.id) null else item.id) },
                                        modifier = Modifier.weight(1f),
                                    )
                                }
                                if (pair.size == 1) Spacer(Modifier.weight(1f))
                            }
                        }
                    }

                    Spacer(Modifier.height(14.dp))
                    Text(
                        text = "Chạm 1 ô để khóa nghe thử ngay chiêu đó · Chạm lại (hoặc chọn Tự động) để giao lại cho Đạo diễn tự biến hóa theo nhạc.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.85f),
                    )
                }
            }
        }
    }
}

@Composable
private fun FszProducerScriptStrip(telemetry: FszDirectorTelemetry, accent: Color) {
    val hasBoard = telemetry.storyboardReady
    val sectionLabel = fszSectionName(telemetry.section)
    val dropSoon = hasBoard && telemetry.nextDropInSec in 0.0..10.0
    val cueSoon = hasBoard && telemetry.nextScene != null && telemetry.nextCueInSec in 0.0..10.0

    val headerText = when {
        hasBoard -> {
            val cuesTag = if (telemetry.cueCount > 0) " · ${telemetry.cueCount} cảnh" else ""
            "Kịch bản DJ · ${fszArchetypeName(telemetry.archetype)}$cuesTag"
        }
        telemetry.scanning -> "Đang quét bản đồ năng lượng toàn bài..."
        else -> "Đạo diễn trực tiếp (tự biến hóa theo nhạc)"
    }
    val lookaheadText = when {
        dropSoon -> "Cú Drop sau ${ceil(telemetry.nextDropInSec).toInt().coerceIn(1, 10)}s → Bung Nền 6D"
        cueSoon -> "Sắp tới (${ceil(telemetry.nextCueInSec).toInt().coerceIn(1, 10)}s): ${fszSceneDisplayName(telemetry.nextScene)}"
        else -> ""
    }
    val borderCol = when {
        dropSoon -> Color(0xFFFFB74D).copy(alpha = 0.55f)
        hasBoard -> accent.copy(alpha = 0.36f)
        else -> MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.45f)
    }

    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(14.dp),
        color = MaterialTheme.colorScheme.surfaceContainerHighest.copy(alpha = 0.42f),
        border = BorderStroke(1.dp, borderCol),
    ) {
        Column(modifier = Modifier.padding(horizontal = 12.dp, vertical = 9.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    imageVector = when {
                        hasBoard -> Icons.Rounded.AutoAwesome
                        telemetry.scanning -> Icons.Rounded.GraphicEq
                        else -> Icons.Rounded.Sensors
                    },
                    contentDescription = null,
                    tint = if (hasBoard) accent else MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(15.dp),
                )
                Spacer(Modifier.width(7.dp))
                Text(
                    text = headerText,
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.Bold,
                    color = if (hasBoard) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                if (hasBoard && sectionLabel.isNotEmpty()) {
                    Surface(
                        shape = RoundedCornerShape(999.dp),
                        color = accent.copy(alpha = 0.14f),
                    ) {
                        Text(
                            text = sectionLabel,
                            color = accent,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.dp),
                        )
                    }
                }
            }
            if (lookaheadText.isNotEmpty()) {
                Spacer(Modifier.height(5.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(
                        imageVector = if (dropSoon) Icons.Rounded.Bolt else Icons.Rounded.FastForward,
                        contentDescription = null,
                        tint = if (dropSoon) Color(0xFFFFB74D) else accent.copy(alpha = 0.85f),
                        modifier = Modifier.size(14.dp),
                    )
                    Spacer(Modifier.width(6.dp))
                    Text(
                        text = lookaheadText,
                        fontSize = 11.5.sp,
                        color = if (dropSoon) Color(0xFFFFB74D) else MaterialTheme.colorScheme.onSurfaceVariant,
                        fontWeight = if (dropSoon) FontWeight.Bold else FontWeight.Medium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

@Composable
private fun FszEffectTile(
    item: FszEffectItem,
    weight: Float,
    isActive: Boolean,
    isLocked: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val glowLevel = if (isActive || isLocked) weight.coerceIn(0.45f, 1f) else weight.coerceIn(0f, 1f)
    val lit = isActive || isLocked || weight > 0.14f
    val percent = (weight * 100f).roundToInt().coerceIn(0, 100)

    Surface(
        onClick = onClick,
        modifier = modifier.drawWithCache {
            val pad = 5.dp.toPx()
            val corner = CornerRadius(22.dp.toPx(), 22.dp.toPx())
            val glowBrush = Brush.radialGradient(
                0.0f to item.color.copy(alpha = 0.24f),
                1.0f to Color.Transparent,
                center = Offset(size.width * 0.5f, size.height * 0.5f),
                radius = (size.maxDimension * 0.72f).coerceAtLeast(1f),
            )
            onDrawBehind {
                if (lit) {
                    drawRoundRect(
                        brush = glowBrush,
                        topLeft = Offset(-pad, -pad),
                        size = Size(size.width + pad * 2f, size.height + pad * 2f),
                        cornerRadius = corner,
                        alpha = glowLevel,
                    )
                }
            }
        },
        shape = RoundedCornerShape(18.dp),
        color = if (lit) item.color.copy(alpha = 0.10f + 0.14f * glowLevel)
        else MaterialTheme.colorScheme.surfaceContainerHighest.copy(alpha = 0.36f),
        border = BorderStroke(
            width = if (lit) 1.45.dp else 0.9.dp,
            color = if (lit) item.color.copy(alpha = 0.45f + 0.50f * glowLevel)
            else MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.45f),
        ),
    ) {
        Column(modifier = Modifier.padding(start = 12.dp, end = 12.dp, top = 12.dp, bottom = 10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    item.icon,
                    contentDescription = null,
                    tint = if (lit) item.color else MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(19.dp),
                )
                Spacer(Modifier.weight(1f))
                if (isLocked) {
                    Icon(Icons.Rounded.Lock, contentDescription = null, tint = item.color, modifier = Modifier.size(14.dp))
                } else if (isActive) {
                    Box(modifier = Modifier.size(7.dp).clip(CircleShape).background(item.color))
                }
                Spacer(Modifier.width(5.dp))
                Text(
                    text = "$percent%",
                    style = MaterialTheme.typography.labelSmall,
                    fontWeight = FontWeight.Bold,
                    color = if (lit) item.color else MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.72f),
                )
            }
            Spacer(Modifier.height(8.dp))
            Text(
                text = item.title,
                style = MaterialTheme.typography.titleSmall,
                fontWeight = FontWeight.Bold,
                color = if (lit) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.88f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(3.dp))
            Text(
                text = item.subtitle,
                fontSize = 11.2.sp,
                lineHeight = 14.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = if (lit) 0.95f else 0.72f),
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.heightIn(min = 28.dp),
            )
            Spacer(Modifier.height(9.dp))
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(4.dp)
                    .clip(RoundedCornerShape(999.dp))
                    .background(MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.30f)),
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth(weight.coerceIn(0f, 1f))
                        .fillMaxHeight()
                        .background(item.color),
                )
            }
        }
    }
}
