package com.namsapp.lab.ui.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Shuffle
import androidx.compose.material.icons.rounded.Waves
import androidx.compose.material3.CenterAlignedTopAppBar
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.namsapp.lab.audio.MusicController
import com.namsapp.lab.audio.MusicUiState
import com.namsapp.lab.domain.RepeatMode
import com.namsapp.lab.domain.Song
import com.namsapp.lab.ui.ocean.DolphinReefScene
import com.namsapp.lab.ui.theme.NamsStrings

/**
 * Exact 1:1 Android Native port of `QueueScreen` (`lib/presentation/queue_screen.dart`):
 * Underwater Dolphin Reef Sanctuary displaying the single preloaded upcoming song
 * carried by the articulated swimming Bottlenose Dolphin.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun QueueScreen(
    uiState: MusicUiState,
    controller: MusicController,
    strings: NamsStrings,
    isTopRoute: Boolean = true,
    onBack: () -> Unit,
) {
    val current = uiState.currentSong
    val queue = uiState.queue
    val queueIndex = uiState.queueIndex
    val isLoopingCurrent = uiState.settings.repeatMode == RepeatMode.FOREVER && current != null

    val nextSong: Song?
    val nextQueueIndex: Int?
    if (isLoopingCurrent) {
        nextSong = current
        nextQueueIndex = if (queueIndex in queue.indices) queueIndex else null
    } else if (queueIndex >= 0 && queueIndex + 1 < queue.size) {
        nextQueueIndex = queueIndex + 1
        nextSong = queue[nextQueueIndex]
    } else if (queue.isNotEmpty() && current == null) {
        nextQueueIndex = 0
        nextSong = queue.first()
    } else {
        nextQueueIndex = null
        nextSong = null
    }

    val isVi = !strings.isEn
    val badgeLabel = if (isLoopingCurrent) {
        if (isVi) "Đang lặp lại" else "Repeating"
    } else {
        if (isVi) "Bài tiếp theo" else "Up next"
    }
    val tapHint = if (isLoopingCurrent) {
        if (isVi) "Chạm cá heo để phát lại từ đầu" else "Tap dolphin to replay"
    } else {
        if (isVi) "Chạm cá heo để phát ngay" else "Tap dolphin to play now"
    }
    val isLeastPlayed = uiState.shuffleMode.isLeastPlayed

    fun playUpcoming() {
        if (nextSong == null) return
        if (isLoopingCurrent) {
            controller.seekTo(0L)
            if (!uiState.isPlaying) controller.play()
            return
        }
        if (nextQueueIndex != null) {
            controller.playQueueIndex(nextQueueIndex)
        } else {
            controller.play()
        }
    }

    Scaffold(
        containerColor = Color(0xFF03101F),
        topBar = {
            CenterAlignedTopAppBar(
                colors = TopAppBarDefaults.centerAlignedTopAppBarColors(
                    containerColor = Color.Transparent,
                    navigationIconContentColor = Color(0xE0E6F7FF),
                    titleContentColor = Color(0xF0EAF8FF),
                    actionIconContentColor = Color(0xE0E6F7FF),
                ),
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Back")
                    }
                },
                title = {
                    Text(
                        text = strings.queue,
                        style = MaterialTheme.typography.titleMedium.copy(
                            color = Color(0xF0EAF8FF),
                            fontWeight = FontWeight.SemiBold,
                            letterSpacing = 1.4.sp,
                        ),
                    )
                },
                actions = {
                    if (nextSong != null) {
                        IconButton(onClick = ::playUpcoming) {
                            Icon(Icons.Rounded.PlayArrow, contentDescription = strings.queuePlay)
                        }
                    }
                },
            )
        },
    ) { _ ->
        Box(modifier = Modifier.fillMaxSize()) {
            DolphinReefScene(
                animate = isTopRoute && uiState.settings.animatedBackgroundEnabled && uiState.appForeground,
                hasDolphinSong = nextSong != null,
                badgeLabel = badgeLabel,
                songTitle = nextSong?.title.orEmpty(),
                songSubtitle = if (nextSong == null) {
                    ""
                } else {
                    "${nextSong.artist} · ${strings.viewsCount(nextSong.playCount)}"
                },
                tapHint = tapHint,
                isLoopingCurrent = isLoopingCurrent,
                onDolphinTap = if (nextSong == null) null else ::playUpcoming,
            )

            if (nextSong == null) {
                Surface(
                    shape = RoundedCornerShape(20.dp),
                    color = Color(0xFF061E36).copy(alpha = 0.72f),
                    border = BorderStroke(1.dp, Color(0xFF5CEFE6).copy(alpha = 0.35f)),
                    modifier = Modifier
                        .align(Alignment.Center)
                        .padding(horizontal = 32.dp),
                ) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        modifier = Modifier.padding(horizontal = 22.dp, vertical = 16.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Waves,
                            contentDescription = null,
                            tint = Color(0xFF63F2EA),
                            modifier = Modifier.size(28.dp),
                        )
                        Spacer(Modifier.height(8.dp))
                        Text(
                            text = strings.queueEmpty,
                            textAlign = TextAlign.Center,
                            style = MaterialTheme.typography.titleSmall.copy(color = Color(0xFFEAF7FF)),
                        )
                    }
                }
            }

            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .navigationBarsPadding()
                    .padding(start = 18.dp, end = 18.dp, bottom = 18.dp),
            ) {
                if (current != null) {
                    Surface(
                        shape = RoundedCornerShape(999.dp),
                        color = Color(0xFF041629).copy(alpha = 0.68f),
                        border = BorderStroke(1.dp, Color(0xFF53DCE8).copy(alpha = 0.25f)),
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp),
                        ) {
                            Icon(
                                imageVector = if (uiState.isPlaying) Icons.Rounded.GraphicEq else Icons.Rounded.Pause,
                                contentDescription = null,
                                tint = Color(0xFF5CF5E8),
                                modifier = Modifier.size(16.dp),
                            )
                            Spacer(Modifier.width(8.dp))
                            Text(
                                text = "${if (isVi) "Đang phát" else "Playing"}: ${current.title}",
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                style = MaterialTheme.typography.labelMedium.copy(color = Color(0xD8D7F1FF)),
                                modifier = Modifier.weight(1f, fill = false),
                            )
                        }
                    }
                }
                if (nextSong != null) {
                    Spacer(Modifier.height(12.dp))
                    Row(
                        horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        OceanGlassActionPill(
                            icon = Icons.Rounded.PlayArrow,
                            label = if (isLoopingCurrent) {
                                if (isVi) "Phát lại" else "Replay"
                            } else {
                                if (isVi) "Phát ngay" else "Play next"
                            },
                            primary = true,
                            onClick = ::playUpcoming,
                        )
                        if (!isLoopingCurrent && nextQueueIndex != null) {
                            Spacer(Modifier.width(12.dp))
                            OceanGlassActionPill(
                                icon = if (isLeastPlayed) Icons.Rounded.Shuffle else Icons.Rounded.Close,
                                label = if (isLeastPlayed) {
                                    if (isVi) "Đổi bài khác" else "Swap next"
                                } else {
                                    strings.removeFromQueue
                                },
                                primary = false,
                                onClick = { controller.removeQueueItem(nextQueueIndex) },
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun OceanGlassActionPill(
    icon: ImageVector,
    label: String,
    primary: Boolean,
    onClick: () -> Unit,
) {
    val pillShape = RoundedCornerShape(999.dp)
    val contentColor = if (primary) Color(0xFF031929) else Color(0xFFE0F6FF)
    val borderColor = if (primary) {
        Color(0xFF9DFDF8).copy(alpha = 0.65f)
    } else {
        Color(0xFF56DCF0).copy(alpha = 0.35f)
    }

    Surface(
        shape = pillShape,
        color = Color.Transparent,
        border = BorderStroke(1.dp, borderColor),
        modifier = Modifier
            .then(
                if (primary) {
                    Modifier.drawBehind {
                        // Exact glowing aqua pill aura from `queue_screen.dart:406-412` (`#43E0D3 @ 0.28, blurRadius 16`)
                        drawRoundRect(
                            brush = Brush.radialGradient(
                                0.0f to Color(0xFF43E0D3).copy(alpha = 0.32f),
                                0.65f to Color(0xFF43E0D3).copy(alpha = 0.10f),
                                1.0f to Color.Transparent,
                                center = Offset(size.width * 0.5f, size.height * 0.5f),
                                radius = size.width * 0.72f,
                            ),
                            topLeft = Offset(-7.dp.toPx(), -7.dp.toPx()),
                            size = Size(size.width + 14.dp.toPx(), size.height + 14.dp.toPx()),
                            cornerRadius = CornerRadius(999f, 999f),
                        )
                    }
                } else {
                    Modifier
                },
            )
            .clip(pillShape)
            .then(
                if (primary) {
                    Modifier.background(Brush.horizontalGradient(listOf(Color(0xFF47E6DC), Color(0xFF33B9F0))))
                } else {
                    Modifier.background(Color(0xFF07233E).copy(alpha = 0.72f))
                },
            )
            .clickable(onClick = onClick),
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.padding(horizontal = 18.dp, vertical = 11.dp),
        ) {
            Icon(imageVector = icon, contentDescription = null, tint = contentColor, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(7.dp))
            Text(
                text = label,
                style = MaterialTheme.typography.labelLarge.copy(
                    color = contentColor,
                    fontWeight = FontWeight.Bold,
                ),
            )
        }
    }
}
