package com.namsapp.lab.ui.screens

import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AddCircleOutline
import androidx.compose.material.icons.rounded.AllInclusive
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.PauseCircleFilled
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.PlayCircleFilled
import androidx.compose.material.icons.rounded.RemoveCircleOutline
import androidx.compose.material.icons.rounded.RestartAlt
import androidx.compose.material.icons.rounded.Save
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExposedDropdownMenuBox
import androidx.compose.material3.ExposedDropdownMenuDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MenuAnchorType
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.example.eight_d_pulse_player.SpatialLiveRoomPreset
import com.example.eight_d_pulse_player.SpatialLiveTonePreset
import com.example.eight_d_pulse_player.SpatialOutputProfile
import com.example.eight_d_pulse_player.SpatialPatternKind
import com.namsapp.lab.audio.MusicController
import com.namsapp.lab.audio.MusicUiState
import com.namsapp.lab.domain.LIVE_SPACE_MAX_SPEED
import com.namsapp.lab.domain.LIVE_SPACE_MIN_SPEED
import com.namsapp.lab.domain.Song
import com.namsapp.lab.domain.SongSpatialPreset
import com.namsapp.lab.domain.SongSpatialSegment
import com.namsapp.lab.domain.liveSpaceDefaultsFor
import com.namsapp.lab.domain.liveSpaceSpeedAfterPresetChange
import com.namsapp.lab.ui.components.NamsSectionCard
import com.namsapp.lab.ui.components.NamsSlider
import com.namsapp.lab.ui.components.formatDurationPadded
import com.namsapp.lab.ui.components.namsSegmentedButtonColors
import com.namsapp.lab.ui.theme.LocalNamsIsDark
import com.namsapp.lab.ui.theme.NamsStrings
import com.namsapp.lab.ui.theme.OceanLightBg
import com.namsapp.lab.ui.theme.OceanRaised
import com.namsapp.lab.ui.theme.namsAccentTextColor
import com.namsapp.lab.ui.theme.namsButtonColors
import com.namsapp.lab.ui.theme.namsOutlinedButtonBorder
import com.namsapp.lab.ui.theme.namsOutlinedButtonColors
import com.namsapp.lab.ui.theme.namsSubtleAqua
import com.namsapp.lab.ui.theme.namsSwitchColors
import com.namsapp.lab.ui.theme.namsTextButtonColors
import com.namsapp.lab.ui.theme.namsTextFieldColors
import com.namsapp.lab.ui.theme.namsTonalButtonColors
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.roundToLong

private enum class NamsIdeaSpatialMode { OFF, EIGHT_D, LIVE_SPACE }

/**
 * Exact 1:1 Android Native port of `NamsIdeaScreen` (`lib/presentation/nams_idea_screen.dart`).
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun NamsIdeaScreen(
    song: Song,
    uiState: MusicUiState,
    controller: MusicController,
    strings: NamsStrings,
    onBack: () -> Unit,
) {
    val isDark = LocalNamsIsDark.current
    val accentText = namsAccentTextColor(isDark)
    val baseSettings = uiState.settings
    var preset by remember(song.id) {
        mutableStateOf(
            song.spatialPreset ?: SongSpatialPreset(
                eightDEnabled = baseSettings.eightDEnabled,
                liveSpaceEnabled = baseSettings.liveSpaceEnabled && !baseSettings.eightDEnabled,
                playbackSpeed = if (baseSettings.liveSpaceEnabled) baseSettings.liveSpaceSpeed else 1.0,
                pitchSemitones = uiState.pitchSemitones,
                outputProfile = baseSettings.outputProfile,
                carSeatPosition = baseSettings.carSeatPosition,
                spatialPattern = baseSettings.spatialPattern,
                orbitSpeedSeconds = baseSettings.orbitSpeedSeconds,
                orbitRadius = baseSettings.orbitRadius,
                spatialDepth = baseSettings.spatialDepth,
                panWidth = baseSettings.panWidth,
                warmth = baseSettings.warmth,
                liveSpacePreset = baseSettings.liveSpacePreset,
                liveSpaceTone = baseSettings.liveSpaceTone,
                liveSpaceWidth = baseSettings.liveSpaceWidth,
                liveSpaceDepth = baseSettings.liveSpaceDepth,
                liveSpaceSpeed = baseSettings.liveSpaceSpeed,
                liveSpacePreservePitch = baseSettings.liveSpacePreservePitch,
            ),
        )
    }

    val isCurrentSong = uiState.currentSong?.id == song.id
    val livePositionMs by controller.positionMs.collectAsState()
    val durationMs = max(1L, if (isCurrentSong && uiState.durationMs > 0L) uiState.durationMs else song.durationMs)
    val currentPosMs = (if (isCurrentSong) livePositionMs else 0L).coerceIn(0L, durationMs)

    var selectedSegmentIndex by remember(song.id) {
        val active = preset.segmentAt(currentPosMs)
        mutableStateOf(active?.let { preset.segments.indexOf(it) }?.takeIf { it >= 0 })
    }
    var saved by remember(song.id) { mutableStateOf(false) }
    var showClearDialog by remember { mutableStateOf(false) }

    val selectedSeg = selectedSegmentIndex?.let { preset.segments.getOrNull(it) }
    val editingSegment = selectedSeg != null

    val draft = selectedSeg ?: SongSpatialSegment(
        startMs = 0L,
        eightDEnabled = preset.eightDEnabled ?: baseSettings.eightDEnabled,
        liveSpaceEnabled = preset.liveSpaceEnabled ?: baseSettings.liveSpaceEnabled,
        pitchSemitones = preset.pitchSemitones ?: 0.0,
        playbackSpeed = preset.playbackSpeed ?: if (preset.liveSpaceEnabled == true) baseSettings.liveSpaceSpeed else 1.0,
        liveSpacePreservePitch = preset.liveSpacePreservePitch ?: baseSettings.liveSpacePreservePitch,
        outputProfile = preset.outputProfile ?: baseSettings.outputProfile,
        carSeatPosition = preset.carSeatPosition ?: baseSettings.carSeatPosition,
        spatialPattern = preset.spatialPattern ?: baseSettings.spatialPattern,
        orbitSpeedSeconds = preset.orbitSpeedSeconds ?: baseSettings.orbitSpeedSeconds,
        orbitRadius = preset.orbitRadius ?: baseSettings.orbitRadius,
        spatialDepth = preset.spatialDepth ?: baseSettings.spatialDepth,
        panWidth = preset.panWidth ?: baseSettings.panWidth,
        warmth = preset.warmth ?: baseSettings.warmth,
        liveSpacePreset = preset.liveSpacePreset ?: baseSettings.liveSpacePreset,
        liveSpaceTone = preset.liveSpaceTone ?: baseSettings.liveSpaceTone,
        liveSpaceWidth = preset.liveSpaceWidth ?: baseSettings.liveSpaceWidth,
        liveSpaceDepth = preset.liveSpaceDepth ?: baseSettings.liveSpaceDepth,
    )

    DisposableEffect(song.id) {
        if (isCurrentSong) {
            controller.previewSegmentSettings(draft)
        }
        onDispose {
            if (!saved) {
                controller.endSegmentPreview()
            }
        }
    }

    fun preview(seg: SongSpatialSegment) {
        if (isCurrentSong) {
            controller.previewSegmentSettings(seg)
        }
    }

    fun updateDraft(transform: (SongSpatialSegment) -> SongSpatialSegment) {
        val changed = transform(draft)
        val idx = selectedSegmentIndex
        if (idx != null && idx in preset.segments.indices) {
            val updatedList = preset.segments.toMutableList()
            updatedList[idx] = changed
            updatedList.sortBy { it.startMs }
            preset = preset.copy(segments = updatedList)
            selectedSegmentIndex = updatedList.indexOf(changed).takeIf { it >= 0 }
        } else {
            preset = preset.copy(
                eightDEnabled = changed.eightDEnabled,
                liveSpaceEnabled = changed.effectiveLiveSpace,
                outputProfile = changed.outputProfile,
                carSeatPosition = changed.carSeatPosition,
                spatialPattern = changed.spatialPattern,
                orbitSpeedSeconds = changed.orbitSpeedSeconds,
                orbitRadius = changed.orbitRadius,
                spatialDepth = changed.spatialDepth,
                panWidth = changed.panWidth,
                warmth = changed.warmth,
                liveSpacePreset = changed.liveSpacePreset,
                liveSpaceTone = changed.liveSpaceTone,
                liveSpaceWidth = changed.liveSpaceWidth,
                liveSpaceDepth = changed.liveSpaceDepth,
                liveSpaceSpeed = if (changed.effectiveLiveSpace) changed.playbackSpeed else preset.liveSpaceSpeed,
                liveSpacePreservePitch = changed.liveSpacePreservePitch,
                pitchSemitones = changed.pitchSemitones,
                playbackSpeed = changed.playbackSpeed,
            )
        }
        preview(changed)
    }

    fun addSegmentAtPlayhead() {
        val pos = currentPosMs.coerceIn(0L, durationMs)
        val existing = preset.segmentAt(pos)
        val list = preset.segments.toMutableList()
        if (existing != null && pos > existing.startMs) {
            val i = list.indexOf(existing)
            list[i] = existing.copy(endMs = pos)
            val next = draft.copy(startMs = pos, endMs = existing.endMs)
            list.add(next)
            list.sortBy { it.startMs }
            preset = preset.copy(segments = list)
            selectedSegmentIndex = list.indexOf(next)
            preview(next)
        } else if (existing?.startMs == pos) {
            selectedSegmentIndex = list.indexOf(existing)
        } else {
            val next = draft.copy(startMs = pos, endMs = null)
            list.add(next)
            list.sortBy { it.startMs }
            preset = preset.copy(segments = list)
            selectedSegmentIndex = list.indexOf(next)
            preview(next)
        }
    }

    fun applyToWholeSong() {
        val seg = draft
        selectedSegmentIndex = null
        preset = preset.copy(
            segments = emptyList(),
            eightDEnabled = seg.eightDEnabled,
            liveSpaceEnabled = seg.effectiveLiveSpace,
            outputProfile = seg.outputProfile,
            carSeatPosition = seg.carSeatPosition,
            spatialPattern = seg.spatialPattern,
            orbitSpeedSeconds = seg.orbitSpeedSeconds,
            orbitRadius = seg.orbitRadius,
            spatialDepth = seg.spatialDepth,
            panWidth = seg.panWidth,
            warmth = seg.warmth,
            liveSpacePreset = seg.liveSpacePreset,
            liveSpaceTone = seg.liveSpaceTone,
            liveSpaceWidth = seg.liveSpaceWidth,
            liveSpaceDepth = seg.liveSpaceDepth,
            liveSpaceSpeed = if (seg.effectiveLiveSpace) seg.playbackSpeed else preset.liveSpaceSpeed,
            liveSpacePreservePitch = seg.liveSpacePreservePitch,
            pitchSemitones = seg.pitchSemitones,
            playbackSpeed = seg.playbackSpeed,
        )
        preview(seg)
    }

    fun updateBoundary(start: Boolean, valueMs: Long) {
        val cur = selectedSeg ?: return
        val idx = selectedSegmentIndex ?: return
        val bounded = valueMs.coerceIn(0L, durationMs)
        val updated = if (start) {
            if (bounded < (cur.endMs ?: durationMs)) cur.copy(startMs = bounded) else cur
        } else {
            if (bounded > cur.startMs) cur.copy(endMs = bounded) else cur.copy(endMs = null)
        }
        val list = preset.segments.toMutableList()
        list[idx] = updated
        list.sortBy { it.startMs }
        preset = preset.copy(segments = list)
        selectedSegmentIndex = list.indexOf(updated).takeIf { it >= 0 }
        preview(updated)
    }

    fun deleteSelectedSegment() {
        val idx = selectedSegmentIndex ?: return
        val list = preset.segments.toMutableList()
        list.removeAt(idx)
        preset = preset.copy(segments = list)
        val nextIdx = if (list.isEmpty()) null else min(idx, list.lastIndex)
        selectedSegmentIndex = nextIdx
        val fallbackWholeSong = SongSpatialSegment(
            startMs = 0L,
            eightDEnabled = preset.eightDEnabled ?: baseSettings.eightDEnabled,
            liveSpaceEnabled = preset.liveSpaceEnabled ?: baseSettings.liveSpaceEnabled,
            pitchSemitones = preset.pitchSemitones ?: 0.0,
            playbackSpeed = preset.playbackSpeed ?: if (preset.liveSpaceEnabled == true) baseSettings.liveSpaceSpeed else 1.0,
            liveSpacePreservePitch = preset.liveSpacePreservePitch ?: baseSettings.liveSpacePreservePitch,
            outputProfile = preset.outputProfile ?: baseSettings.outputProfile,
            carSeatPosition = preset.carSeatPosition ?: baseSettings.carSeatPosition,
            spatialPattern = preset.spatialPattern ?: baseSettings.spatialPattern,
            orbitSpeedSeconds = preset.orbitSpeedSeconds ?: baseSettings.orbitSpeedSeconds,
            orbitRadius = preset.orbitRadius ?: baseSettings.orbitRadius,
            spatialDepth = preset.spatialDepth ?: baseSettings.spatialDepth,
            panWidth = preset.panWidth ?: baseSettings.panWidth,
            warmth = preset.warmth ?: baseSettings.warmth,
            liveSpacePreset = preset.liveSpacePreset ?: baseSettings.liveSpacePreset,
            liveSpaceTone = preset.liveSpaceTone ?: baseSettings.liveSpaceTone,
            liveSpaceWidth = preset.liveSpaceWidth ?: baseSettings.liveSpaceWidth,
            liveSpaceDepth = preset.liveSpaceDepth ?: baseSettings.liveSpaceDepth,
        )
        preview(nextIdx?.let { list[it] } ?: fallbackWholeSong)
    }

    Scaffold(
        topBar = {
            TopAppBar(
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                    titleContentColor = MaterialTheme.colorScheme.onSurface,
                    navigationIconContentColor = MaterialTheme.colorScheme.onSurface,
                    actionIconContentColor = MaterialTheme.colorScheme.onSurface,
                ),
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Back")
                    }
                },
                title = { Text(strings.namsIdea) },
                actions = {
                    if (song.hasSpatialPreset) {
                        IconButton(onClick = { showClearDialog = true }) {
                            Icon(Icons.Rounded.DeleteOutline, contentDescription = strings.delete)
                        }
                    }
                    Button(
                        onClick = {
                            saved = true
                            controller.saveSongSpatialPreset(song.id, preset)
                            onBack()
                        },
                        colors = namsButtonColors(),
                        modifier = Modifier.padding(end = 12.dp),
                    ) {
                        Icon(Icons.Rounded.Save, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(6.dp))
                        Text(strings.save)
                    }
                },
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .verticalScroll(rememberScrollState())
                .padding(start = 16.dp, top = 8.dp, end = 16.dp, bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            // 1. Track preview card
            NamsSectionCard {
                Column(modifier = Modifier.padding(14.dp)) {
                    Text(
                        song.title,
                        style = MaterialTheme.typography.titleLarge,
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                    Text(
                        song.artist,
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        IconButton(
                            onClick = {
                                if (isCurrentSong) {
                                    controller.togglePlayPause()
                                    preview(draft)
                                } else {
                                    controller.playFromList(listOf(song), 0)
                                }
                            },
                        ) {
                            Icon(
                                imageVector = if (isCurrentSong && uiState.isPlaying) {
                                    Icons.Rounded.PauseCircleFilled
                                } else {
                                    Icons.Rounded.PlayCircleFilled
                                },
                                contentDescription = if (uiState.isPlaying) strings.pause else strings.play,
                                tint = accentText,
                                modifier = Modifier.size(38.dp),
                            )
                        }
                        NamsSlider(
                            value = currentPosMs.toFloat(),
                            valueRange = 0f..durationMs.toFloat(),
                            onValueChange = { value ->
                                if (isCurrentSong) {
                                    controller.seekTo(value.roundToLong())
                                    preview(draft)
                                }
                            },
                            modifier = Modifier.weight(1f),
                        )
                        Spacer(Modifier.width(6.dp))
                        Text(
                            text = "${formatDurationPadded(currentPosMs)} / ${formatDurationPadded(durationMs)}",
                            style = MaterialTheme.typography.bodySmall.copy(fontFeatureSettings = "tnum"),
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }

            // 2. Interactive 68dp colored Timeline card
            NamsSectionCard {
                Column(modifier = Modifier.padding(12.dp)) {
                    Text(
                        strings.namsIdeaTimeline,
                        style = MaterialTheme.typography.titleMedium,
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                    Spacer(Modifier.height(8.dp))
                    val normalBarColor = MaterialTheme.colorScheme.surfaceContainerHighest.toArgb()
                    val playheadColor = accentText.toArgb()
                    val density = LocalDensity.current
                    Canvas(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(68.dp)
                            .pointerInput(preset.segments, durationMs) {
                                detectTapGestures { offset ->
                                    val ms = ((offset.x / size.width.coerceAtLeast(1)) * durationMs)
                                        .roundToLong()
                                        .coerceIn(0L, durationMs)
                                    val hit = preset.segmentAt(ms)
                                    if (hit != null) {
                                        selectedSegmentIndex = preset.segments.indexOf(hit)
                                        if (isCurrentSong) {
                                            controller.seekTo(hit.startMs)
                                            preview(hit)
                                        }
                                    }
                                }
                            },
                    ) {
                        val d = density.density
                        val top = 14f * d
                        val h = 40f * d
                        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = normalBarColor }
                        val segPaint = Paint(Paint.ANTI_ALIAS_FLAG)
                        val outlinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                            color = android.graphics.Color.WHITE
                            style = Paint.Style.STROKE
                            strokeWidth = 2f * d
                        }
                        val playheadPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                            color = playheadColor
                            strokeWidth = 2f * d
                        }
                        val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                            color = 0xFF06162D.toInt()
                            textSize = 10f * d
                            typeface = Typeface.DEFAULT_BOLD
                        }
                        drawIntoCanvas { c ->
                            val nc = c.nativeCanvas
                            nc.drawRoundRect(RectF(0f, top, size.width, top + h), 9f * d, 9f * d, bgPaint)
                            preset.segments.forEachIndexed { idx, seg ->
                                val x0 = ((seg.startMs.toFloat() / durationMs.toFloat()) * size.width)
                                    .coerceIn(0f, size.width)
                                val x1 = (((seg.endMs ?: durationMs).toFloat() / durationMs.toFloat()) * size.width)
                                    .coerceIn(x0, size.width)
                                val rect = RectF(x0, top, max(x0 + 2f, x1), top + h)
                                segPaint.color = when {
                                    seg.eightDEnabled -> 0xFF43E0D3.toInt()
                                    seg.effectiveLiveSpace -> 0xFF5DE2A5.toInt()
                                    else -> 0xFF7890A8.toInt()
                                }
                                nc.drawRoundRect(rect, 7f * d, 7f * d, segPaint)
                                if (selectedSegmentIndex == idx) {
                                    val inset = RectF(rect.left + d, rect.top + d, rect.right - d, rect.bottom - d)
                                    nc.drawRoundRect(inset, 7f * d, 7f * d, outlinePaint)
                                }
                                val timeStr = formatDurationPadded(seg.startMs)
                                val pitchStr = if (abs(seg.pitchSemitones) < 0.01) {
                                    ""
                                } else {
                                    " ${if (seg.pitchSemitones > 0) "+" else ""}${seg.pitchSemitones.roundToInt()} st"
                                }
                                val label = "$timeStr$pitchStr"
                                val tw = textPaint.measureText(label)
                                if (tw <= rect.width() - 6f * d) {
                                    val fm = textPaint.fontMetrics
                                    val baseline = top + h * 0.5f - (fm.ascent + fm.descent) * 0.5f
                                    nc.drawText(label, x0 + 4f * d, baseline, textPaint)
                                }
                            }
                            // Subtle playhead indicator so the user sees the exact split point
                            val playX = ((currentPosMs.toFloat() / durationMs.toFloat()) * size.width)
                                .coerceIn(2f * d, (size.width - 2f * d).coerceAtLeast(2f * d))
                            nc.drawLine(playX, top - 6f * d, playX, top + h + 4f * d, playheadPaint)
                            nc.drawCircle(playX, top - 6f * d, 3.2f * d, playheadPaint)
                        }
                    }
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                    ) {
                        Text(
                            formatDurationPadded(0L),
                            style = MaterialTheme.typography.bodySmall.copy(fontFeatureSettings = "tnum"),
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Text(
                            formatDurationPadded(durationMs),
                            style = MaterialTheme.typography.bodySmall.copy(fontFeatureSettings = "tnum"),
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }

            // 3. Add segment / Apply to whole song row
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                FilledTonalButton(
                    onClick = ::addSegmentAtPlayhead,
                    colors = namsTonalButtonColors(),
                ) {
                    Icon(Icons.Rounded.Add, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(6.dp))
                    Text("${strings.namsIdeaAddSegment} · ${formatDurationPadded(currentPosMs)}")
                }
                OutlinedButton(
                    onClick = ::applyToWholeSong,
                    colors = namsOutlinedButtonColors(isDark),
                    border = namsOutlinedButtonBorder(isDark),
                ) {
                    Icon(Icons.Rounded.AllInclusive, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(strings.namsIdeaApplyWholeSong)
                }
            }

            // 4. Segment / Whole-song Editor Card
            val mode = when {
                draft.eightDEnabled -> NamsIdeaSpatialMode.EIGHT_D
                draft.effectiveLiveSpace -> NamsIdeaSpatialMode.LIVE_SPACE
                else -> NamsIdeaSpatialMode.OFF
            }
            NamsSectionCard {
                Column(
                    modifier = Modifier.padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Text(
                        text = if (editingSegment) strings.namsIdeaSegmentSettings else strings.namsIdeaWholeSong,
                        style = MaterialTheme.typography.titleLarge,
                    )

                    if (selectedSeg != null) {
                        val idx = selectedSegmentIndex!!
                        val isLast = idx == preset.segments.lastIndex
                        val end = selectedSeg.endMs ?: durationMs
                        val endLabel = if (selectedSeg.endMs == null || (isLast && end >= durationMs)) {
                            strings.namsIdeaEndOfSong
                        } else {
                            formatDurationPadded(end)
                        }
                        Text(
                            "${strings.namsIdeaFrom} ${formatDurationPadded(selectedSeg.startMs)}  →  ${strings.namsIdeaTo} $endLabel",
                            style = MaterialTheme.typography.bodyMedium,
                        )
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                            TextButton(
                                onClick = { updateBoundary(start = true, valueMs = currentPosMs) },
                                colors = namsTextButtonColors(isDark),
                            ) {
                                Text("${strings.namsIdeaSetStart} ${formatDurationPadded(currentPosMs)}")
                            }
                            TextButton(
                                onClick = { updateBoundary(start = false, valueMs = currentPosMs) },
                                colors = namsTextButtonColors(isDark),
                            ) {
                                Text("${strings.namsIdeaSetEnd} ${formatDurationPadded(currentPosMs)}")
                            }
                        }
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(strings.namsIdeaFrom, style = MaterialTheme.typography.bodyMedium)
                            IconButton(onClick = { updateBoundary(start = true, valueMs = max(0L, selectedSeg.startMs - 1000L)) }) {
                                Icon(Icons.Rounded.RemoveCircleOutline, contentDescription = "-1s")
                            }
                            IconButton(onClick = { updateBoundary(start = true, valueMs = min(end - 1L, selectedSeg.startMs + 1000L)) }) {
                                Icon(Icons.Rounded.AddCircleOutline, contentDescription = "+1s")
                            }
                            Spacer(Modifier.weight(1f))
                            Text(strings.namsIdeaTo, style = MaterialTheme.typography.bodyMedium)
                            IconButton(onClick = { updateBoundary(start = false, valueMs = max(selectedSeg.startMs + 1L, end - 1000L)) }) {
                                Icon(Icons.Rounded.RemoveCircleOutline, contentDescription = "-1s")
                            }
                            IconButton(onClick = { updateBoundary(start = false, valueMs = min(durationMs, end + 1000L)) }) {
                                Icon(Icons.Rounded.AddCircleOutline, contentDescription = "+1s")
                            }
                        }
                    }

                    // Pitch slider (-12..+12 st)
                    IdeaValueSlider(
                        title = strings.namsIdeaPitch,
                        value = draft.pitchSemitones.toFloat(),
                        valueRange = -12f..12f,
                        steps = 47,
                        valueLabel = if (abs(draft.pitchSemitones) < 0.01) {
                            "0.0 st (${strings.namsIdeaOriginalPitch})"
                        } else {
                            "${if (draft.pitchSemitones > 0) "+" else ""}${"%.1f".format(draft.pitchSemitones)} st"
                        },
                        onValueChange = { v -> updateDraft { it.copy(pitchSemitones = (v * 2f).roundToInt() / 2.0) } },
                        trailing = {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                IconButton(onClick = { preview(draft) }) {
                                    Icon(Icons.Rounded.PlayArrow, contentDescription = "Preview")
                                }
                                IconButton(onClick = { updateDraft { it.copy(pitchSemitones = 0.0) } }) {
                                    Icon(Icons.Rounded.RestartAlt, contentDescription = "Reset")
                                }
                            }
                        },
                    )

                    // Speed slider (0.50..1.25x)
                    IdeaValueSlider(
                        title = strings.namsIdeaSpeed,
                        value = draft.playbackSpeed.toFloat(),
                        valueRange = LIVE_SPACE_MIN_SPEED.toFloat()..LIVE_SPACE_MAX_SPEED.toFloat(),
                        steps = 74,
                        valueLabel = "${"%.2f".format(draft.playbackSpeed)}x",
                        onValueChange = { v -> updateDraft { it.copy(playbackSpeed = (v * 100f).roundToInt() / 100.0) } },
                        trailing = {
                            IconButton(onClick = { updateDraft { it.copy(playbackSpeed = 1.0) } }) {
                                Icon(Icons.Rounded.RestartAlt, contentDescription = "Reset")
                            }
                        },
                    )

                    // Spatial mode selector
                    Text(strings.namsIdeaSpatialMode, style = MaterialTheme.typography.titleMedium)
                    SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
                        listOf(
                            NamsIdeaSpatialMode.OFF to strings.off,
                            NamsIdeaSpatialMode.EIGHT_D to strings.eightDShort,
                            NamsIdeaSpatialMode.LIVE_SPACE to strings.spaceLabel,
                        ).forEachIndexed { i, (item, label) ->
                            SegmentedButton(
                                selected = mode == item,
                                onClick = {
                                    updateDraft {
                                        it.copy(
                                            eightDEnabled = item == NamsIdeaSpatialMode.EIGHT_D,
                                            liveSpaceEnabled = item == NamsIdeaSpatialMode.LIVE_SPACE,
                                        )
                                    }
                                },
                                shape = SegmentedButtonDefaults.itemShape(i, 3),
                                colors = namsSegmentedButtonColors(isDark),
                            ) { Text(label) }
                        }
                    }

                    // 8D controls
                    if (mode == NamsIdeaSpatialMode.EIGHT_D) {
                        IdeaDropdown(
                            label = strings.spaceOutputProfile,
                            value = draft.outputProfile,
                            values = SpatialOutputProfile.entries,
                            display = strings::outputProfileLabel,
                            onSelected = { p -> updateDraft { it.copy(outputProfile = p) } },
                        )
                        IdeaDropdown(
                            label = strings.spacePattern,
                            value = draft.spatialPattern,
                            values = SpatialPatternKind.entries,
                            display = strings::spatialPatternLabel,
                            onSelected = { p -> updateDraft { it.copy(spatialPattern = p) } },
                        )
                        IdeaValueSlider(
                            title = strings.orbitSpeed,
                            value = draft.orbitSpeedSeconds.toFloat(),
                            valueRange = 1f..120f,
                            steps = 118,
                            valueLabel = strings.seconds(draft.orbitSpeedSeconds),
                            onValueChange = { v -> updateDraft { it.copy(orbitSpeedSeconds = v.roundToInt()) } },
                        )
                        IdeaValueSlider(
                            title = strings.spaceWidth,
                            value = draft.panWidth.toFloat(),
                            valueRange = 0f..1f,
                            steps = 99,
                            valueLabel = "${(draft.panWidth * 100).roundToInt()}%",
                            onValueChange = { v -> updateDraft { it.copy(panWidth = v.toDouble()) } },
                        )
                        IdeaValueSlider(
                            title = strings.spaceLiveUnderwaterDepth,
                            value = draft.spatialDepth.toFloat(),
                            valueRange = 0f..1f,
                            steps = 99,
                            valueLabel = "${(draft.spatialDepth * 100).roundToInt()}%",
                            onValueChange = { v -> updateDraft { it.copy(spatialDepth = v.toDouble()) } },
                        )
                        IdeaValueSlider(
                            title = strings.spaceWarmth,
                            value = draft.warmth.toFloat(),
                            valueRange = -3f..3f,
                            steps = 59,
                            valueLabel = "%.1f".format(draft.warmth),
                            onValueChange = { v -> updateDraft { it.copy(warmth = v.toDouble()) } },
                        )
                    }

                    // Live Space controls
                    if (mode == NamsIdeaSpatialMode.LIVE_SPACE) {
                        IdeaDropdown(
                            label = strings.namsIdeaRoom,
                            value = draft.liveSpacePreset,
                            values = SpatialLiveRoomPreset.entries,
                            display = { strings.liveSpacePresetLabel(it, compact = false) },
                            onSelected = { room ->
                                updateDraft { cur ->
                                    val defaults = liveSpaceDefaultsFor(room)
                                    if (defaults != null) {
                                        cur.copy(
                                            liveSpacePreset = room,
                                            liveSpaceTone = defaults.tone,
                                            liveSpaceWidth = defaults.width,
                                            liveSpaceDepth = defaults.depth,
                                            playbackSpeed = defaults.speed,
                                            liveSpacePreservePitch = defaults.preservePitch,
                                        )
                                    } else {
                                        cur.copy(
                                            liveSpacePreset = room,
                                            playbackSpeed = liveSpaceSpeedAfterPresetChange(
                                                from = cur.liveSpacePreset,
                                                to = room,
                                                currentSpeed = cur.playbackSpeed,
                                            ),
                                        )
                                    }
                                }
                            },
                        )
                        IdeaDropdown(
                            label = strings.spaceLiveTone,
                            value = draft.liveSpaceTone,
                            values = SpatialLiveTonePreset.entries,
                            display = strings::liveSpaceToneLabel,
                            onSelected = { tone -> updateDraft { it.copy(liveSpaceTone = tone) } },
                        )
                        IdeaValueSlider(
                            title = strings.spaceLiveWidth,
                            value = draft.liveSpaceWidth.toFloat(),
                            valueRange = 0f..1f,
                            steps = 99,
                            valueLabel = "${(draft.liveSpaceWidth * 100).roundToInt()}%",
                            onValueChange = { v -> updateDraft { it.copy(liveSpaceWidth = v.toDouble()) } },
                        )
                        IdeaValueSlider(
                            title = strings.spaceLiveDepth,
                            value = draft.liveSpaceDepth.toFloat(),
                            valueRange = 0f..1f,
                            steps = 99,
                            valueLabel = "${(draft.liveSpaceDepth * 100).roundToInt()}%",
                            onValueChange = { v -> updateDraft { it.copy(liveSpaceDepth = v.toDouble()) } },
                        )
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(strings.spaceLivePitchPreserve, modifier = Modifier.weight(1f))
                            Switch(
                                checked = draft.liveSpacePreservePitch,
                                onCheckedChange = { checked -> updateDraft { it.copy(liveSpacePreservePitch = checked) } },
                                colors = namsSwitchColors(isDark),
                            )
                        }
                    }

                    if (editingSegment) {
                        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                            TextButton(
                                onClick = ::deleteSelectedSegment,
                                colors = namsTextButtonColors(isDark),
                            ) {
                                Icon(Icons.Rounded.DeleteOutline, contentDescription = null, modifier = Modifier.size(18.dp))
                                Spacer(Modifier.width(6.dp))
                                Text(strings.namsIdeaDeleteSegment)
                            }
                        }
                    }
                }
            }
        }
    }

    if (showClearDialog) {
        AlertDialog(
            onDismissRequest = { showClearDialog = false },
            containerColor = MaterialTheme.colorScheme.surfaceContainer,
            title = { Text(strings.clearPresetTitle) },
            text = { Text(strings.clearPresetConfirmation(song.title)) },
            confirmButton = {
                Button(
                    onClick = {
                        showClearDialog = false
                        saved = true
                        controller.saveSongSpatialPreset(song.id, null)
                        onBack()
                    },
                    colors = namsButtonColors(),
                ) { Text(strings.delete) }
            },
            dismissButton = {
                TextButton(
                    onClick = { showClearDialog = false },
                    colors = namsTextButtonColors(isDark),
                ) { Text(strings.cancel) }
            },
        )
    }
}

@Composable
private fun IdeaValueSlider(
    title: String,
    value: Float,
    valueRange: ClosedFloatingPointRange<Float>,
    steps: Int,
    valueLabel: String,
    onValueChange: (Float) -> Unit,
    trailing: (@Composable () -> Unit)? = null,
) {
    Column(modifier = Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                title,
                color = MaterialTheme.colorScheme.onSurface,
                modifier = Modifier.weight(1f),
            )
            Text(
                text = valueLabel,
                color = namsAccentTextColor(),
                fontWeight = FontWeight.SemiBold,
            )
            if (trailing != null) trailing()
        }
        NamsSlider(
            value = value.coerceIn(valueRange.start, valueRange.endInclusive),
            valueRange = valueRange,
            steps = steps,
            onValueChange = onValueChange,
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun <T> IdeaDropdown(
    label: String,
    value: T,
    values: List<T>,
    display: (T) -> String,
    onSelected: (T) -> Unit,
    modifier: Modifier = Modifier,
) {
    val isDark = LocalNamsIsDark.current
    var expanded by remember { mutableStateOf(false) }
    ExposedDropdownMenuBox(
        expanded = expanded,
        onExpandedChange = { expanded = !expanded },
        modifier = modifier.fillMaxWidth(),
    ) {
        OutlinedTextField(
            value = display(value),
            onValueChange = {},
            readOnly = true,
            label = { Text(label) },
            trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded = expanded) },
            shape = RoundedCornerShape(16.dp),
            colors = namsTextFieldColors(isDark),
            modifier = Modifier
                .fillMaxWidth()
                .menuAnchor(MenuAnchorType.PrimaryNotEditable),
        )
        ExposedDropdownMenu(
            expanded = expanded,
            onDismissRequest = { expanded = false },
            containerColor = if (isDark) OceanRaised else OceanLightBg,
            shape = RoundedCornerShape(16.dp),
            border = BorderStroke(1.dp, namsSubtleAqua(isDark)),
        ) {
            values.forEach { item ->
                DropdownMenuItem(
                    text = { Text(display(item), color = MaterialTheme.colorScheme.onSurface) },
                    onClick = {
                        expanded = false
                        onSelected(item)
                    },
                )
            }
        }
    }
}
