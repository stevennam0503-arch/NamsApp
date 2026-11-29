package com.namsapp.lab.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Checklist
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Deselect
import androidx.compose.material.icons.rounded.DoNotDisturbOn
import androidx.compose.material.icons.rounded.LockOpen
import androidx.compose.material.icons.rounded.SelectAll
import androidx.compose.material.icons.rounded.VolunteerActivism
import androidx.compose.material3.Checkbox
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.namsapp.lab.audio.MusicController
import com.namsapp.lab.audio.MusicUiState
import com.namsapp.lab.domain.LeastPlayedRules
import com.namsapp.lab.domain.Song
import com.namsapp.lab.domain.TagItem
import com.namsapp.lab.ui.components.NamsSectionCard
import com.namsapp.lab.ui.theme.LocalNamsIsDark
import com.namsapp.lab.ui.theme.NamsStrings
import com.namsapp.lab.ui.theme.exceptionTierColor
import com.namsapp.lab.ui.theme.namsCheckboxColors
import com.namsapp.lab.ui.theme.namsSwitchColors
import com.namsapp.lab.ui.theme.namsTextButtonColors
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.withStyle
import kotlinx.coroutines.launch

/**
 * Exact 1:1 Android Native port of `LeastPlayedExceptionsScreen` from `lib/presentation/least_played_screens.dart`.
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
fun LeastPlayedExceptionsScreen(
    uiState: MusicUiState,
    controller: MusicController,
    strings: NamsStrings,
    onOpenExceptionTiers: (Song) -> Unit = {},
    onBack: () -> Unit,
) {
    val rules = remember(uiState.songs, uiState.settings.leastPlayedMaxGap) {
        LeastPlayedRules(uiState.songs, maxGap = uiState.settings.leastPlayedMaxGap)
    }
    val songs = remember(rules) {
        rules.exceptionSongs.sortedByDescending { it.playCount }
    }
    var isSelecting by remember { mutableStateOf(false) }
    var selectedIds by remember { mutableStateOf<Set<Long>>(emptySet()) }
    val snackbarHostState = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()

    val allSelected = songs.isNotEmpty() && songs.all { it.id in selectedIds }

    BackHandler(enabled = isSelecting) {
        isSelecting = false
        selectedIds = emptySet()
    }

    Scaffold(
        snackbarHost = { SnackbarHost(snackbarHostState) },
        topBar = {
            TopAppBar(
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                    titleContentColor = MaterialTheme.colorScheme.onSurface,
                    navigationIconContentColor = MaterialTheme.colorScheme.onSurface,
                    actionIconContentColor = MaterialTheme.colorScheme.onSurface,
                ),
                navigationIcon = {
                    if (isSelecting) {
                        IconButton(onClick = { isSelecting = false; selectedIds = emptySet() }) {
                            Icon(Icons.Rounded.Close, contentDescription = strings.cancel)
                        }
                    } else {
                        IconButton(onClick = onBack) {
                            Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Back")
                        }
                    }
                },
                title = {
                    Text(
                        if (isSelecting) strings.selectedCount(selectedIds.size) else strings.leastPlayedExceptionsTitle,
                    )
                },
                actions = {
                    if (isSelecting) {
                        IconButton(
                            enabled = songs.isNotEmpty(),
                            onClick = {
                                selectedIds = if (allSelected) emptySet() else songs.map { it.id }.toSet()
                            },
                        ) {
                            Icon(
                                imageVector = if (allSelected) Icons.Rounded.Deselect else Icons.Rounded.SelectAll,
                                contentDescription = if (allSelected) strings.deselectAll else strings.selectAll,
                            )
                        }
                        IconButton(
                            enabled = selectedIds.isNotEmpty(),
                            onClick = {
                                val batch = selectedIds
                                isSelecting = false
                                selectedIds = emptySet()
                                controller.disableLeastPlayedExceptions(batch) { disabledTiers ->
                                    scope.launch {
                                        snackbarHostState.currentSnackbarData?.dismiss()
                                        val msg = if (disabledTiers.isEmpty()) {
                                            if (strings.isEn) "No changes made" else "Không có thay đổi nào"
                                        } else {
                                            if (strings.isEn) {
                                                "Disabled exception for ${disabledTiers.size} songs"
                                            } else {
                                                "Đã tắt ngoại lệ cho ${disabledTiers.size} bài"
                                            }
                                        }
                                        val res = snackbarHostState.showSnackbar(
                                            message = msg,
                                            actionLabel = if (disabledTiers.isEmpty()) null else strings.undo,
                                            duration = SnackbarDuration.Short,
                                        )
                                        if (res == SnackbarResult.ActionPerformed) {
                                            controller.restoreLeastPlayedExceptionTiers(disabledTiers)
                                        }
                                    }
                                }
                            },
                        ) {
                            Icon(Icons.Rounded.DoNotDisturbOn, contentDescription = strings.disableSelectedExceptions)
                        }
                    } else {
                        IconButton(
                            enabled = songs.isNotEmpty(),
                            onClick = { isSelecting = true },
                        ) {
                            Icon(Icons.Rounded.Checklist, contentDescription = strings.selectSongs)
                        }
                    }
                },
            )
        },
    ) { padding ->
        if (songs.isEmpty()) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(padding),
                contentAlignment = Alignment.Center,
            ) {
                Text(strings.noLeastPlayedExceptions, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        } else {
            LazyColumn(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(padding),
            ) {
                items(songs, key = { it.id }) { song ->
                    val checked = song.id in selectedIds
                    ListItem(
                        colors = ListItemDefaults.colors(
                            containerColor = Color.Transparent,
                            headlineColor = MaterialTheme.colorScheme.onSurface,
                            supportingColor = MaterialTheme.colorScheme.onSurfaceVariant,
                        ),
                        leadingContent = if (isSelecting) {
                            {
                                Checkbox(
                                    checked = checked,
                                    colors = namsCheckboxColors(),
                                    onCheckedChange = {
                                        selectedIds = if (checked) selectedIds - song.id else selectedIds + song.id
                                    },
                                )
                            }
                        } else null,
                        headlineContent = {
                            Text(song.title, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        },
                        supportingContent = {
                            val tierColor = exceptionTierColor(song.leastPlayedExceptionTier, isDark = LocalNamsIsDark.current)
                            Text(
                                text = buildAnnotatedString {
                                    append("${song.artist} · ${strings.viewsCount(song.playCount)} · ")
                                    withStyle(SpanStyle(color = tierColor, fontWeight = FontWeight.SemiBold)) {
                                        append(strings.exceptionTierShort(song.leastPlayedExceptionTier))
                                    }
                                },
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        },
                        trailingContent = if (isSelecting) null else {
                            {
                                Switch(
                                    checked = song.isLeastPlayedException,
                                    colors = namsSwitchColors(),
                                    onCheckedChange = { controller.toggleLeastPlayedException(song) },
                                )
                            }
                        },
                        modifier = Modifier.combinedClickable(
                            onLongClick = {
                                isSelecting = true
                                selectedIds = selectedIds + song.id
                            },
                            onClick = {
                                if (isSelecting) {
                                    selectedIds = if (checked) selectedIds - song.id else selectedIds + song.id
                                } else {
                                    onOpenExceptionTiers(song)
                                }
                            },
                        ),
                    )
                }
            }
        }
    }
}

private data class ScopedSongSelection(val songId: Long, val moods: Set<String>)
private data class TagLeastPlayedSection(val tag: TagItem, val rules: LeastPlayedRules, val songs: List<Song>)

private fun selectionKey(songId: Long, moods: Set<String>): String {
    val sorted = moods.map { it.lowercase() }.sorted().joinToString(",")
    return "$sorted:$songId"
}

/**
 * Exact 1:1 Android Native port of `_BulkLeastPlayedSongsScreen` (`rescue = false` → Over-threshold / Blocked,
 * `rescue = true` → Lowest-played) from `lib/presentation/least_played_screens.dart`.
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
fun BulkLeastPlayedSongsScreen(
    rescue: Boolean,
    uiState: MusicUiState,
    controller: MusicController,
    strings: NamsStrings,
    onBack: () -> Unit,
) {
    val maxGap = uiState.settings.leastPlayedMaxGap
    val globalRules = remember(uiState.songs, maxGap) {
        LeastPlayedRules(uiState.songs, maxGap = maxGap)
    }

    fun sectionSongs(r: LeastPlayedRules): List<Song> {
        val list = if (rescue) r.lowestSongs else r.blockedSongs
        return list.sortedByDescending { r.effectiveCountOf(it) }
    }

    val computed = remember(uiState.songs, uiState.tags, maxGap, rescue) {
        val globalSongs = sectionSongs(globalRules)
        val tagSections = mutableListOf<TagLeastPlayedSection>()
        val selectable = LinkedHashMap<String, ScopedSongSelection>()
        val uniqueIds = HashSet<Long>()
        for (song in globalSongs) {
            selectable[selectionKey(song.id, emptySet())] = ScopedSongSelection(song.id, emptySet())
            uniqueIds.add(song.id)
        }
        for (tag in uiState.tags) {
            val tagRules = LeastPlayedRules(uiState.songs, moods = setOf(tag.name), maxGap = maxGap)
            if (tagRules.songs.isEmpty()) continue
            val matches = sectionSongs(tagRules)
            if (!rescue && matches.isEmpty()) continue
            tagSections.add(TagLeastPlayedSection(tag, tagRules, matches))
            for (song in matches) {
                val moods = setOf(tag.name)
                selectable[selectionKey(song.id, moods)] = ScopedSongSelection(song.id, moods)
                uniqueIds.add(song.id)
            }
        }
        Triple(globalSongs, tagSections, Pair(selectable, uniqueIds.size))
    }

    val globalSongs = computed.first
    val tagSections = computed.second
    val selectableEntries = computed.third.first
    val uniqueSongCount = computed.third.second

    var isSelecting by remember { mutableStateOf(false) }
    var selectedEntries by remember { mutableStateOf<Map<String, ScopedSongSelection>>(emptyMap()) }
    val snackbarHostState = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()

    val title = if (rescue) strings.lowestLeastPlayedTitle else strings.blockedLeastPlayedTitle
    val actionLabel = if (rescue) strings.rescueSelectedLeastPlayedSongs else strings.releaseSelectedLeastPlayedSongs
    val allSelected = selectableEntries.isNotEmpty() && selectableEntries.keys.all { it in selectedEntries }

    BackHandler(enabled = isSelecting) {
        isSelecting = false
        selectedEntries = emptyMap()
    }

    fun applySingleOrScope(songIds: Set<Long>, moods: Set<String>) {
        isSelecting = false
        selectedEntries = emptyMap()
        val callback: (Map<Long, Int>) -> Unit = { prev ->
            scope.launch {
                snackbarHostState.currentSnackbarData?.dismiss()
                val msg = when {
                    prev.isEmpty() -> if (strings.isEn) "No play count changes" else "Không có thay đổi lượt nghe"
                    rescue -> if (strings.isEn) "Rescued ${prev.size} songs" else "Đã cứu ${prev.size} bài hát"
                    else -> if (strings.isEn) "Unlocked ${prev.size} songs" else "Đã mở khóa ${prev.size} bài hát"
                }
                val res = snackbarHostState.showSnackbar(
                    message = msg,
                    actionLabel = if (prev.isEmpty()) null else strings.undo,
                    duration = SnackbarDuration.Short,
                )
                if (res == SnackbarResult.ActionPerformed) {
                    controller.restorePlayCounts(prev, moods)
                }
            }
        }
        if (rescue) {
            controller.rescueLowestSongs(songIds, moods, callback)
        } else {
            controller.releaseBlockedSongs(songIds, moods, callback)
        }
    }

    fun applySelectedEntries() {
        val grouped = selectedEntries.values.groupBy { it.moods }
        isSelecting = false
        selectedEntries = emptyMap()
        val batches = mutableListOf<Pair<Set<String>, Map<Long, Int>>>()
        var pending = grouped.size
        if (pending == 0) return
        grouped.forEach { (moods, list) ->
            val ids = list.map { it.songId }.toSet()
            val onDone: (Map<Long, Int>) -> Unit = { prev ->
                if (prev.isNotEmpty()) batches.add(moods to prev)
                pending--
                if (pending == 0) {
                    val total = batches.sumOf { it.second.size }
                    scope.launch {
                        snackbarHostState.currentSnackbarData?.dismiss()
                        val msg = when {
                            total == 0 -> if (strings.isEn) "No play count changes" else "Không có thay đổi lượt nghe"
                            rescue -> if (strings.isEn) "Rescued $total songs" else "Đã cứu $total bài hát"
                            else -> if (strings.isEn) "Unlocked $total songs" else "Đã mở khóa $total bài hát"
                        }
                        val res = snackbarHostState.showSnackbar(
                            message = msg,
                            actionLabel = if (batches.isEmpty()) null else strings.undo,
                            duration = SnackbarDuration.Short,
                        )
                        if (res == SnackbarResult.ActionPerformed) {
                            batches.asReversed().forEach { (m, prevMap) ->
                                controller.restorePlayCounts(prevMap, m)
                            }
                        }
                    }
                }
            }
            if (rescue) controller.rescueLowestSongs(ids, moods, onDone)
            else controller.releaseBlockedSongs(ids, moods, onDone)
        }
    }

    Scaffold(
        snackbarHost = { SnackbarHost(snackbarHostState) },
        topBar = {
            TopAppBar(
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                    titleContentColor = MaterialTheme.colorScheme.onSurface,
                    navigationIconContentColor = MaterialTheme.colorScheme.onSurface,
                    actionIconContentColor = MaterialTheme.colorScheme.onSurface,
                ),
                navigationIcon = {
                    if (isSelecting) {
                        IconButton(onClick = { isSelecting = false; selectedEntries = emptyMap() }) {
                            Icon(Icons.Rounded.Close, contentDescription = strings.cancel)
                        }
                    } else {
                        IconButton(onClick = onBack) {
                            Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Back")
                        }
                    }
                },
                title = {
                    if (isSelecting) {
                        Text(strings.selectedCount(selectedEntries.size))
                    } else {
                        Column {
                            Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(
                                strings.songCount(uniqueSongCount),
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                },
                actions = {
                    if (isSelecting) {
                        IconButton(
                            enabled = selectableEntries.isNotEmpty(),
                            onClick = {
                                selectedEntries = if (allSelected) emptyMap() else selectableEntries
                            },
                        ) {
                            Icon(
                                imageVector = if (allSelected) Icons.Rounded.Deselect else Icons.Rounded.SelectAll,
                                contentDescription = if (allSelected) strings.deselectAll else strings.selectAll,
                            )
                        }
                        IconButton(
                            enabled = selectedEntries.isNotEmpty(),
                            onClick = ::applySelectedEntries,
                        ) {
                            Icon(
                                imageVector = if (rescue) Icons.Rounded.VolunteerActivism else Icons.Rounded.LockOpen,
                                contentDescription = actionLabel,
                            )
                        }
                    } else {
                        IconButton(
                            enabled = selectableEntries.isNotEmpty(),
                            onClick = { isSelecting = true },
                        ) {
                            Icon(Icons.Rounded.Checklist, contentDescription = strings.selectSongs)
                        }
                    }
                },
            )
        },
    ) { padding ->
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
        ) {
            item(key = "global_header") {
                SectionBoundsHeader(
                    title = "${strings.allSongs} (${globalSongs.size})",
                    rules = globalRules,
                    strings = strings,
                )
            }
            if (globalSongs.isEmpty()) {
                item(key = "global_empty") {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(24.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            if (rescue) strings.noLowestLeastPlayedSongs else strings.noBlockedLeastPlayedSongs,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            } else {
                items(globalSongs, key = { "global_${it.id}" }) { song ->
                    LeastPlayedBulkSongRow(
                        song = song,
                        rules = globalRules,
                        moods = emptySet(),
                        rescue = rescue,
                        isSelecting = isSelecting,
                        selected = selectionKey(song.id, emptySet()) in selectedEntries,
                        strings = strings,
                        onToggleSelect = {
                            val k = selectionKey(song.id, emptySet())
                            selectedEntries = if (k in selectedEntries) {
                                selectedEntries - k
                            } else {
                                selectedEntries + (k to ScopedSongSelection(song.id, emptySet()))
                            }
                        },
                        onLongPress = {
                            isSelecting = true
                            val k = selectionKey(song.id, emptySet())
                            selectedEntries = selectedEntries + (k to ScopedSongSelection(song.id, emptySet()))
                        },
                        onApplySingle = { applySingleOrScope(setOf(song.id), emptySet()) },
                    )
                }
            }

            items(tagSections, key = { "tag_card_${it.tag.id}" }) { section ->
                val moods = setOf(section.tag.name)
                NamsSectionCard(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                ) {
                    Column(modifier = Modifier.fillMaxWidth()) {
                        SectionBoundsHeader(
                            title = "${section.tag.name} (${section.songs.size})",
                            rules = section.rules,
                            strings = strings,
                        )
                        section.songs.forEach { song ->
                            val k = selectionKey(song.id, moods)
                            LeastPlayedBulkSongRow(
                                song = song,
                                rules = section.rules,
                                moods = moods,
                                rescue = rescue,
                                isSelecting = isSelecting,
                                selected = k in selectedEntries,
                                strings = strings,
                                onToggleSelect = {
                                    selectedEntries = if (k in selectedEntries) {
                                        selectedEntries - k
                                    } else {
                                        selectedEntries + (k to ScopedSongSelection(song.id, moods))
                                    }
                                },
                                onLongPress = {
                                    isSelecting = true
                                    selectedEntries = selectedEntries + (k to ScopedSongSelection(song.id, moods))
                                },
                                onApplySingle = { applySingleOrScope(setOf(song.id), moods) },
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SectionBoundsHeader(
    title: String,
    rules: LeastPlayedRules,
    strings: NamsStrings,
) {
    Column(modifier = Modifier.padding(start = 16.dp, top = 12.dp, end = 16.dp, bottom = 8.dp)) {
        Text(
            title,
            style = MaterialTheme.typography.titleMedium,
            fontWeight = FontWeight.SemiBold,
            color = MaterialTheme.colorScheme.onSurface,
        )
        Spacer(Modifier.height(4.dp))
        Text(
            strings.leastPlayedViewBounds(rules.minViews, rules.maxViews, rules.threshold),
            style = MaterialTheme.typography.titleSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun LeastPlayedBulkSongRow(
    song: Song,
    rules: LeastPlayedRules,
    moods: Set<String>,
    rescue: Boolean,
    isSelecting: Boolean,
    selected: Boolean,
    strings: NamsStrings,
    onToggleSelect: () -> Unit,
    onLongPress: () -> Unit,
    onApplySingle: () -> Unit,
) {
    val eff = rules.effectiveCountOf(song)
    val viewText = if (moods.isEmpty() || eff == song.playCount) {
        strings.viewsCount(eff)
    } else {
        strings.tagEffectiveViews(eff, song.playCount)
    }
    ListItem(
        colors = ListItemDefaults.colors(
            containerColor = Color.Transparent,
            headlineColor = MaterialTheme.colorScheme.onSurface,
            supportingColor = MaterialTheme.colorScheme.onSurfaceVariant,
        ),
        leadingContent = if (isSelecting) {
            {
                Checkbox(
                    checked = selected,
                    colors = namsCheckboxColors(),
                    onCheckedChange = { onToggleSelect() },
                )
            }
        } else null,
        headlineContent = { Text(song.title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
        supportingContent = {
            Text("${song.artist} · $viewText", maxLines = 1, overflow = TextOverflow.Ellipsis)
        },
        trailingContent = if (isSelecting) null else {
            {
                TextButton(
                    onClick = onApplySingle,
                    colors = namsTextButtonColors(),
                ) {
                    Text(if (rescue) strings.rescueLeastPlayedSong else strings.releaseLeastPlayedSong)
                }
            }
        },
        modifier = Modifier.combinedClickable(
            onLongClick = onLongPress,
            onClick = { if (isSelecting) onToggleSelect() },
        ),
    )
}
