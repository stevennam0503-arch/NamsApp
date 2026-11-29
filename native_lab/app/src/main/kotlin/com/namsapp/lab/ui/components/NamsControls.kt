package com.namsapp.lab.ui.components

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
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SegmentedButtonColors
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.namsapp.lab.ui.theme.LocalNamsIsDark
import com.namsapp.lab.ui.theme.OceanAqua
import com.namsapp.lab.ui.theme.OceanDeep
import com.namsapp.lab.ui.theme.OceanLightBg
import com.namsapp.lab.ui.theme.OceanLightCard
import com.namsapp.lab.ui.theme.OceanRaised
import com.namsapp.lab.ui.theme.namsCardFill
import com.namsapp.lab.ui.theme.namsSubtleAqua
import kotlin.math.roundToInt

/**
 * Pixel-faithful replica of `nam.apk`'s Flutter Material 3 `Slider` (`app_theme.dart:70-74`):
 * - `4dp` slim rounded rail (`activeColor` + `activeColor @ 0.24` inactive)
 * - `20dp` solid circular thumb (`10dp` radius) with soft depth shadow & specular rim
 * - Smooth `20dp` translucent press halo (`activeColor @ 0.16`) while scrubbing
 * - Subtle discrete tick marks when `steps in 1..24`
 * Replaces Compose Material3 2025's chunky 16dp segmented bar slider across the entire app.
 */
@Composable
fun NamsSlider(
    value: Float,
    onValueChange: (Float) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    valueRange: ClosedFloatingPointRange<Float> = 0f..1f,
    steps: Int = 0,
    onValueChangeFinished: (() -> Unit)? = null,
    activeColor: Color = OceanAqua,
    inactiveColor: Color = activeColor.copy(alpha = 0.24f),
    thumbColor: Color = activeColor,
) {
    var widthPx by remember { mutableFloatStateOf(1f) }
    var isDragging by remember { mutableStateOf(false) }

    val latestOnValueChange by rememberUpdatedState(onValueChange)
    val latestOnFinished by rememberUpdatedState(onValueChangeFinished)
    val latestRange by rememberUpdatedState(valueRange)
    val latestSteps by rememberUpdatedState(steps)

    val span = (valueRange.endInclusive - valueRange.start).coerceAtLeast(1e-6f)
    val fraction = ((value - valueRange.start) / span).coerceIn(0f, 1f)

    val haloProgress by animateFloatAsState(
        targetValue = if (isDragging && enabled) 1f else 0f,
        animationSpec = tween(durationMillis = 140),
        label = "namsSliderHalo",
    )

    fun mapXToValue(xPx: Float, padPx: Float): Float {
        val usable = (widthPx - padPx * 2f).coerceAtLeast(1f)
        val rawFrac = ((xPx - padPx) / usable).coerceIn(0f, 1f)
        val snappedFrac = if (latestSteps > 0) {
            val divisions = latestSteps + 1
            (rawFrac * divisions).roundToInt().toFloat() / divisions.toFloat()
        } else {
            rawFrac
        }
        return latestRange.start + snappedFrac * (latestRange.endInclusive - latestRange.start)
    }

    Canvas(
        modifier = modifier
            .fillMaxWidth()
            .height(38.dp)
            .onSizeChanged { widthPx = it.width.toFloat().coerceAtLeast(1f) }
            .pointerInput(enabled) {
                if (!enabled) return@pointerInput
                val padPx = 10.dp.toPx()
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    isDragging = true
                    down.consume()
                    latestOnValueChange(mapXToValue(down.position.x, padPx))
                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        if (!change.pressed) break
                        change.consume()
                        latestOnValueChange(mapXToValue(change.position.x, padPx))
                    }
                    isDragging = false
                    latestOnFinished?.invoke()
                }
            },
    ) {
        val alphaScale = if (enabled) 1f else 0.42f
        val pad = 10.dp.toPx()
        val cy = size.height * 0.5f
        val startX = pad
        val endX = (size.width - pad).coerceAtLeast(startX + 1f)
        val thumbX = startX + (endX - startX) * fraction
        val trackStroke = 4.dp.toPx()

        // Inactive track
        drawLine(
            color = inactiveColor.copy(alpha = inactiveColor.alpha * alphaScale),
            start = Offset(startX, cy),
            end = Offset(endX, cy),
            strokeWidth = trackStroke,
            cap = StrokeCap.Round,
        )

        // Active track
        if (thumbX > startX) {
            drawLine(
                color = activeColor.copy(alpha = activeColor.alpha * alphaScale),
                start = Offset(startX, cy),
                end = Offset(thumbX, cy),
                strokeWidth = trackStroke,
                cap = StrokeCap.Round,
            )
        }

        // Subtle discrete tick marks (Flutter RoundSliderTickMarkShape)
        if (steps in 1..24) {
            val divisions = steps + 1
            val tickR = 1.4.dp.toPx()
            for (i in 0..divisions) {
                val tx = startX + (endX - startX) * (i.toFloat() / divisions.toFloat())
                val isActiveSide = tx <= thumbX
                drawCircle(
                    color = if (isActiveSide) {
                        OceanDeep.copy(alpha = 0.42f * alphaScale)
                    } else {
                        activeColor.copy(alpha = 0.45f * alphaScale)
                    },
                    radius = tickR,
                    center = Offset(tx, cy),
                )
            }
        }

        // Press/drag halo (Flutter overlayColor)
        if (haloProgress > 0.01f) {
            drawCircle(
                color = activeColor.copy(alpha = 0.18f * haloProgress),
                radius = 19.dp.toPx() * (0.72f + 0.28f * haloProgress),
                center = Offset(thumbX, cy),
            )
        }

        val thumbRadius = (9.5f + 1.0f * haloProgress).dp.toPx()

        // Soft drop shadow
        drawCircle(
            color = Color.Black.copy(alpha = 0.26f * alphaScale),
            radius = thumbRadius,
            center = Offset(thumbX, cy + 1.4.dp.toPx()),
        )

        // Solid circular thumb
        drawCircle(
            color = thumbColor.copy(alpha = thumbColor.alpha * alphaScale),
            radius = thumbRadius,
            center = Offset(thumbX, cy),
        )

        // Crisp specular highlight rim
        drawCircle(
            color = Color.White.copy(alpha = 0.34f * alphaScale),
            radius = thumbRadius - 0.5.dp.toPx(),
            center = Offset(thumbX, cy),
            style = Stroke(width = 0.9.dp.toPx()),
        )
    }
}

/**
 * Pixel-faithful replica of Flutter's `ChoiceChip` (no Compose M3 checkmark clutter,
 * crisp readable label on both Dark Ocean and Light Ocean backgrounds, optional long-press).
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun NamsChoiceChip(
    selected: Boolean,
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    onLongClick: (() -> Unit)? = null,
    enabled: Boolean = true,
    accentColor: Color = OceanAqua,
    leadingIcon: ImageVector? = null,
    shape: Shape = RoundedCornerShape(10.dp),
) {
    val isDark = LocalNamsIsDark.current
    val fill = when {
        !enabled -> MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.35f)
        selected -> accentColor.copy(alpha = if (isDark) 0.22f else 0.24f)
        else -> if (isDark) Color.White.copy(alpha = 0.06f) else OceanLightCard
    }
    val borderColor = when {
        !enabled -> MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.45f)
        selected -> accentColor.copy(alpha = if (isDark) 0.92f else 0.85f)
        else -> if (isDark) Color.White.copy(alpha = 0.18f) else Color(0xFF0A4052).copy(alpha = 0.22f)
    }
    val textColor = when {
        !enabled -> MaterialTheme.colorScheme.onSurface.copy(alpha = 0.38f)
        selected -> if (isDark) Color(0xFFF4FBFF) else OceanDeep
        else -> MaterialTheme.colorScheme.onSurface.copy(alpha = 0.88f)
    }
    val iconColor = when {
        !enabled -> MaterialTheme.colorScheme.onSurface.copy(alpha = 0.38f)
        selected -> if (isDark) accentColor else OceanDeep
        else -> MaterialTheme.colorScheme.onSurfaceVariant
    }

    val clickMod = if (onLongClick != null) {
        Modifier.combinedClickable(
            enabled = enabled,
            onClick = onClick,
            onLongClick = onLongClick,
        )
    } else {
        Modifier.clickable(enabled = enabled, onClick = onClick)
    }

    Row(
        modifier = modifier
            .clip(shape)
            .background(fill)
            .border(width = if (selected) 1.15.dp else 1.dp, color = borderColor, shape = shape)
            .then(clickMod)
            .padding(horizontal = 12.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center,
    ) {
        if (leadingIcon != null) {
            Icon(
                imageVector = leadingIcon,
                contentDescription = null,
                tint = iconColor,
                modifier = Modifier.size(16.dp),
            )
            Spacer(Modifier.width(6.dp))
        }
        Text(
            text = label,
            style = MaterialTheme.typography.labelLarge,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
            color = textColor,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/**
 * Exact replica of `nam.apk`'s `CardThemeData` (`app_theme.dart:33-41`):
 * `20dp` rounded card, raised ocean fill, `1dp` subtle aqua border, zero elevation.
 */
@Composable
fun NamsSectionCard(
    modifier: Modifier = Modifier,
    containerColor: Color? = null,
    borderColor: Color? = null,
    cornerRadius: Dp = 20.dp,
    content: @Composable ColumnScope.() -> Unit,
) {
    val isDark = LocalNamsIsDark.current
    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(cornerRadius),
        color = containerColor ?: namsCardFill(isDark),
        border = BorderStroke(1.dp, borderColor ?: namsSubtleAqua(isDark)),
        shadowElevation = 0.dp,
        tonalElevation = 0.dp,
    ) {
        Column(content = content)
    }
}

/**
 * Exact replica of `nam.apk`'s `showModalBottomSheet(isScrollControlled: true)`:
 * - ALWAYS opens smoothly to full content height (`skipPartiallyExpanded = true`), never stuck at 50%!
 * - Matches Flutter's `Colors.black54` (`0x8A000000`) dim scrim.
 * - Uses `WindowInsets(0)` so the sheet extends cleanly flush to the bottom edge behind the
 *   navigation bar (content applies `.navigationBarsPadding()` inside), with zero floating gap.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NamsModalBottomSheet(
    onDismissRequest: () -> Unit,
    content: @Composable ColumnScope.() -> Unit,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    ModalBottomSheet(
        onDismissRequest = onDismissRequest,
        sheetState = sheetState,
        containerColor = Color.Transparent,
        scrimColor = Color(0x8A000000),
        dragHandle = null,
        contentWindowInsets = { WindowInsets(0, 0, 0, 0) },
        content = content,
    )
}

/**
 * Exact replica of `nam.apk`'s curved modal bottom sheet container with subtle top accent rim
 * and crisp `38×4dp` drag handle pill. Use inside `NamsModalBottomSheet`.
 */
@Composable
fun NamsSheetContainer(
    modifier: Modifier = Modifier,
    accentColor: Color = OceanAqua,
    showHandle: Boolean = true,
    content: @Composable ColumnScope.() -> Unit,
) {
    val isDark = LocalNamsIsDark.current
    val shape = RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp)
    val bgColor = if (isDark) OceanDeep.copy(alpha = 0.97f) else OceanLightBg
    val borderColor = accentColor.copy(alpha = if (isDark) 0.30f else 0.36f)
    val handleColor = if (isDark) Color.White.copy(alpha = 0.26f) else OceanDeep.copy(alpha = 0.22f)

    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = shape,
        color = bgColor,
        border = BorderStroke(1.dp, borderColor),
        shadowElevation = 0.dp,
        tonalElevation = 0.dp,
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            if (showHandle) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 10.dp, bottom = 6.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Box(
                        modifier = Modifier
                            .width(38.dp)
                            .height(4.dp)
                            .clip(RoundedCornerShape(999.dp))
                            .background(handleColor),
                    )
                }
            }
            content()
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun namsSegmentedButtonColors(
    isDark: Boolean = LocalNamsIsDark.current,
    accentColor: Color = OceanAqua,
): SegmentedButtonColors = SegmentedButtonDefaults.colors(
    activeContainerColor = accentColor.copy(alpha = if (isDark) 0.24f else 0.26f),
    activeContentColor = if (isDark) Color(0xFFF4FBFF) else OceanDeep,
    activeBorderColor = accentColor.copy(alpha = if (isDark) 0.80f else 0.72f),
    inactiveContainerColor = if (isDark) OceanRaised.copy(alpha = 0.60f) else OceanLightCard,
    inactiveContentColor = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.86f),
    inactiveBorderColor = MaterialTheme.colorScheme.outlineVariant,
)

/**
 * High-contrast Ocean-themed `DropdownMenu` with aqua hairline border and crisp surface fill.
 */
@Composable
fun NamsDropdownMenu(
    expanded: Boolean,
    onDismissRequest: () -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    val isDark = LocalNamsIsDark.current
    DropdownMenu(
        expanded = expanded,
        onDismissRequest = onDismissRequest,
        modifier = modifier,
        shape = RoundedCornerShape(16.dp),
        containerColor = if (isDark) OceanRaised else OceanLightBg,
        tonalElevation = 0.dp,
        shadowElevation = 8.dp,
        border = BorderStroke(1.dp, namsSubtleAqua(isDark)),
        content = content,
    )
}
