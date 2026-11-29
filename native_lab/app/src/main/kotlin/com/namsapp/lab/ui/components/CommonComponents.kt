package com.namsapp.lab.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Label
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.namsapp.lab.audio.AudioEngineTelemetry
import com.namsapp.lab.domain.LeastPlayedImbalanceEvent
import com.namsapp.lab.domain.LibraryTab
import com.namsapp.lab.domain.Song
import com.namsapp.lab.ui.ocean.OceanVideoDiagnostics
import com.namsapp.lab.ui.theme.LocalNamsIsDark
import com.namsapp.lab.ui.theme.NamsStrings
import com.namsapp.lab.ui.theme.OceanAqua
import com.namsapp.lab.ui.theme.OceanDeep
import com.namsapp.lab.ui.theme.namsAccentTextColor
import com.namsapp.lab.ui.theme.namsButtonColors
import com.namsapp.lab.ui.theme.namsCardFill
import com.namsapp.lab.ui.theme.namsCheckboxColors
import com.namsapp.lab.ui.theme.namsSubtleAqua
import com.namsapp.lab.ui.theme.namsTextButtonColors

fun formatDuration(ms: Long): String {
    val totalSec = (ms / 1000L).coerceAtLeast(0L)
    val mins = totalSec / 60L
    val secs = totalSec % 60L
    return "%d:%02d".format(mins, secs)
}

fun formatDurationPadded(ms: Long): String {
    val totalSec = (ms / 1000L).coerceAtLeast(0L)
    val mins = totalSec / 60L
    val secs = totalSec % 60L
    return "%02d:%02d".format(mins, secs)
}

@Composable
fun AudioTelemetryDiagnosticCard(
    telemetry: AudioEngineTelemetry,
    strings: NamsStrings,
    animatedBackgroundEnabled: Boolean? = null,
    modifier: Modifier = Modifier,
) {
    val isDark = LocalNamsIsDark.current
    val halText = when (telemetry.halSupportsTrackOffload) {
        true -> strings.diagSupported
        false -> strings.diagUnsupported
        null -> "—"
    }
    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(20.dp),
        color = namsCardFill(isDark),
        border = BorderStroke(1.dp, namsSubtleAqua(isDark)),
    ) {
        Column(
            modifier = Modifier.padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(
                text = strings.diagTitle,
                style = MaterialTheme.typography.titleSmall,
                color = namsAccentTextColor(isDark),
                fontWeight = FontWeight.Bold,
            )
            DiagnosticRow(strings.diagActivePipeline, telemetry.badgeText)
            DiagnosticRow(strings.diagHalSupport, halText)
            DiagnosticRow(
                strings.diagHwOffloadActive,
                if (telemetry.hardwareOffloadActive) strings.diagYes else strings.diagNo,
            )
            DiagnosticRow(
                strings.diagCpuSleepCount,
                if (telemetry.sleepingForOffload) "${strings.diagYes} (${telemetry.offloadSleepCount})"
                else "${telemetry.offloadSleepCount}",
            )
            DiagnosticRow(
                strings.diagHandoffCount,
                "${telemetry.handoffCount} (${telemetry.lastHandoffLatencyMs}ms · ${telemetry.lastHandoffReason})",
            )
            if (telemetry.offloadBlockedReason != null) {
                DiagnosticRow(strings.diagBlockReason, telemetry.offloadBlockedReason)
            }
            DiagnosticRow(
                strings.diagScreenState,
                if (telemetry.screenOff) strings.diagScreenOff else strings.diagScreenOn,
            )
            DiagnosticRow(
                strings.diagProcessRam,
                if (telemetry.processRssMb > 0) "${telemetry.processRssMb} MB" else "—",
            )
            if (animatedBackgroundEnabled != null) {
                DiagnosticRow(
                    strings.animatedBg,
                    if (animatedBackgroundEnabled) {
                        if (strings.isEn) "ON" else "BẬT"
                    } else {
                        if (strings.isEn) "OFF" else "TẮT"
                    },
                )
            }
            DiagnosticRow(
                if (strings.isEn) "Ocean videos (wave/eye)" else "Video biển (sóng/mắt)",
                "${OceanVideoDiagnostics.waveStatus} · ${OceanVideoDiagnostics.eyeStatus}",
            )
        }
    }
}

@Composable
private fun DiagnosticRow(label: String, value: String) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(
            text = label,
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Spacer(Modifier.width(8.dp))
        Text(
            text = value,
            style = MaterialTheme.typography.bodySmall,
            fontWeight = FontWeight.Medium,
            color = MaterialTheme.colorScheme.onSurface,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/**
 * Exact 1:1 port of `_MiniPlayer` from `lib/presentation/home_screen.dart` lines 1456-1538.
 */
@Composable
fun MiniPlayerBar(
    song: Song,
    isPlaying: Boolean,
    isDark: Boolean,
    onOpenNowPlaying: () -> Unit,
    onTogglePlay: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val accentText = namsAccentTextColor(isDark)
    val shape = RoundedCornerShape(24.dp)
    val bgBrush = Brush.linearGradient(
        colors = if (isDark) {
            listOf(Color(0xFF0D2646).copy(alpha = 0.94f), Color(0xFF07162C).copy(alpha = 0.94f))
        } else {
            listOf(Color(0xFFF4FBFC).copy(alpha = 0.96f), Color(0xFFEAF6F7).copy(alpha = 0.96f))
        },
    )
    val borderColor = if (isDark) OceanAqua.copy(alpha = 0.48f) else OceanAqua.copy(alpha = 0.56f)
    val circleBorder = if (isDark) OceanAqua.copy(alpha = 0.60f) else accentText.copy(alpha = 0.52f)

    Box(
        modifier = modifier
            .fillMaxWidth()
            .padding(start = 12.dp, top = 4.dp, end = 12.dp, bottom = 8.dp)
            .shadow(
                elevation = if (isDark) 10.dp else 6.dp,
                shape = shape,
                ambientColor = if (isDark) Color.Black.copy(alpha = 0.45f) else Color(0xFF0A3A4A).copy(alpha = 0.16f),
                spotColor = if (isDark) Color.Black.copy(alpha = 0.45f) else Color(0xFF0A3A4A).copy(alpha = 0.16f),
            )
            .clip(shape)
            .background(bgBrush)
            .border(1.dp, borderColor, shape)
            .clickable(onClick = onOpenNowPlaying),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                modifier = Modifier
                    .size(40.dp)
                    .border(1.dp, circleBorder, CircleShape),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = Icons.Rounded.GraphicEq,
                    contentDescription = null,
                    tint = accentText,
                )
            }
            Spacer(Modifier.width(14.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = song.title,
                    style = MaterialTheme.typography.bodyLarge,
                    fontWeight = FontWeight.Medium,
                    color = MaterialTheme.colorScheme.onSurface,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = song.artist,
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Spacer(Modifier.width(8.dp))
            Box(
                modifier = Modifier
                    .size(44.dp)
                    .border(1.dp, circleBorder, CircleShape),
                contentAlignment = Alignment.Center,
            ) {
                IconButton(onClick = onTogglePlay) {
                    Icon(
                        imageVector = if (isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                        contentDescription = "Play/Pause",
                        tint = MaterialTheme.colorScheme.onSurface,
                    )
                }
            }
        }
    }
}

/**
 * Clean HomeScreen song row (`72dp` height) without leading `01/02` numbering so long track titles
 * have maximum breathing room; shows a `Checkbox` in multi-select mode and a glowing aqua dot on the
 * currently playing track.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun HomeSongTile(
    index: Int,
    song: Song,
    tab: LibraryTab,
    isCurrent: Boolean,
    isSelecting: Boolean,
    selected: Boolean,
    strings: NamsStrings,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
    onPlayNext: () -> Unit,
    onAddToPlaylist: () -> Unit,
    onEditTags: () -> Unit,
    onSetRingtone: () -> Unit,
    onSetAlarm: () -> Unit,
) {
    val isDark = LocalNamsIsDark.current
    val accentText = namsAccentTextColor(isDark)
    var menuExpanded by remember { mutableStateOf(false) }

    val subtitleText = when (tab) {
        LibraryTab.FOLDERS -> "${song.folderName} · ${strings.viewsCount(song.playCount)}"
        LibraryTab.MOODS -> {
            val tagPrefix = if (song.moodTags.isEmpty()) "" else "${song.moodTags.joinToString(" · ")} · "
            "$tagPrefix${song.artist} · ${strings.viewsCount(song.playCount)}"
        }
        else -> "${song.artist} · ${formatDurationPadded(song.durationMs)} · ${strings.viewsCount(song.playCount)}"
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(72.dp)
            .combinedClickable(onClick = onClick, onLongClick = onLongClick)
            .padding(start = if (isSelecting) 12.dp else 18.dp, end = if (isSelecting) 16.dp else 18.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (isSelecting) {
            Checkbox(
                checked = selected,
                colors = namsCheckboxColors(),
                onCheckedChange = { onClick() },
            )
            Spacer(Modifier.width(6.dp))
        } else if (isCurrent) {
            Box(
                modifier = Modifier
                    .size(7.dp)
                    .clip(CircleShape)
                    .background(accentText),
            )
            Spacer(Modifier.width(10.dp))
        }

        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = song.title,
                style = MaterialTheme.typography.bodyLarge,
                color = if (isCurrent) accentText else MaterialTheme.colorScheme.onSurface,
                fontWeight = if (isCurrent) FontWeight.Bold else FontWeight.Normal,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(2.dp))
            Text(
                text = subtitleText,
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }

        if (!isSelecting) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box {
                    IconButton(
                        onClick = { menuExpanded = true },
                        modifier = Modifier.size(40.dp),
                    ) {
                        Icon(
                            Icons.Rounded.MoreVert,
                            contentDescription = "Options",
                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.size(22.dp),
                        )
                    }
                    NamsDropdownMenu(
                        expanded = menuExpanded,
                        onDismissRequest = { menuExpanded = false },
                    ) {
                        DropdownMenuItem(
                            text = { Text(strings.playNext, color = MaterialTheme.colorScheme.onSurface) },
                            onClick = { menuExpanded = false; onPlayNext() },
                        )
                        DropdownMenuItem(
                            text = { Text(strings.addToPlaylist, color = MaterialTheme.colorScheme.onSurface) },
                            onClick = { menuExpanded = false; onAddToPlaylist() },
                        )
                        DropdownMenuItem(
                            text = { Text(strings.setRingtone, color = MaterialTheme.colorScheme.onSurface) },
                            onClick = { menuExpanded = false; onSetRingtone() },
                        )
                        DropdownMenuItem(
                            text = { Text(strings.setAlarm, color = MaterialTheme.colorScheme.onSurface) },
                            onClick = { menuExpanded = false; onSetAlarm() },
                        )
                    }
                }
                IconButton(
                    onClick = onEditTags,
                    modifier = Modifier.size(40.dp),
                ) {
                    Icon(
                        Icons.AutoMirrored.Rounded.Label,
                        contentDescription = strings.editMood,
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(21.dp),
                    )
                }
            }
        }
    }
}

/**
 * Exact 1:1 port of `_AlphabetRail` (`lib/presentation/home_screen.dart` lines 1263-1308)
 * with a clean floating letter indicator bubble while actively scrubbing.
 */
@Composable
fun AlphabetRail(
    onLetter: (Char) -> Unit,
    modifier: Modifier = Modifier,
) {
    val letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ#"
    var railHeightPx by remember { mutableFloatStateOf(1f) }
    var activeLetter by remember { mutableStateOf<Char?>(null) }

    fun emitAt(y: Float) {
        val idx = ((y / railHeightPx) * letters.length).toInt().coerceIn(0, letters.lastIndex)
        val ch = letters[idx]
        activeLetter = ch
        onLetter(ch)
    }

    Row(
        modifier = modifier.fillMaxHeight(),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        activeLetter?.let { ch ->
            Surface(
                shape = CircleShape,
                color = OceanAqua,
                shadowElevation = 6.dp,
                modifier = Modifier
                    .padding(end = 8.dp)
                    .size(44.dp),
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Text(
                        text = ch.toString(),
                        color = OceanDeep,
                        fontWeight = FontWeight.ExtraBold,
                        fontSize = 18.sp,
                    )
                }
            }
        }

        Column(
            modifier = Modifier
                .width(20.dp)
                .fillMaxHeight()
                .background(MaterialTheme.colorScheme.surface.copy(alpha = 0.72f))
                .onSizeChanged { railHeightPx = it.height.toFloat().coerceAtLeast(1f) }
                .pointerInput(Unit) {
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        down.consume()
                        emitAt(down.position.y)
                        while (true) {
                            val event = awaitPointerEvent()
                            val change = event.changes.firstOrNull { it.id == down.id } ?: break
                            if (!change.pressed) break
                            change.consume()
                            emitAt(change.position.y)
                        }
                        activeLetter = null
                    }
                },
            verticalArrangement = Arrangement.SpaceEvenly,
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            letters.forEach { ch ->
                val isHit = activeLetter == ch
                Text(
                    text = ch.toString(),
                    fontSize = 8.sp,
                    lineHeight = 9.sp,
                    fontWeight = FontWeight.Bold,
                    color = if (isHit) {
                        namsAccentTextColor()
                    } else {
                        MaterialTheme.colorScheme.onSurface.copy(alpha = 0.80f)
                    },
                )
            }
        }
    }
}

@Composable
fun TagBadge(text: String, tint: Color) {
    val isDark = LocalNamsIsDark.current
    val effectiveTint = if (!isDark && tint == OceanAqua) namsAccentTextColor(false) else tint
    Surface(
        shape = RoundedCornerShape(999.dp),
        color = effectiveTint.copy(alpha = 0.14f),
        border = BorderStroke(0.8.dp, effectiveTint.copy(alpha = 0.44f)),
    ) {
        Text(
            text = text,
            style = MaterialTheme.typography.labelSmall,
            fontWeight = FontWeight.SemiBold,
            color = effectiveTint,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.dp),
        )
    }
}

@Composable
fun ImbalanceRescueDialog(
    event: LeastPlayedImbalanceEvent,
    strings: NamsStrings,
    onRescue: () -> Unit,
    onDismiss: () -> Unit,
) {
    val scope = if (event.moods.isEmpty()) null else event.moods.joinToString(", ")
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = MaterialTheme.colorScheme.surfaceContainer,
        title = { Text(strings.leastPlayedImbalanceTitle) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (scope != null) {
                    TagBadge(scope, OceanAqua)
                }
                Text(
                    if (strings.isEn) {
                        "Only \"${event.song.title}\" remains eligible (${event.blockedCount} other songs exceed the ${event.threshold}-play threshold). Rescue this song to restore balance?"
                    } else {
                        "Chỉ còn duy nhất bài \"${event.song.title}\" hợp lệ (${event.blockedCount} bài khác đều vượt ngưỡng ${event.threshold} lượt nghe). Bạn có muốn cứu bài này để khôi phục cân bằng không?"
                    },
                )
            }
        },
        confirmButton = {
            Button(
                onClick = onRescue,
                colors = namsButtonColors(),
            ) { Text(strings.leastPlayedImbalanceRescueAction) }
        },
        dismissButton = {
            TextButton(
                onClick = onDismiss,
                colors = namsTextButtonColors(),
            ) { Text(strings.leastPlayedImbalanceLaterAction) }
        },
    )
}
