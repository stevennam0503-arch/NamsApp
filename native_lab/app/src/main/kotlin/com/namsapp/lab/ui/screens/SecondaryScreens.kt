package com.namsapp.lab.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.Label
import androidx.compose.material.icons.automirrored.rounded.LabelOff
import androidx.compose.material.icons.automirrored.rounded.PlaylistAddCheck
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.CalendarToday
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.Deselect
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.FolderOpen
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.RemoveCircleOutline
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.SelectAll
import androidx.compose.material.icons.rounded.Upload
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.eight_d_pulse_player.SpatialCarSeat
import com.example.eight_d_pulse_player.SpatialOutputProfile
import com.example.eight_d_pulse_player.SpatialPatternKind
import com.namsapp.lab.audio.MusicController
import com.namsapp.lab.audio.MusicUiState
import com.namsapp.lab.domain.MAX_LEAST_PLAYED_MAX_GAP
import com.namsapp.lab.domain.MIN_LEAST_PLAYED_MAX_GAP
import com.namsapp.lab.domain.Song
import com.namsapp.lab.domain.TagItem
import com.namsapp.lab.domain.ThemePreference
import com.namsapp.lab.domain.UserPlaylist
import com.namsapp.lab.domain.activeLyricLineIndex
import com.namsapp.lab.domain.normalizeVietnameseSearch
import com.namsapp.lab.ui.components.AudioTelemetryDiagnosticCard
import com.namsapp.lab.ui.components.BulkTagsBottomSheet
import com.namsapp.lab.ui.components.NamsDropdownMenu
import com.namsapp.lab.ui.components.NamsSlider
import com.namsapp.lab.ui.components.SongTagsBottomSheet
import com.namsapp.lab.ui.theme.NamsStrings
import com.namsapp.lab.ui.theme.namsAccentTextColor
import com.namsapp.lab.ui.theme.namsButtonColors
import com.namsapp.lab.ui.theme.namsCheckboxColors
import com.namsapp.lab.ui.theme.namsOutlinedButtonBorder
import com.namsapp.lab.ui.theme.namsOutlinedButtonColors
import com.namsapp.lab.ui.theme.namsSubtleAqua
import com.namsapp.lab.ui.theme.namsSwitchColors
import com.namsapp.lab.ui.theme.namsTextButtonColors
import com.namsapp.lab.ui.theme.namsTextFieldColors
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

/**
 * Exact 1:1 Android Native port of `LyricsScreen` (`lib/presentation/lyrics_screen.dart`).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LyricsScreen(
    uiState: MusicUiState,
    positionMsFlow: StateFlow<Long>,
    strings: NamsStrings,
    onSeek: (Long) -> Unit,
    onBack: () -> Unit,
) {
    val lines = uiState.lyrics
    val positionMs by positionMsFlow.collectAsState()
    val activeIdx = remember(lines, positionMs) {
        activeLyricLineIndex(lines, positionMs)
    }
    val listState = rememberLazyListState()
    LaunchedEffect(activeIdx) {
        if (activeIdx >= 0 && activeIdx < lines.size) {
            listState.animateScrollToItem((activeIdx - 2).coerceAtLeast(0))
        }
    }

    val accentText = namsAccentTextColor()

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
                title = {
                    Text(
                        uiState.currentSong?.title ?: strings.lyrics,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                },
            )
        },
    ) { padding ->
        when {
            uiState.lyricsLoading -> {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(padding),
                    contentAlignment = Alignment.Center,
                ) {
                    CircularProgressIndicator(color = accentText)
                }
            }
            lines.isEmpty() -> {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(padding),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        strings.lyricsNotFound,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
            else -> {
                LazyColumn(
                    state = listState,
                    contentPadding = PaddingValues(vertical = 32.dp, horizontal = 20.dp),
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(padding),
                ) {
                    itemsIndexed(lines) { idx, line ->
                        val active = idx == activeIdx
                        val lineColor by animateColorAsState(
                            targetValue = if (active) {
                                accentText
                            } else {
                                MaterialTheme.colorScheme.onSurface.copy(alpha = 0.68f)
                            },
                            animationSpec = tween(durationMillis = 180),
                            label = "lyricColor",
                        )
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .fillMaxWidth()
                                .defaultMinSize(minHeight = 68.dp)
                                .clickable { onSeek(line.atMs) }
                                .padding(vertical = 12.dp),
                        ) {
                            Text(
                                text = line.text,
                                textAlign = TextAlign.Center,
                                style = MaterialTheme.typography.titleLarge.copy(
                                    color = lineColor,
                                    fontWeight = if (active) FontWeight.Bold else FontWeight.Normal,
                                ),
                            )
                        }
                    }
                }
            }
        }
    }
}

/**
 * Exact 1:1 Android Native port of `PlaylistScreen` + `_PlaylistDetail` (`lib/presentation/playlist_screen.dart`).
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
fun PlaylistsScreen(
    uiState: MusicUiState,
    controller: MusicController,
    strings: NamsStrings,
    onOpenNowPlaying: () -> Unit,
    onBack: () -> Unit,
) {
    var openPlaylist by remember { mutableStateOf<UserPlaylist?>(null) }
    var playlistSongs by remember { mutableStateOf<List<Song>>(emptyList()) }
    var showCreateDialog by remember { mutableStateOf(false) }
    var renameTarget by remember { mutableStateOf<UserPlaylist?>(null) }
    var showAddSongsDialog by remember { mutableStateOf(false) }
    var isSelecting by remember { mutableStateOf(false) }
    var selectedSongIds by remember { mutableStateOf<Set<Long>>(emptySet()) }
    var showConfirmDeleteSelected by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    val currentOpen = openPlaylist?.let { open ->
        uiState.playlists.firstOrNull { it.id == open.id } ?: open
    }

    LaunchedEffect(currentOpen?.id, uiState.playlists) {
        val pl = currentOpen ?: return@LaunchedEffect
        playlistSongs = controller.getPlaylistSongs(pl.id)
    }

    BackHandler(enabled = currentOpen != null) {
        if (isSelecting) {
            isSelecting = false
            selectedSongIds = emptySet()
        } else {
            openPlaylist = null
        }
    }

    if (currentOpen != null) {
        val allSelected = playlistSongs.isNotEmpty() && playlistSongs.all { it.id in selectedSongIds }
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
                        if (isSelecting) {
                            IconButton(onClick = { isSelecting = false; selectedSongIds = emptySet() }) {
                                Icon(Icons.Rounded.Close, contentDescription = strings.cancel)
                            }
                        } else {
                            IconButton(onClick = { openPlaylist = null }) {
                                Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Back")
                            }
                        }
                    },
                    title = {
                        Text(if (isSelecting) strings.selectedCount(selectedSongIds.size) else currentOpen.name)
                    },
                    actions = {
                        if (isSelecting) {
                            IconButton(
                                onClick = {
                                    selectedSongIds = if (allSelected) emptySet() else playlistSongs.map { it.id }.toSet()
                                },
                            ) {
                                Icon(
                                    imageVector = if (allSelected) Icons.Rounded.Deselect else Icons.Rounded.SelectAll,
                                    contentDescription = if (allSelected) strings.deselectAll else strings.selectAll,
                                )
                            }
                            IconButton(
                                enabled = selectedSongIds.isNotEmpty(),
                                onClick = { showConfirmDeleteSelected = true },
                            ) {
                                Icon(Icons.Rounded.DeleteOutline, contentDescription = strings.removeSelected)
                            }
                        } else {
                            IconButton(onClick = { showAddSongsDialog = true }) {
                                Icon(Icons.Rounded.Add, contentDescription = strings.addSong)
                            }
                        }
                    },
                )
            },
        ) { padding ->
            if (playlistSongs.isEmpty()) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(padding),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(strings.playlistEmpty, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            } else {
                LazyColumn(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(padding),
                ) {
                    itemsIndexed(playlistSongs, key = { idx, s -> "${s.id}_$idx" }) { idx, song ->
                        val checked = song.id in selectedSongIds
                        ListItem(
                            colors = ListItemDefaults.colors(
                                containerColor = Color.Transparent,
                                headlineColor = MaterialTheme.colorScheme.onSurface,
                                supportingColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                leadingIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                trailingIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                            ),
                            leadingContent = {
                                if (isSelecting) {
                                    Checkbox(
                                        checked = checked,
                                        colors = namsCheckboxColors(),
                                        onCheckedChange = {
                                            selectedSongIds = if (checked) selectedSongIds - song.id else selectedSongIds + song.id
                                        },
                                    )
                                } else {
                                    Icon(Icons.Rounded.MusicNote, contentDescription = null)
                                }
                            },
                            headlineContent = { Text(song.title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                            supportingContent = {
                                Text(
                                    "${song.artist} · ${strings.viewsCount(song.playCount)}",
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            },
                            trailingContent = if (isSelecting) null else {
                                {
                                    IconButton(
                                        onClick = {
                                            val updated = playlistSongs.toMutableList().apply { removeAt(idx) }
                                            playlistSongs = updated
                                            controller.replacePlaylistSongs(currentOpen.id, updated.map { it.id })
                                        },
                                    ) {
                                        Icon(Icons.Rounded.RemoveCircleOutline, contentDescription = strings.removeFromPlaylist)
                                    }
                                }
                            },
                            modifier = Modifier.combinedClickable(
                                onLongClick = {
                                    isSelecting = true
                                    selectedSongIds = selectedSongIds + song.id
                                },
                                onClick = {
                                    if (isSelecting) {
                                        selectedSongIds = if (checked) selectedSongIds - song.id else selectedSongIds + song.id
                                    } else {
                                        controller.playFromList(playlistSongs, idx)
                                        onOpenNowPlaying()
                                    }
                                },
                            ),
                        )
                    }
                }
            }
        }

        if (showConfirmDeleteSelected) {
            AlertDialog(
                onDismissRequest = { showConfirmDeleteSelected = false },
                containerColor = MaterialTheme.colorScheme.surfaceContainer,
                title = { Text(strings.removeSelected) },
                text = { Text(strings.deleteSelectedFromPlaylist(selectedSongIds.size)) },
                confirmButton = {
                    Button(
                        colors = namsButtonColors(),
                        onClick = {
                            val toRemove = selectedSongIds
                            showConfirmDeleteSelected = false
                            isSelecting = false
                            selectedSongIds = emptySet()
                            playlistSongs = playlistSongs.filterNot { it.id in toRemove }
                            controller.removeSongsFromPlaylist(currentOpen.id, toRemove)
                        },
                    ) { Text(strings.delete) }
                },
                dismissButton = {
                    TextButton(
                        onClick = { showConfirmDeleteSelected = false },
                        colors = namsTextButtonColors(),
                    ) { Text(strings.cancel) }
                },
            )
        }

        if (showAddSongsDialog) {
            SearchableSongPickerDialog(
                title = strings.addSong,
                allSongs = uiState.songs,
                initialSelectedIds = playlistSongs.map { it.id }.toSet(),
                allowEmptyConfirm = true,
                strings = strings,
                onDismiss = { showAddSongsDialog = false },
                onConfirm = { pickedIds ->
                    showAddSongsDialog = false
                    val retained = playlistSongs.filter { it.id in pickedIds }
                    val retainedIds = retained.map { it.id }.toSet()
                    val additions = uiState.songs.filter { it.id in pickedIds && it.id !in retainedIds }
                    val finalList = retained + additions
                    playlistSongs = finalList
                    controller.replacePlaylistSongs(currentOpen.id, finalList.map { it.id })
                },
            )
        }
        return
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
                title = { Text(strings.playlists) },
                actions = {
                    IconButton(onClick = { showCreateDialog = true }) {
                        Icon(Icons.Rounded.Add, contentDescription = strings.createPlaylist)
                    }
                },
            )
        },
    ) { padding ->
        if (uiState.playlists.isEmpty()) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(padding),
                contentAlignment = Alignment.Center,
            ) {
                Text(strings.playlistEmptyPrompt, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        } else {
            LazyColumn(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(padding),
            ) {
                items(uiState.playlists, key = { it.id }) { pl ->
                    var menuOpen by remember { mutableStateOf(false) }
                    ListItem(
                        colors = ListItemDefaults.colors(
                            containerColor = Color.Transparent,
                            headlineColor = MaterialTheme.colorScheme.onSurface,
                            supportingColor = MaterialTheme.colorScheme.onSurfaceVariant,
                            leadingIconColor = namsAccentTextColor(),
                            trailingIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                        ),
                        leadingContent = { Icon(Icons.AutoMirrored.Rounded.QueueMusic, contentDescription = null) },
                        headlineContent = { Text(pl.name) },
                        supportingContent = { Text(strings.songCount(pl.songCount)) },
                        trailingContent = {
                            Box {
                                IconButton(onClick = { menuOpen = true }) {
                                    Icon(Icons.Rounded.MoreVert, contentDescription = null)
                                }
                                NamsDropdownMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }) {
                                    DropdownMenuItem(
                                        text = { Text(strings.rename, color = MaterialTheme.colorScheme.onSurface) },
                                        onClick = { menuOpen = false; renameTarget = pl },
                                    )
                                    DropdownMenuItem(
                                        text = { Text(strings.delete, color = MaterialTheme.colorScheme.onSurface) },
                                        onClick = { menuOpen = false; controller.deletePlaylist(pl.id) },
                                    )
                                }
                            }
                        },
                        modifier = Modifier.clickable {
                            openPlaylist = pl
                            scope.launch { playlistSongs = controller.getPlaylistSongs(pl.id) }
                        },
                    )
                }
            }
        }
    }

    if (showCreateDialog) {
        NameInputDialog(
            title = strings.createPlaylist,
            label = strings.playlistName,
            initial = "",
            strings = strings,
            onDismiss = { showCreateDialog = false },
            onConfirm = { name ->
                showCreateDialog = false
                if (name.isNotBlank()) controller.createPlaylist(name.trim())
            },
        )
    }

    renameTarget?.let { target ->
        NameInputDialog(
            title = strings.renamePlaylistTitle,
            label = strings.playlistName,
            initial = target.name,
            strings = strings,
            onDismiss = { renameTarget = null },
            onConfirm = { name ->
                renameTarget = null
                if (name.isNotBlank()) controller.renamePlaylist(target.id, name.trim())
            },
        )
    }
}

/**
 * Exact 1:1 Android Native port of `TagManagementScreen` + `_TagSongsScreen` (`lib/presentation/tag_management_screen.dart`).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TagManagementScreen(
    uiState: MusicUiState,
    controller: MusicController,
    strings: NamsStrings,
    onOpenNowPlaying: () -> Unit,
    onBack: () -> Unit,
) {
    var openTag by remember { mutableStateOf<TagItem?>(null) }
    var editingSongTags by remember { mutableStateOf<Song?>(null) }
    var showCreateTagDialog by remember { mutableStateOf(false) }
    var renameTagTarget by remember { mutableStateOf<TagItem?>(null) }
    var deleteTagTarget by remember { mutableStateOf<Pair<TagItem, Int>?>(null) }
    var bulkPickerRemove by remember { mutableStateOf<Boolean?>(null) }
    var bulkSelectedSongs by remember { mutableStateOf<List<Song>?>(null) }
    var bulkSheetRemove by remember { mutableStateOf(false) }

    val tagCounts = remember(uiState.songs) {
        val m = HashMap<String, Int>()
        for (s in uiState.songs) {
            for (t in s.moodTags) {
                val key = t.lowercase()
                m[key] = (m[key] ?: 0) + 1
            }
        }
        m
    }

    BackHandler(enabled = openTag != null) {
        openTag = null
    }

    openTag?.let { activeTag ->
        val taggedSongs = remember(uiState.songs, activeTag.name) {
            uiState.songs.filter { s -> s.moodTags.any { it.equals(activeTag.name, ignoreCase = true) } }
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
                        IconButton(onClick = { openTag = null }) {
                            Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Back")
                        }
                    },
                    title = { Text(activeTag.name) },
                )
            },
        ) { padding ->
            if (taggedSongs.isEmpty()) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(padding),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(strings.tagHasNoSongs, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            } else {
                LazyColumn(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(padding),
                ) {
                    itemsIndexed(taggedSongs, key = { _, s -> s.id }) { idx, song ->
                        ListItem(
                            colors = ListItemDefaults.colors(
                                containerColor = Color.Transparent,
                                headlineColor = MaterialTheme.colorScheme.onSurface,
                                supportingColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                leadingIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                trailingIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                            ),
                            leadingContent = { Icon(Icons.Rounded.MusicNote, contentDescription = null) },
                            headlineContent = { Text(song.title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                            supportingContent = {
                                Text(
                                    "${song.artist} · ${strings.viewsCount(song.playCount)}",
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            },
                            trailingContent = {
                                IconButton(onClick = { editingSongTags = song }) {
                                    Icon(Icons.AutoMirrored.Rounded.Label, contentDescription = strings.editMood)
                                }
                            },
                            modifier = Modifier.clickable {
                                controller.playFromList(taggedSongs, idx)
                                onOpenNowPlaying()
                            },
                        )
                    }
                }
            }
        }

        editingSongTags?.let { song ->
            val fresh = uiState.songs.firstOrNull { it.id == song.id } ?: song
            SongTagsBottomSheet(
                song = fresh,
                allTags = uiState.tags,
                strings = strings,
                controller = controller,
                onDismiss = { editingSongTags = null },
            )
        }
        return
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
                title = { Text(strings.manageTags) },
                actions = {
                    IconButton(onClick = { bulkPickerRemove = false }) {
                        Icon(Icons.AutoMirrored.Rounded.PlaylistAddCheck, contentDescription = strings.addTags)
                    }
                    IconButton(onClick = { bulkPickerRemove = true }) {
                        Icon(Icons.AutoMirrored.Rounded.LabelOff, contentDescription = strings.removeTags)
                    }
                },
            )
        },
        floatingActionButton = {
            ExtendedFloatingActionButton(
                onClick = { showCreateTagDialog = true },
                shape = RoundedCornerShape(16.dp),
                containerColor = MaterialTheme.colorScheme.primaryContainer,
                contentColor = MaterialTheme.colorScheme.onPrimaryContainer,
                icon = { Icon(Icons.Rounded.Add, contentDescription = null) },
                text = { Text(strings.addTag, fontWeight = FontWeight.SemiBold) },
            )
        },
    ) { padding ->
        if (uiState.tags.isEmpty()) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(padding),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    strings.noTagsPrompt,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.padding(24.dp),
                )
            }
        } else {
            LazyColumn(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(padding),
                contentPadding = PaddingValues(bottom = 84.dp),
            ) {
                items(uiState.tags, key = { it.id }) { tag ->
                    val count = tagCounts[tag.name.lowercase()] ?: 0
                    var menuOpen by remember { mutableStateOf(false) }
                    ListItem(
                        colors = ListItemDefaults.colors(
                            containerColor = Color.Transparent,
                            headlineColor = MaterialTheme.colorScheme.onSurface,
                            supportingColor = MaterialTheme.colorScheme.onSurfaceVariant,
                            leadingIconColor = namsAccentTextColor(),
                            trailingIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                        ),
                        leadingContent = { Icon(Icons.AutoMirrored.Rounded.Label, contentDescription = null) },
                        headlineContent = { Text(tag.name) },
                        supportingContent = { Text(strings.tagSongCount(count)) },
                        trailingContent = {
                            Box {
                                IconButton(onClick = { menuOpen = true }) {
                                    Icon(Icons.Rounded.MoreVert, contentDescription = null)
                                }
                                NamsDropdownMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }) {
                                    DropdownMenuItem(
                                        text = { Text(strings.rename, color = MaterialTheme.colorScheme.onSurface) },
                                        onClick = { menuOpen = false; renameTagTarget = tag },
                                    )
                                    DropdownMenuItem(
                                        text = { Text(strings.delete, color = MaterialTheme.colorScheme.onSurface) },
                                        onClick = { menuOpen = false; deleteTagTarget = tag to count },
                                    )
                                }
                            }
                        },
                        modifier = Modifier.clickable { openTag = tag },
                    )
                }
            }
        }
    }

    if (showCreateTagDialog) {
        NameInputDialog(
            title = strings.addTag,
            label = strings.tagName,
            initial = "",
            maxLength = 24,
            strings = strings,
            onDismiss = { showCreateTagDialog = false },
            onConfirm = { name ->
                showCreateTagDialog = false
                if (name.isNotBlank()) controller.createTag(name.trim())
            },
        )
    }

    renameTagTarget?.let { target ->
        NameInputDialog(
            title = strings.renameTagTitle,
            label = strings.tagName,
            initial = target.name,
            maxLength = 24,
            strings = strings,
            onDismiss = { renameTagTarget = null },
            onConfirm = { name ->
                renameTagTarget = null
                if (name.isNotBlank()) controller.renameTag(target.id, name.trim())
            },
        )
    }

    deleteTagTarget?.let { (tag, count) ->
        AlertDialog(
            onDismissRequest = { deleteTagTarget = null },
            containerColor = MaterialTheme.colorScheme.surfaceContainer,
            title = { Text(strings.deleteTagTitle) },
            text = { Text(strings.deleteTagConfirmation(tag.name, count)) },
            confirmButton = {
                Button(
                    colors = namsButtonColors(),
                    onClick = {
                        deleteTagTarget = null
                        controller.deleteTag(tag.id)
                    },
                ) { Text(strings.delete) }
            },
            dismissButton = {
                TextButton(
                    onClick = { deleteTagTarget = null },
                    colors = namsTextButtonColors(),
                ) { Text(strings.cancel) }
            },
        )
    }

    bulkPickerRemove?.let { removeMode ->
        SearchableSongPickerDialog(
            title = if (removeMode) strings.removeTags else strings.addTags,
            allSongs = uiState.songs,
            initialSelectedIds = emptySet(),
            allowEmptyConfirm = false,
            strings = strings,
            onDismiss = { bulkPickerRemove = null },
            onConfirm = { pickedIds ->
                bulkPickerRemove = null
                bulkSheetRemove = removeMode
                bulkSelectedSongs = uiState.songs.filter { it.id in pickedIds }
            },
        )
    }

    bulkSelectedSongs?.let { picked ->
        BulkTagsBottomSheet(
            songs = picked,
            allTags = uiState.tags,
            remove = bulkSheetRemove,
            strings = strings,
            controller = controller,
            onApply = { tagNames ->
                val ids = picked.map { it.id }.toSet()
                if (bulkSheetRemove) {
                    controller.bulkUpdateTags(ids, emptySet(), tagNames.toSet())
                } else {
                    controller.bulkUpdateTags(ids, tagNames.toSet(), emptySet())
                }
            },
            onDismiss = { bulkSelectedSongs = null },
        )
    }
}

/**
 * Exact 1:1 Android Native port of `StatisticsScreen` (`lib/presentation/statistics_screen.dart`).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun StatisticsScreen(
    uiState: MusicUiState,
    strings: NamsStrings,
    onBack: () -> Unit,
) {
    val topStats = uiState.stats.topSongStats.take(20)
    val dailyStats = uiState.stats.dailyStats.take(30)

    val subtleRim = namsSubtleAqua()
    val accentText = namsAccentTextColor()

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
                title = { Text(strings.statisticsTitle) },
            )
        },
    ) { padding ->
        LazyColumn(
            contentPadding = PaddingValues(16.dp),
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
        ) {
            item(key = "top_header") {
                Text(
                    strings.topSongs,
                    style = MaterialTheme.typography.titleLarge,
                    color = MaterialTheme.colorScheme.onSurface,
                )
            }
            if (topStats.isEmpty()) {
                item(key = "top_empty") {
                    ListItem(
                        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                        headlineContent = {
                            Text(strings.noListeningData, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        },
                    )
                }
            } else {
                itemsIndexed(topStats, key = { idx, item -> "top_${item.songId}_$idx" }) { idx, row ->
                    val dur = strings.hoursMinutes(row.listenedSeconds / 3600L, (row.listenedSeconds % 3600L) / 60L)
                    ListItem(
                        colors = ListItemDefaults.colors(
                            containerColor = Color.Transparent,
                            headlineColor = MaterialTheme.colorScheme.onSurface,
                            supportingColor = MaterialTheme.colorScheme.onSurfaceVariant,
                        ),
                        leadingContent = {
                            Box(
                                contentAlignment = Alignment.Center,
                                modifier = Modifier
                                    .size(40.dp)
                                    .clip(CircleShape)
                                    .background(MaterialTheme.colorScheme.primaryContainer)
                                    .border(1.dp, subtleRim, CircleShape),
                            ) {
                                Text(
                                    text = "${idx + 1}",
                                    color = MaterialTheme.colorScheme.onPrimaryContainer,
                                    fontWeight = FontWeight.SemiBold,
                                    style = MaterialTheme.typography.bodyMedium.copy(fontFeatureSettings = "tnum"),
                                )
                            }
                        },
                        headlineContent = { Text(row.title.ifBlank { strings.unknown }, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                        supportingContent = {
                            Text(
                                "${row.artist.ifBlank { strings.unknown }} · ${strings.viewsCount(row.playCount)} · $dur",
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        },
                    )
                }
            }

            item(key = "divider_days") {
                HorizontalDivider(
                    color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.10f),
                    modifier = Modifier.padding(vertical = 16.dp),
                )
                Text(
                    strings.byDay,
                    style = MaterialTheme.typography.titleLarge,
                    color = MaterialTheme.colorScheme.onSurface,
                )
            }

            if (dailyStats.isEmpty()) {
                item(key = "daily_empty") {
                    ListItem(
                        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                        headlineContent = {
                            Text(strings.noDailyData, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        },
                    )
                }
            } else {
                items(dailyStats, key = { "day_${it.day}" }) { row ->
                    val dur = strings.hoursMinutes(row.listenedSeconds / 3600L, (row.listenedSeconds % 3600L) / 60L)
                    val moodLabel = row.topMood.split(",").map { it.trim() }.filter { it.isNotEmpty() }.joinToString(", ")
                    ListItem(
                        colors = ListItemDefaults.colors(
                            containerColor = Color.Transparent,
                            headlineColor = MaterialTheme.colorScheme.onSurface,
                            supportingColor = MaterialTheme.colorScheme.onSurfaceVariant,
                            leadingIconColor = accentText,
                        ),
                        leadingContent = { Icon(Icons.Rounded.CalendarToday, contentDescription = null) },
                        headlineContent = { Text(row.day) },
                        supportingContent = {
                            Text(strings.dailyListeningMood(dur, moodLabel.ifEmpty { "—" }))
                        },
                    )
                }
            }
        }
    }
}

/**
 * Exact 1:1 Android Native port of `SettingsScreen` (`lib/presentation/settings_screen.dart`),
 * with the Native Lab Offload/RAM diagnostics & SQLite backup cleanly integrated at the bottom.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(
    uiState: MusicUiState,
    controller: MusicController,
    strings: NamsStrings,
    onExportDb: () -> Unit,
    onImportDb: () -> Unit,
    onBack: () -> Unit,
) {
    LaunchedEffect(Unit) { controller.refreshAudioTelemetry() }
    val telemetry by controller.audioTelemetry.collectAsState()
    val s = uiState.settings
    var minDurText by remember(s.minimumDurationSeconds) { mutableStateOf(s.minimumDurationSeconds.toString()) }
    var scanDirsText by remember(s.scanDirectories) { mutableStateOf(s.scanDirectories.joinToString("\n")) }
    var excludeDirsText by remember(s.excludedDirectories) { mutableStateOf(s.excludedDirectories.joinToString("\n")) }

    var draftGap by remember(s.leastPlayedMaxGap) { mutableIntStateOf(s.leastPlayedMaxGap) }
    var draftOrbitSpeed by remember(s.orbitSpeedSeconds) { mutableIntStateOf(s.orbitSpeedSeconds) }
    val twsWidth = s.outputProfile == SpatialOutputProfile.TWS
    var draftPanWidth by remember(s.panWidth, twsWidth) {
        mutableDoubleStateOf(if (twsWidth) s.panWidth.coerceIn(0.55, 0.65) else s.panWidth)
    }
    var draftSpatialDepth by remember(s.spatialDepth) { mutableDoubleStateOf(s.spatialDepth) }
    var draftWarmth by remember(s.warmth) { mutableDoubleStateOf(s.warmth) }
    var draftOrbitRadius by remember(s.orbitRadius) { mutableDoubleStateOf(s.orbitRadius) }

    val snackbarHostState = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()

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
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Back")
                    }
                },
                title = { Text(strings.settings) },
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            // 1. Theme & Language
            Text(strings.theme, style = MaterialTheme.typography.titleLarge)
            IdeaDropdown(
                label = strings.theme,
                value = s.themePreference,
                values = listOf(ThemePreference.SYSTEM, ThemePreference.LIGHT, ThemePreference.DARK),
                display = {
                    when (it) {
                        ThemePreference.SYSTEM -> strings.system
                        ThemePreference.LIGHT -> strings.light
                        ThemePreference.DARK -> strings.dark
                    }
                },
                onSelected = { pref -> controller.updateSettings(s.copy(themePreference = pref)) },
            )
            IdeaDropdown(
                label = strings.language,
                value = s.languageCode,
                values = listOf("system", "vi", "en"),
                display = {
                    when (it) {
                        "vi" -> strings.vietnamese
                        "en" -> strings.english
                        else -> strings.system
                    }
                },
                onSelected = { code -> controller.updateSettings(s.copy(languageCode = code)) },
            )

            HorizontalDivider(
                color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.10f),
                modifier = Modifier.padding(vertical = 8.dp),
            )

            // 2. Library section
            Text(strings.librarySection, style = MaterialTheme.typography.titleLarge)
            OutlinedTextField(
                value = minDurText,
                onValueChange = { minDurText = it.filter(Char::isDigit) },
                label = { Text(strings.minDuration) },
                supportingText = { Text(strings.minDurationHelp) },
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                singleLine = true,
                shape = RoundedCornerShape(16.dp),
                colors = namsTextFieldColors(),
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                value = scanDirsText,
                onValueChange = { scanDirsText = it },
                label = { Text(strings.scanDirs) },
                supportingText = { Text(strings.scanDirsHelp) },
                minLines = 1,
                maxLines = 4,
                shape = RoundedCornerShape(16.dp),
                colors = namsTextFieldColors(),
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                value = excludeDirsText,
                onValueChange = { excludeDirsText = it },
                label = { Text(strings.excludeDirs) },
                supportingText = { Text(strings.excludeDirsHelp) },
                minLines = 1,
                maxLines = 4,
                shape = RoundedCornerShape(16.dp),
                colors = namsTextFieldColors(),
                modifier = Modifier.fillMaxWidth(),
            )
            Button(
                colors = namsButtonColors(),
                onClick = {
                    val minSec = minDurText.toIntOrNull()
                    if (minSec == null || minSec !in 0..3600) {
                        scope.launch {
                            snackbarHostState.showSnackbar(
                                if (strings.isEn) "Minimum duration must be 0–3600 seconds" else "Độ dài tối thiểu phải từ 0–3600 giây",
                            )
                        }
                        return@Button
                    }
                    val scanList = scanDirsText.lines().map { it.trim() }.filter { it.isNotEmpty() }.distinct()
                    val exclList = excludeDirsText.lines().map { it.trim() }.filter { it.isNotEmpty() }.distinct()
                    controller.updateSettings(
                        s.copy(
                            minimumDurationSeconds = minSec,
                            scanDirectories = scanList,
                            excludedDirectories = exclList,
                        ),
                    )
                    controller.scanLibrary()
                },
            ) {
                Icon(Icons.Rounded.FolderOpen, contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Text(strings.saveAndScan)
            }

            Spacer(Modifier.height(4.dp))
            Text(strings.leastPlayedMaxGapTitle(draftGap), style = MaterialTheme.typography.titleMedium)
            Text(
                strings.leastPlayedMaxGapHelp(draftGap),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            NamsSlider(
                value = draftGap.coerceIn(MIN_LEAST_PLAYED_MAX_GAP, MAX_LEAST_PLAYED_MAX_GAP).toFloat(),
                valueRange = MIN_LEAST_PLAYED_MAX_GAP.toFloat()..MAX_LEAST_PLAYED_MAX_GAP.toFloat(),
                steps = MAX_LEAST_PLAYED_MAX_GAP - MIN_LEAST_PLAYED_MAX_GAP - 1,
                onValueChange = { draftGap = it.roundToInt() },
                onValueChangeFinished = { controller.updateSettings(s.copy(leastPlayedMaxGap = draftGap)) },
            )

            HorizontalDivider(
                color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.10f),
                modifier = Modifier.padding(vertical = 8.dp),
            )

            // 3. Audio section (exact match to settings_screen.dart)
            Text(strings.audioSection, style = MaterialTheme.typography.titleLarge)
            val isOffloadMode = telemetry.badgeText.contains("OFFLOAD", ignoreCase = true)
            val engineReason = telemetry.offloadBlockedReason ?: telemetry.badgeText
            Text(
                text = "Audio Engine: MEDIA3 · ${if (isOffloadMode) "OFFLOAD" else "PCM"} ($engineReason)",
                style = MaterialTheme.typography.labelMedium,
                color = namsAccentTextColor(),
            )
            SettingsSwitchRow(
                title = strings.animatedBg,
                checked = s.animatedBackgroundEnabled,
                onCheckedChange = { controller.updateSettings(s.copy(animatedBackgroundEnabled = it)) },
            )
            IdeaDropdown(
                label = strings.outputProfile,
                value = s.outputProfile,
                values = SpatialOutputProfile.entries,
                display = strings::outputProfileLabel,
                onSelected = { profile ->
                    controller.updateSettings(
                        s.copy(
                            outputProfile = profile,
                            panWidth = if (profile == SpatialOutputProfile.TWS) s.panWidth.coerceIn(0.55, 0.65) else s.panWidth,
                        ),
                    )
                },
            )
            IdeaDropdown(
                label = "Spatial effect",
                value = s.spatialPattern,
                values = SpatialPatternKind.entries,
                display = strings::spatialPatternLabel,
                onSelected = { p -> controller.updateSettings(s.copy(spatialPattern = p)) },
            )
            SettingsSwitchRow(
                title = strings.carMode,
                checked = s.outputProfile == SpatialOutputProfile.CAR,
                onCheckedChange = { enabled ->
                    controller.updateSettings(
                        s.copy(outputProfile = if (enabled) SpatialOutputProfile.CAR else SpatialOutputProfile.AUTO),
                    )
                },
            )
            if (s.outputProfile == SpatialOutputProfile.CAR) {
                IdeaDropdown(
                    label = strings.carSeatPosition,
                    value = s.carSeatPosition,
                    values = SpatialCarSeat.entries,
                    display = strings::carSeatLabel,
                    onSelected = { seat -> controller.updateSettings(s.copy(carSeatPosition = seat)) },
                )
            }
            SettingsSwitchRow(
                title = strings.eightD,
                checked = s.eightDEnabled,
                onCheckedChange = { enabled ->
                    controller.updateSettings(
                        s.copy(
                            eightDEnabled = enabled,
                            liveSpaceEnabled = if (enabled) false else s.liveSpaceEnabled,
                        ),
                    )
                },
            )
            SettingsSliderBlock(
                label = strings.rotationPeriod(draftOrbitSpeed),
                value = draftOrbitSpeed.toFloat(),
                valueRange = 1f..30f,
                onValueChange = { draftOrbitSpeed = it.roundToInt() },
                onFinished = { controller.updateSettings(s.copy(orbitSpeedSeconds = draftOrbitSpeed)) },
            )
            SettingsSliderBlock(
                label = "Width: ${"%.2f".format(draftPanWidth)}",
                value = draftPanWidth.toFloat(),
                valueRange = if (twsWidth) 0.55f..0.65f else 0f..1f,
                onValueChange = { draftPanWidth = it.toDouble() },
                onFinished = { controller.updateSettings(s.copy(panWidth = draftPanWidth)) },
            )
            SettingsSliderBlock(
                label = "Depth: ${"%.2f".format(draftSpatialDepth)}",
                value = draftSpatialDepth.toFloat(),
                valueRange = 0f..1f,
                onValueChange = { draftSpatialDepth = it.toDouble() },
                onFinished = { controller.updateSettings(s.copy(spatialDepth = draftSpatialDepth)) },
            )
            SettingsSliderBlock(
                label = "Warmth: ${"%.1f".format(draftWarmth)} dB",
                value = draftWarmth.toFloat(),
                valueRange = -3f..3f,
                onValueChange = { draftWarmth = it.toDouble() },
                onFinished = { controller.updateSettings(s.copy(warmth = draftWarmth)) },
            )
            SettingsSliderBlock(
                label = strings.orbitRadius("%.1f".format(draftOrbitRadius)),
                value = draftOrbitRadius.toFloat(),
                valueRange = 0.1f..5.0f,
                onValueChange = { draftOrbitRadius = it.toDouble() },
                onFinished = { controller.updateSettings(s.copy(orbitRadius = draftOrbitRadius)) },
            )
            IdeaDropdown(
                label = strings.crossfade,
                value = s.crossfadeSeconds,
                values = listOf(0, 3, 5, 8, 10),
                display = { if (it == 0) strings.off else strings.seconds(it) },
                onSelected = { sec -> controller.updateSettings(s.copy(crossfadeSeconds = sec)) },
            )
            Text(
                text = if (strings.isEn) {
                    "Supported formats: MP3, FLAC, WAV, OGG, M4A, AAC, OPUS · Dual-Path Offload / C++17 Spatial Engine."
                } else {
                    "Định dạng hỗ trợ: MP3, FLAC, WAV, OGG, M4A, AAC, OPUS · Dual-Path Offload / C++17 Spatial Engine."
                },
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )

            HorizontalDivider(
                color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.10f),
                modifier = Modifier.padding(vertical = 8.dp),
            )

            // 4. Native Lab Diagnostics & SQLite Backup
            SettingsSwitchRow(
                title = if (strings.isEn) "Hardware Audio Offload (DSP Deep Sleep)" else "Hardware Audio Offload (tiết kiệm pin DSP)",
                checked = s.hardwareOffloadEnabled,
                onCheckedChange = { controller.updateSettings(s.copy(hardwareOffloadEnabled = it)) },
            )
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
                OutlinedButton(
                    onClick = onExportDb,
                    colors = namsOutlinedButtonColors(),
                    border = namsOutlinedButtonBorder(),
                    modifier = Modifier.weight(1f),
                ) {
                    Icon(Icons.Rounded.Upload, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(if (strings.isEn) "Export .db" else "Xuất .db")
                }
                OutlinedButton(
                    onClick = onImportDb,
                    colors = namsOutlinedButtonColors(),
                    border = namsOutlinedButtonBorder(),
                    modifier = Modifier.weight(1f),
                ) {
                    Icon(Icons.Rounded.Download, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(if (strings.isEn) "Import .db" else "Nhập .db")
                }
            }
            AudioTelemetryDiagnosticCard(
                telemetry = telemetry,
                strings = strings,
                animatedBackgroundEnabled = s.animatedBackgroundEnabled,
            )
            Spacer(Modifier.height(24.dp))
        }
    }
}

@Composable
private fun SettingsSwitchRow(
    title: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable { onCheckedChange(!checked) }
            .padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            title,
            style = MaterialTheme.typography.bodyLarge,
            color = MaterialTheme.colorScheme.onSurface,
            modifier = Modifier.weight(1f),
        )
        Switch(
            checked = checked,
            onCheckedChange = onCheckedChange,
            colors = namsSwitchColors(),
        )
    }
}

@Composable
private fun SettingsSliderBlock(
    label: String,
    value: Float,
    valueRange: ClosedFloatingPointRange<Float>,
    onValueChange: (Float) -> Unit,
    onFinished: () -> Unit,
) {
    Column(modifier = Modifier.fillMaxWidth()) {
        Text(
            label,
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurface,
        )
        NamsSlider(
            value = value.coerceIn(valueRange.start, valueRange.endInclusive),
            valueRange = valueRange,
            onValueChange = onValueChange,
            onValueChangeFinished = onFinished,
        )
    }
}

@Composable
private fun NameInputDialog(
    title: String,
    label: String,
    initial: String,
    maxLength: Int = 80,
    strings: NamsStrings,
    onDismiss: () -> Unit,
    onConfirm: (String) -> Unit,
) {
    var text by remember(initial) { mutableStateOf(initial) }
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = MaterialTheme.colorScheme.surfaceContainer,
        title = { Text(title) },
        text = {
            OutlinedTextField(
                value = text,
                onValueChange = { if (it.length <= maxLength) text = it },
                label = { Text(label) },
                singleLine = true,
                shape = RoundedCornerShape(16.dp),
                colors = namsTextFieldColors(),
                modifier = Modifier.fillMaxWidth(),
            )
        },
        confirmButton = {
            Button(
                onClick = { onConfirm(text) },
                colors = namsButtonColors(),
            ) { Text(strings.save) }
        },
        dismissButton = {
            TextButton(
                onClick = onDismiss,
                colors = namsTextButtonColors(),
            ) { Text(strings.cancel) }
        },
    )
}

@Composable
private fun SearchableSongPickerDialog(
    title: String,
    allSongs: List<Song>,
    initialSelectedIds: Set<Long>,
    allowEmptyConfirm: Boolean,
    strings: NamsStrings,
    onDismiss: () -> Unit,
    onConfirm: (Set<Long>) -> Unit,
) {
    var query by remember { mutableStateOf("") }
    var selected by remember { mutableStateOf(initialSelectedIds) }

    val normQ = normalizeVietnameseSearch(query)
    val haystacks = remember(allSongs) {
        allSongs.associate { s ->
            s.id to normalizeVietnameseSearch("${s.title} ${s.artist} ${s.moodTags.joinToString(" ")}")
        }
    }
    val visibleSongs = remember(allSongs, haystacks, normQ) {
        if (normQ.isEmpty()) {
            allSongs
        } else {
            allSongs.filter { haystacks[it.id]?.contains(normQ) == true }
        }
    }
    val allVisibleSelected = visibleSongs.isNotEmpty() && visibleSongs.all { it.id in selected }

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = MaterialTheme.colorScheme.surfaceContainer,
        title = { Text(title) },
        text = {
            Column(modifier = Modifier.heightIn(max = 420.dp)) {
                OutlinedTextField(
                    value = query,
                    onValueChange = { query = it },
                    placeholder = { Text(strings.searchHint) },
                    leadingIcon = { Icon(Icons.Rounded.Search, contentDescription = null) },
                    singleLine = true,
                    shape = RoundedCornerShape(24.dp),
                    colors = namsTextFieldColors(),
                    modifier = Modifier.fillMaxWidth(),
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    TextButton(
                        enabled = visibleSongs.isNotEmpty(),
                        colors = namsTextButtonColors(),
                        onClick = {
                            val visIds = visibleSongs.map { it.id }.toSet()
                            selected = if (allVisibleSelected) selected - visIds else selected + visIds
                        },
                    ) {
                        Icon(
                            imageVector = if (allVisibleSelected) Icons.Rounded.Deselect else Icons.Rounded.SelectAll,
                            contentDescription = null,
                            modifier = Modifier.size(18.dp),
                        )
                        Spacer(Modifier.width(4.dp))
                        Text(if (allVisibleSelected) strings.deselectAll else strings.selectAll)
                    }
                    Spacer(Modifier.weight(1f))
                    Text(
                        strings.selectedCount(selected.size),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                LazyColumn(modifier = Modifier.weight(1f)) {
                    items(visibleSongs, key = { it.id }) { song ->
                        val checked = song.id in selected
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable {
                                    selected = if (checked) selected - song.id else selected + song.id
                                }
                                .padding(vertical = 6.dp),
                        ) {
                            Checkbox(
                                checked = checked,
                                colors = namsCheckboxColors(),
                                onCheckedChange = {
                                    selected = if (checked) selected - song.id else selected + song.id
                                },
                            )
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    song.title,
                                    color = MaterialTheme.colorScheme.onSurface,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Text(
                                    song.artist,
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {
            Button(
                enabled = allowEmptyConfirm || selected.isNotEmpty(),
                colors = namsButtonColors(),
                onClick = { onConfirm(selected) },
            ) { Text(strings.save) }
        },
        dismissButton = {
            TextButton(
                onClick = onDismiss,
                colors = namsTextButtonColors(),
            ) { Text(strings.cancel) }
        },
    )
}
