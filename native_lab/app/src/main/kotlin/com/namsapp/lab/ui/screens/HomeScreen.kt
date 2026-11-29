package com.namsapp.lab.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Label
import androidx.compose.material.icons.automirrored.rounded.LabelOff
import androidx.compose.material.icons.automirrored.rounded.TrendingUp
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Clear
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Deselect
import androidx.compose.material.icons.rounded.ExpandLess
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.Mood
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.SelectAll
import androidx.compose.material.icons.rounded.Shuffle
import androidx.compose.material.icons.rounded.SpatialAudio
import androidx.compose.material.icons.rounded.Stadium
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.namsapp.lab.audio.MusicController
import com.namsapp.lab.audio.MusicUiState
import com.namsapp.lab.domain.LibraryTab
import com.namsapp.lab.domain.Song
import com.namsapp.lab.domain.normalizeVietnameseSearch
import com.namsapp.lab.ui.components.AddToPlaylistBottomSheet
import com.namsapp.lab.ui.components.AlphabetRail
import com.namsapp.lab.ui.components.BulkTagsBottomSheet
import com.namsapp.lab.ui.components.HomeSongTile
import com.namsapp.lab.ui.components.ImbalanceRescueDialog
import com.namsapp.lab.ui.components.MiniPlayerBar
import com.namsapp.lab.ui.components.MoodShuffleScreen
import com.namsapp.lab.ui.components.NamsChoiceChip
import com.namsapp.lab.ui.components.NamsDropdownMenu
import com.namsapp.lab.ui.components.NamsModalBottomSheet
import com.namsapp.lab.ui.components.NamsSheetContainer
import com.namsapp.lab.ui.components.ShuffleModeBottomSheet
import com.namsapp.lab.ui.components.SongTagsBottomSheet
import com.namsapp.lab.ui.ocean.HomeOceanBackdrop
import com.namsapp.lab.ui.ocean.OceanWaveHeroBackdrop
import com.namsapp.lab.ui.theme.LocalNamsIsDark
import com.namsapp.lab.ui.theme.NamsStrings
import com.namsapp.lab.ui.theme.OceanAqua
import com.namsapp.lab.ui.theme.OceanDeep
import com.namsapp.lab.ui.theme.OceanLightBg
import com.namsapp.lab.ui.theme.OceanLightCard
import com.namsapp.lab.ui.theme.OceanRaised
import com.namsapp.lab.ui.theme.namsAccentTextColor
import com.namsapp.lab.ui.theme.namsButtonColors
import com.namsapp.lab.ui.theme.namsCheckboxColors
import com.namsapp.lab.ui.theme.namsTextButtonColors
import kotlinx.coroutines.launch

enum class OverlayScreen {
    NONE,
    NOW_PLAYING,
    LYRICS,
    QUEUE,
    PLAYLISTS,
    TAGS,
    LEAST_PLAYED_EXCEPTIONS,
    EXCEPTION_TIER,
    BLOCKED_LEAST_PLAYED,
    LOWEST_LEAST_PLAYED,
    MOOD_SHUFFLE,
    STATISTICS,
    NAMS_IDEA,
    SETTINGS,
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)
@Composable
fun NamsRootApp(
    uiState: MusicUiState,
    controller: MusicController,
    hasAudioPermission: Boolean,
    onRequestAudioPermission: () -> Unit,
    onSetRingtone: (Song, Boolean) -> Unit,
    onExportDb: () -> Unit,
    onImportDb: () -> Unit,
) {
    val strings = remember(uiState.settings.languageCode) {
        NamsStrings.forCode(uiState.settings.languageCode)
    }
    val isDark = LocalNamsIsDark.current

    val backStack = remember { mutableStateListOf(OverlayScreen.NONE) }
    val overlay = backStack.lastOrNull() ?: OverlayScreen.NONE
    fun pushOverlay(target: OverlayScreen) {
        if (target == OverlayScreen.NONE) {
            backStack.clear()
            backStack.add(OverlayScreen.NONE)
            return
        }
        if (backStack.lastOrNull() != target) {
            backStack.add(target)
        }
    }
    fun popOverlay() {
        if (backStack.size > 1) {
            backStack.removeAt(backStack.lastIndex)
        } else {
            backStack[0] = OverlayScreen.NONE
        }
    }

    val forceDarkStatusBar = isDark ||
        overlay == OverlayScreen.NOW_PLAYING ||
        overlay == OverlayScreen.QUEUE ||
        overlay == OverlayScreen.EXCEPTION_TIER
    val rootView = androidx.compose.ui.platform.LocalView.current
    LaunchedEffect(forceDarkStatusBar, rootView) {
        val window = (rootView.context as? android.app.Activity)?.window
        if (window != null) {
            val controllerCompat = androidx.core.view.WindowCompat.getInsetsController(window, rootView)
            controllerCompat.isAppearanceLightStatusBars = !forceDarkStatusBar
            controllerCompat.isAppearanceLightNavigationBars = !forceDarkStatusBar
        }
    }
    var namsIdeaSong by remember { mutableStateOf<Song?>(null) }
    var exceptionTierSongId by remember { mutableStateOf<Long?>(null) }

    var libraryTab by remember { mutableStateOf(LibraryTab.ALL) }
    var searchQuery by remember { mutableStateOf("") }
    var onlyUntagged by remember { mutableStateOf(false) }
    var moodFilter by remember { mutableStateOf<Set<String>>(emptySet()) }
    var expandedGroups by remember { mutableStateOf<Set<String>>(emptySet()) }

    var selectionMode by remember { mutableStateOf(false) }
    var selectedIds by remember { mutableStateOf<Set<Long>>(emptySet()) }
    var editingTagsForSong by remember { mutableStateOf<Song?>(null) }
    var addingToPlaylistSong by remember { mutableStateOf<Song?>(null) }
    var bulkTagSheetOpen by remember { mutableStateOf(false) }
    var bulkTagRemoving by remember { mutableStateOf(false) }
    var showShuffleSheet by remember { mutableStateOf(false) }
    var showMoodCheckInSheet by remember { mutableStateOf(false) }
    var homeOverflowMenu by remember { mutableStateOf(false) }

    val snackbarHostState = remember { SnackbarHostState() }
    val rootScope = rememberCoroutineScope()
    LaunchedEffect(uiState.errorMessage, uiState.noticeMessage) {
        val msg = uiState.errorMessage ?: uiState.noticeMessage
        if (msg != null) {
            snackbarHostState.showSnackbar(msg, duration = SnackbarDuration.Short)
            controller.clearBannerMessages()
        }
    }

    BackHandler(
        enabled = backStack.size > 1 || overlay != OverlayScreen.NONE || selectionMode,
    ) {
        when {
            backStack.size > 1 || overlay != OverlayScreen.NONE -> popOverlay()
            selectionMode -> {
                selectionMode = false
                selectedIds = emptySet()
            }
        }
    }

    Box(modifier = Modifier.fillMaxSize()) {
    // OceanDepthTransition matching `OceanDepthPageRoute` (300ms in / 240ms out, vertical depth drift 3.5%)
    AnimatedContent(
        targetState = overlay,
        transitionSpec = {
            val oceanSlide = targetState == OverlayScreen.NOW_PLAYING ||
                targetState == OverlayScreen.QUEUE ||
                targetState == OverlayScreen.EXCEPTION_TIER ||
                initialState == OverlayScreen.NOW_PLAYING ||
                initialState == OverlayScreen.QUEUE ||
                initialState == OverlayScreen.EXCEPTION_TIER
            if (oceanSlide) {
                (fadeIn(tween(300, easing = FastOutSlowInEasing)) +
                    slideInVertically(tween(300, easing = FastOutSlowInEasing)) { (it * 0.035f).toInt() }) togetherWith
                    (fadeOut(tween(240, easing = FastOutSlowInEasing)) +
                        slideOutVertically(tween(240, easing = FastOutSlowInEasing)) { -(it * 0.02f).toInt() })
            } else {
                fadeIn(tween(180)) togetherWith fadeOut(tween(150))
            }
        },
        label = "oceanRoute",
    ) { currentOverlay ->
        val isTopRoute = currentOverlay == overlay
        val routeSettled = transition.currentState == transition.targetState && isTopRoute
        when (currentOverlay) {
            OverlayScreen.NOW_PLAYING -> {
                NowPlayingScreen(
                    uiState = uiState,
                    controller = controller,
                    strings = strings,
                    isTopRoute = isTopRoute,
                    routeSettled = routeSettled,
                    onBack = ::popOverlay,
                    onOpenLyrics = { pushOverlay(OverlayScreen.LYRICS) },
                    onOpenQueue = { pushOverlay(OverlayScreen.QUEUE) },
                    onOpenNamsIdea = {
                        namsIdeaSong = uiState.currentSong
                        if (namsIdeaSong != null) pushOverlay(OverlayScreen.NAMS_IDEA)
                    },
                    onOpenMoodShuffle = { pushOverlay(OverlayScreen.MOOD_SHUFFLE) },
                    onOpenExceptionTiers = { targetSong ->
                        exceptionTierSongId = targetSong.id
                        pushOverlay(OverlayScreen.EXCEPTION_TIER)
                    },
                    onSetRingtone = onSetRingtone,
                )
            }
            OverlayScreen.LYRICS -> {
                LyricsScreen(
                    uiState = uiState,
                    positionMsFlow = controller.positionMs,
                    strings = strings,
                    onSeek = { controller.seekTo(it) },
                    onBack = ::popOverlay,
                )
            }
            OverlayScreen.QUEUE -> {
                QueueScreen(
                    uiState = uiState,
                    controller = controller,
                    strings = strings,
                    isTopRoute = isTopRoute,
                    onBack = ::popOverlay,
                )
            }
            OverlayScreen.PLAYLISTS -> {
                PlaylistsScreen(
                    uiState = uiState,
                    controller = controller,
                    strings = strings,
                    onOpenNowPlaying = { pushOverlay(OverlayScreen.NOW_PLAYING) },
                    onBack = ::popOverlay,
                )
            }
            OverlayScreen.TAGS -> {
                TagManagementScreen(
                    uiState = uiState,
                    controller = controller,
                    strings = strings,
                    onOpenNowPlaying = { pushOverlay(OverlayScreen.NOW_PLAYING) },
                    onBack = ::popOverlay,
                )
            }
            OverlayScreen.LEAST_PLAYED_EXCEPTIONS -> {
                LeastPlayedExceptionsScreen(
                    uiState = uiState,
                    controller = controller,
                    strings = strings,
                    onOpenExceptionTiers = { targetSong ->
                        exceptionTierSongId = targetSong.id
                        pushOverlay(OverlayScreen.EXCEPTION_TIER)
                    },
                    onBack = ::popOverlay,
                )
            }
            OverlayScreen.EXCEPTION_TIER -> {
                val targetId = exceptionTierSongId ?: uiState.currentSong?.id
                if (targetId != null) {
                    BioluminescentExceptionTierScreen(
                        songId = targetId,
                        uiState = uiState,
                        controller = controller,
                        strings = strings,
                        isTopRoute = isTopRoute,
                        onSelectOtherSong = { picked -> exceptionTierSongId = picked.id },
                        onBack = ::popOverlay,
                    )
                } else {
                    popOverlay()
                }
            }
            OverlayScreen.BLOCKED_LEAST_PLAYED -> {
                BulkLeastPlayedSongsScreen(
                    rescue = false,
                    uiState = uiState,
                    controller = controller,
                    strings = strings,
                    onBack = ::popOverlay,
                )
            }
            OverlayScreen.LOWEST_LEAST_PLAYED -> {
                BulkLeastPlayedSongsScreen(
                    rescue = true,
                    uiState = uiState,
                    controller = controller,
                    strings = strings,
                    onBack = ::popOverlay,
                )
            }
            OverlayScreen.MOOD_SHUFFLE -> {
                MoodShuffleScreen(
                    tags = uiState.tags,
                    songs = uiState.songs,
                    initialMoods = uiState.selectedMoods,
                    initialMode = uiState.shuffleMode,
                    strings = strings,
                    onApply = { mode, moods ->
                        controller.setShuffleMode(mode, moods)
                        popOverlay()
                    },
                    onBack = ::popOverlay,
                )
            }
            OverlayScreen.STATISTICS -> {
                LaunchedEffect(Unit) { controller.flushListenTimeNow() }
                StatisticsScreen(
                    uiState = uiState,
                    strings = strings,
                    onBack = ::popOverlay,
                )
            }
            OverlayScreen.NAMS_IDEA -> {
                val target = namsIdeaSong ?: uiState.currentSong
                if (target != null) {
                    NamsIdeaScreen(
                        song = target,
                        uiState = uiState,
                        controller = controller,
                        strings = strings,
                        onBack = ::popOverlay,
                    )
                } else {
                    popOverlay()
                }
            }
            OverlayScreen.SETTINGS -> {
                SettingsScreen(
                    uiState = uiState,
                    controller = controller,
                    strings = strings,
                    onExportDb = onExportDb,
                    onImportDb = onImportDb,
                    onBack = ::popOverlay,
                )
            }
            OverlayScreen.NONE -> {
                HomeScreenContent(
                    uiState = uiState,
                    controller = controller,
                    strings = strings,
                    isDark = isDark,
                    isTopRoute = isTopRoute,
                    routeSettled = routeSettled,
                    hasAudioPermission = hasAudioPermission,
                    onRequestAudioPermission = onRequestAudioPermission,
                    libraryTab = libraryTab,
                    onSelectTab = { next ->
                        if (next == LibraryTab.MOODS) {
                            if (uiState.tags.isEmpty()) {
                                pushOverlay(OverlayScreen.TAGS)
                            } else {
                                showMoodCheckInSheet = true
                            }
                        } else {
                            libraryTab = next
                        }
                    },
                    searchQuery = searchQuery,
                    onSearchQueryChange = { searchQuery = it },
                    onlyUntagged = onlyUntagged,
                    onOnlyUntaggedChange = { onlyUntagged = it },
                    moodFilter = moodFilter,
                    expandedGroups = expandedGroups,
                    onToggleGroup = { key ->
                        expandedGroups = if (key in expandedGroups) expandedGroups - key else expandedGroups + key
                    },
                    selectionMode = selectionMode,
                    selectedIds = selectedIds,
                    onBeginSelection = { id ->
                        selectionMode = true
                        selectedIds = selectedIds + id
                    },
                    onToggleSelection = { id ->
                        selectedIds = if (id in selectedIds) selectedIds - id else selectedIds + id
                    },
                    onToggleSelectAll = { visible ->
                        val allIds = visible.map { it.id }.toSet()
                        selectedIds = if (allIds.isNotEmpty() && allIds.all { it in selectedIds }) {
                            selectedIds - allIds
                        } else {
                            selectedIds + allIds
                        }
                    },
                    onExitSelection = {
                        selectionMode = false
                        selectedIds = emptySet()
                    },
                    onOpenBulkTagSheet = { remove ->
                        bulkTagRemoving = remove
                        bulkTagSheetOpen = true
                    },
                    homeOverflowMenu = homeOverflowMenu,
                    onHomeOverflowMenuChange = { homeOverflowMenu = it },
                    onOpenShuffleSheet = { showShuffleSheet = true },
                    onOpenNowPlaying = { pushOverlay(OverlayScreen.NOW_PLAYING) },
                    onOpenDestination = { dest ->
                        when (dest) {
                            "queue" -> pushOverlay(OverlayScreen.QUEUE)
                            "playlists" -> pushOverlay(OverlayScreen.PLAYLISTS)
                            "tags" -> pushOverlay(OverlayScreen.TAGS)
                            "least_played_exceptions" -> pushOverlay(OverlayScreen.LEAST_PLAYED_EXCEPTIONS)
                            "blocked_least_played" -> pushOverlay(OverlayScreen.BLOCKED_LEAST_PLAYED)
                            "lowest_least_played" -> pushOverlay(OverlayScreen.LOWEST_LEAST_PLAYED)
                            "artists" -> libraryTab = LibraryTab.ARTISTS
                            "folders" -> libraryTab = LibraryTab.FOLDERS
                            "statistics" -> pushOverlay(OverlayScreen.STATISTICS)
                            "settings" -> pushOverlay(OverlayScreen.SETTINGS)
                        }
                    },
                    onEditSongTags = { editingTagsForSong = it },
                    onAddSongToPlaylist = { addingToPlaylistSong = it },
                    onSetRingtone = onSetRingtone,
                )
            }
        }
    }

        // Global SnackbarHost mounted ABOVE all screens so notices/errors/Undo work everywhere!
        SnackbarHost(
            hostState = snackbarHostState,
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .navigationBarsPadding()
                .padding(bottom = if (overlay == OverlayScreen.NONE && uiState.currentSong != null) 88.dp else 12.dp),
        )
    }

    // ---- Shared Home Sheets & Dialogs ----

    if (showMoodCheckInSheet) {
        MoodCheckInBottomSheet(
            tags = uiState.tags,
            initialSelected = moodFilter,
            strings = strings,
            onShowAll = {
                moodFilter = emptySet()
                libraryTab = LibraryTab.MOODS
                showMoodCheckInSheet = false
            },
            onApply = { chosen ->
                moodFilter = chosen
                libraryTab = LibraryTab.MOODS
                showMoodCheckInSheet = false
            },
            onDismiss = { showMoodCheckInSheet = false },
        )
    }

    if (showShuffleSheet) {
        ShuffleModeBottomSheet(
            currentMode = uiState.shuffleMode,
            strings = strings,
            onSelectMode = { mode -> controller.setShuffleMode(mode) },
            onOpenMoodShuffleScreen = { pushOverlay(OverlayScreen.MOOD_SHUFFLE) },
            onDismiss = { showShuffleSheet = false },
        )
    }

    editingTagsForSong?.let { target ->
        SongTagsBottomSheet(
            song = target,
            allTags = uiState.tags,
            strings = strings,
            controller = controller,
            onDismiss = { editingTagsForSong = null },
        )
    }

    addingToPlaylistSong?.let { target ->
        AddToPlaylistBottomSheet(
            song = target,
            playlists = uiState.playlists,
            strings = strings,
            controller = controller,
            onDismiss = { addingToPlaylistSong = null },
        )
    }

    if (bulkTagSheetOpen) {
        val chosenSongs = remember(uiState.songs, selectedIds) {
            uiState.songs.filter { it.id in selectedIds }
        }
        BulkTagsBottomSheet(
            songs = chosenSongs,
            allTags = uiState.tags,
            remove = bulkTagRemoving,
            strings = strings,
            controller = controller,
            onApply = { tagNames ->
                if (bulkTagRemoving) {
                    controller.bulkUpdateTags(selectedIds, emptySet(), tagNames.toSet())
                } else {
                    controller.bulkUpdateTags(selectedIds, tagNames.toSet(), emptySet())
                }
                selectionMode = false
                selectedIds = emptySet()
            },
            onDismiss = { bulkTagSheetOpen = false },
        )
    }

    uiState.imbalanceEvent?.let { event ->
        ImbalanceRescueDialog(
            event = event,
            strings = strings,
            onRescue = {
                controller.rescueImbalanceSong(event) { previous ->
                    if (previous.isNotEmpty()) {
                        rootScope.launch {
                            val res = snackbarHostState.showSnackbar(
                                message = strings.rescuedSongNotice(event.song.title),
                                actionLabel = strings.undo,
                                duration = SnackbarDuration.Long,
                            )
                            if (res == SnackbarResult.ActionPerformed) {
                                controller.restorePlayCounts(previous, event.moods)
                            }
                        }
                    }
                }
            },
            onDismiss = { controller.dismissImbalancePrompt() },
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
private fun HomeScreenContent(
    uiState: MusicUiState,
    controller: MusicController,
    strings: NamsStrings,
    isDark: Boolean,
    isTopRoute: Boolean,
    routeSettled: Boolean,
    hasAudioPermission: Boolean,
    onRequestAudioPermission: () -> Unit,
    libraryTab: LibraryTab,
    onSelectTab: (LibraryTab) -> Unit,
    searchQuery: String,
    onSearchQueryChange: (String) -> Unit,
    onlyUntagged: Boolean,
    onOnlyUntaggedChange: (Boolean) -> Unit,
    moodFilter: Set<String>,
    expandedGroups: Set<String>,
    onToggleGroup: (String) -> Unit,
    selectionMode: Boolean,
    selectedIds: Set<Long>,
    onBeginSelection: (Long) -> Unit,
    onToggleSelection: (Long) -> Unit,
    onToggleSelectAll: (List<Song>) -> Unit,
    onExitSelection: () -> Unit,
    onOpenBulkTagSheet: (Boolean) -> Unit,
    homeOverflowMenu: Boolean,
    onHomeOverflowMenuChange: (Boolean) -> Unit,
    onOpenShuffleSheet: () -> Unit,
    onOpenNowPlaying: () -> Unit,
    onOpenDestination: (String) -> Unit,
    onEditSongTags: (Song) -> Unit,
    onAddSongToPlaylist: (Song) -> Unit,
    onSetRingtone: (Song, Boolean) -> Unit,
) {
    val listState = rememberLazyListState()
    val groupedListState = rememberLazyListState()
    val coroutineScope = rememberCoroutineScope()
    val scrolling = listState.isScrollInProgress || groupedListState.isScrollInProgress

    // Cached combined search haystack (`title + artist + tags`) matching `music_controller.dart:289-297`
    val searchHaystackById = remember(uiState.songs) {
        uiState.songs.associate { s ->
            s.id to normalizeVietnameseSearch("${s.title} ${s.artist} ${s.moodTags.joinToString(" ")}")
        }
    }

    val baseSongs = remember(uiState.songs, searchHaystackById, libraryTab, searchQuery, onlyUntagged, moodFilter) {
        val normQuery = normalizeVietnameseSearch(searchQuery)
        var list = uiState.songs
        if (libraryTab == LibraryTab.MOST_PLAYED) {
            list = list.filter { it.playCount > 0 }.sortedByDescending { it.playCount }.take(20)
        } else if (libraryTab == LibraryTab.MOODS) {
            list = if (moodFilter.isEmpty()) {
                list.filter { it.moodTags.isNotEmpty() }
            } else {
                val lower = moodFilter.map { it.lowercase() }.toSet()
                list.filter { s -> s.moodTags.any { it.lowercase() in lower } }
            }
        }
        if (onlyUntagged && libraryTab != LibraryTab.MOODS) {
            list = list.filter { it.moodTags.isEmpty() }
        }
        if (normQuery.isNotEmpty()) {
            list = list.filter { s ->
                searchHaystackById[s.id]?.contains(normQuery) == true
            }
        }
        list
    }

    val groupedEntries = remember(baseSongs, libraryTab) {
        if (libraryTab == LibraryTab.ARTISTS) {
            baseSongs.groupBy { it.artist }.entries.sortedBy { it.key.lowercase() }
        } else if (libraryTab == LibraryTab.FOLDERS) {
            baseSongs.groupBy { it.folderName }.entries.sortedBy { it.key.lowercase() }
        } else {
            emptyList()
        }
    }

    val allSelected = baseSongs.isNotEmpty() && baseSongs.all { it.id in selectedIds }

    Box(modifier = Modifier.fillMaxSize()) {
        // 1. Exact Home background (FishSwirlBackground(showSwirl: false, 20fps) in Dark / Ocean Light gradient)
        HomeOceanBackdrop(
            isDark = isDark,
            animate = isTopRoute && uiState.appForeground && uiState.settings.animatedBackgroundEnabled && uiState.isPlaying && !scrolling,
            modifier = Modifier.fillMaxSize(),
        )

        Scaffold(
            containerColor = Color.Transparent,
            topBar = {
                val accentText = namsAccentTextColor(isDark)
                TopAppBar(
                    colors = TopAppBarDefaults.topAppBarColors(
                        containerColor = Color.Transparent,
                        titleContentColor = MaterialTheme.colorScheme.onSurface,
                        navigationIconContentColor = MaterialTheme.colorScheme.onSurface,
                        actionIconContentColor = MaterialTheme.colorScheme.onSurface,
                    ),
                    navigationIcon = {
                        if (selectionMode) {
                            IconButton(onClick = onExitSelection) {
                                Icon(Icons.Rounded.Close, contentDescription = strings.cancel)
                            }
                        }
                    },
                    title = {
                        Text(
                            text = if (selectionMode) {
                                strings.selectedCount(selectedIds.size)
                            } else {
                                when (libraryTab) {
                                    LibraryTab.ALL -> strings.allSongs
                                    LibraryTab.MOST_PLAYED -> strings.mostPlayed
                                    LibraryTab.MOODS -> strings.moods
                                    LibraryTab.FOLDERS -> strings.folders
                                    LibraryTab.ARTISTS -> strings.browseArtists
                                }
                            },
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    },
                    actions = {
                        if (selectionMode) {
                            IconButton(
                                enabled = baseSongs.isNotEmpty(),
                                onClick = { onToggleSelectAll(baseSongs) },
                            ) {
                                Icon(
                                    if (allSelected) Icons.Rounded.Deselect else Icons.Rounded.SelectAll,
                                    contentDescription = if (allSelected) strings.deselectAll else strings.selectAll,
                                )
                            }
                            IconButton(
                                enabled = selectedIds.isNotEmpty(),
                                onClick = { onOpenBulkTagSheet(false) },
                            ) {
                                Icon(Icons.AutoMirrored.Rounded.Label, contentDescription = strings.addTags)
                            }
                            IconButton(
                                enabled = selectedIds.isNotEmpty(),
                                onClick = { onOpenBulkTagSheet(true) },
                            ) {
                                Icon(Icons.AutoMirrored.Rounded.LabelOff, contentDescription = strings.removeTags)
                            }
                        } else {
                            IconButton(
                                enabled = !uiState.scanning,
                                onClick = {
                                    if (hasAudioPermission) controller.scanLibrary() else onRequestAudioPermission()
                                },
                            ) {
                                Icon(Icons.Rounded.Refresh, contentDescription = strings.scanDevice)
                            }
                            IconButton(onClick = { controller.toggleEightD() }) {
                                Icon(
                                    Icons.Rounded.SpatialAudio,
                                    contentDescription = strings.eightD,
                                    tint = if (uiState.settings.eightDEnabled) accentText else MaterialTheme.colorScheme.onSurface,
                                )
                            }
                            IconButton(onClick = { controller.toggleLiveSpace() }) {
                                Icon(
                                    Icons.Rounded.Stadium,
                                    contentDescription = strings.spaceLabel,
                                    tint = if (uiState.settings.liveSpaceEnabled) accentText else MaterialTheme.colorScheme.onSurface,
                                )
                            }
                            IconButton(onClick = onOpenShuffleSheet) {
                                Icon(Icons.Rounded.Shuffle, contentDescription = strings.shuffleMode)
                            }
                            Box {
                                IconButton(onClick = { onHomeOverflowMenuChange(true) }) {
                                    Icon(Icons.Rounded.MoreVert, contentDescription = "More")
                                }
                                NamsDropdownMenu(
                                    expanded = homeOverflowMenu,
                                    onDismissRequest = { onHomeOverflowMenuChange(false) },
                                ) {
                                    val menuTextColor = MaterialTheme.colorScheme.onSurface
                                    val divColor = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.10f)
                                    DropdownMenuItem(text = { Text(strings.queue, color = menuTextColor) }, onClick = { onHomeOverflowMenuChange(false); onOpenDestination("queue") })
                                    DropdownMenuItem(text = { Text(strings.playlists, color = menuTextColor) }, onClick = { onHomeOverflowMenuChange(false); onOpenDestination("playlists") })
                                    DropdownMenuItem(text = { Text(strings.manageTags, color = menuTextColor) }, onClick = { onHomeOverflowMenuChange(false); onOpenDestination("tags") })
                                    DropdownMenuItem(text = { Text(strings.leastPlayedExceptionsTitle, color = menuTextColor) }, onClick = { onHomeOverflowMenuChange(false); onOpenDestination("least_played_exceptions") })
                                    DropdownMenuItem(text = { Text(strings.blockedLeastPlayedTitle, color = menuTextColor) }, onClick = { onHomeOverflowMenuChange(false); onOpenDestination("blocked_least_played") })
                                    DropdownMenuItem(text = { Text(strings.lowestLeastPlayedTitle, color = menuTextColor) }, onClick = { onHomeOverflowMenuChange(false); onOpenDestination("lowest_least_played") })
                                    HorizontalDivider(color = divColor)
                                    DropdownMenuItem(text = { Text(strings.browseArtists, color = menuTextColor) }, onClick = { onHomeOverflowMenuChange(false); onOpenDestination("artists") })
                                    DropdownMenuItem(text = { Text(strings.browseFolders, color = menuTextColor) }, onClick = { onHomeOverflowMenuChange(false); onOpenDestination("folders") })
                                    HorizontalDivider(color = divColor)
                                    DropdownMenuItem(text = { Text(strings.statistics, color = menuTextColor) }, onClick = { onHomeOverflowMenuChange(false); onOpenDestination("statistics") })
                                    DropdownMenuItem(text = { Text(strings.settings, color = menuTextColor) }, onClick = { onHomeOverflowMenuChange(false); onOpenDestination("settings") })
                                }
                            }
                        }
                    },
                )
            },
            bottomBar = {
                val navSelected = when (libraryTab) {
                    LibraryTab.ALL -> 0
                    LibraryTab.MOST_PLAYED -> 1
                    LibraryTab.MOODS -> 2
                    LibraryTab.FOLDERS -> 3
                    LibraryTab.ARTISTS -> 0
                }
                NamsBottomNavigationBar(
                    isDark = isDark,
                    selectedIndex = navSelected,
                    items = listOf(
                        Triple(Icons.Rounded.LibraryMusic, strings.allSongs) { onSelectTab(LibraryTab.ALL) },
                        Triple(Icons.AutoMirrored.Rounded.TrendingUp, strings.mostPlayed) { onSelectTab(LibraryTab.MOST_PLAYED) },
                        Triple(Icons.Rounded.Mood, strings.moods) { onSelectTab(LibraryTab.MOODS) },
                        Triple(Icons.Rounded.Folder, strings.folders) { onSelectTab(LibraryTab.FOLDERS) },
                    ),
                )
            },
        ) { innerPadding ->
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(innerPadding),
            ) {
                if (uiState.scanning || uiState.loading) {
                    LinearProgressIndicator(
                        modifier = Modifier.fillMaxWidth(),
                        color = namsAccentTextColor(isDark),
                        trackColor = OceanAqua.copy(alpha = 0.20f),
                    )
                }

                // 1. Exact Home Hero Ocean Wave Card (`160dp`, `24dp` radius, `#43E0D3` 52% border)
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 8.dp)
                        .height(160.dp)
                        .clip(RoundedCornerShape(24.dp))
                        .border(1.25.dp, OceanAqua.copy(alpha = 0.52f), RoundedCornerShape(24.dp)),
                ) {
                    OceanWaveHeroBackdrop(
                        retainVideo = isTopRoute && uiState.appForeground && uiState.settings.animatedBackgroundEnabled,
                        playVideo = isTopRoute && uiState.appForeground && uiState.settings.animatedBackgroundEnabled && uiState.isPlaying && !scrolling,
                        routeSettled = routeSettled,
                        modifier = Modifier.fillMaxSize().clip(RoundedCornerShape(23.dp)),
                    ) {
                        Column(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(start = 22.dp, top = 16.dp, end = 22.dp, bottom = 14.dp),
                            verticalArrangement = Arrangement.Center,
                        ) {
                            Text(
                                text = strings.appTitle.uppercase(),
                                style = MaterialTheme.typography.labelMedium,
                                color = Color(0xFF8CEFE9),
                                letterSpacing = 2.5.sp,
                                fontWeight = FontWeight.ExtraBold,
                            )
                            Spacer(Modifier.height(6.dp))
                            Text(
                                text = strings.songCount(uiState.songs.size),
                                style = MaterialTheme.typography.headlineSmall.copy(
                                    color = Color.White,
                                    fontWeight = FontWeight.ExtraBold,
                                    shadow = Shadow(
                                        color = Color(0x8A000000),
                                        offset = Offset(0f, 1f),
                                        blurRadius = 8f,
                                    ),
                                ),
                            )
                        }
                    }
                }

                // 2. Exact "Chưa gắn tag" pill chip (`home_screen.dart:543-563`, hidden on MOODS tab)
                if (libraryTab != LibraryTab.MOODS) {
                    val accentText = namsAccentTextColor(isDark)
                    val chipShape = RoundedCornerShape(24.dp)
                    val chipBg = if (onlyUntagged) {
                        OceanAqua.copy(alpha = if (isDark) 0.18f else 0.24f)
                    } else {
                        if (isDark) OceanRaised.copy(alpha = 0.72f) else OceanLightCard
                    }
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 2.dp),
                    ) {
                        Row(
                            modifier = Modifier
                                .clip(chipShape)
                                .background(chipBg)
                                .border(1.dp, OceanAqua.copy(alpha = 0.42f), chipShape)
                                .clickable { onOnlyUntaggedChange(!onlyUntagged) }
                                .padding(horizontal = 14.dp, vertical = 7.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            if (onlyUntagged) {
                                Icon(
                                    Icons.Rounded.Check,
                                    contentDescription = null,
                                    tint = accentText,
                                    modifier = Modifier.size(16.dp),
                                )
                                Spacer(Modifier.width(6.dp))
                            }
                            Text(
                                text = strings.untaggedOnly,
                                style = MaterialTheme.typography.labelLarge,
                                fontWeight = if (onlyUntagged) FontWeight.SemiBold else FontWeight.Medium,
                                color = if (onlyUntagged) accentText else MaterialTheme.colorScheme.onSurface,
                            )
                        }
                    }
                }

                // 3. Exact dense rounded Search Field (`home_screen.dart:568-615`, `isDense: true`, `44dp`, `24dp` pill)
                NamsDenseSearchBar(
                    query = searchQuery,
                    hint = strings.searchHint,
                    clearDescription = strings.clearSearch,
                    isDark = isDark,
                    onQueryChange = onSearchQueryChange,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 16.dp, top = 6.dp, end = 16.dp, bottom = 6.dp),
                )

                // 4. Song list + AlphabetRail + floating MiniPlayer
                Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
                    val bottomPad = if (uiState.currentSong != null) 88.dp else 8.dp
                    Column(modifier = Modifier.fillMaxSize()) {
                        if (libraryTab == LibraryTab.MOODS && moodFilter.isNotEmpty()) {
                            Text(
                                text = strings.todayMoods(moodFilter.joinToString(" · ")),
                                style = MaterialTheme.typography.labelLarge,
                                modifier = Modifier.padding(start = 16.dp, top = 8.dp, end = 16.dp, bottom = 4.dp),
                            )
                        }

                        if (!hasAudioPermission && uiState.songs.isEmpty()) {
                            EmptyLibraryView(
                                loading = false,
                                message = if (strings.isEn) "Grant audio permission to scan your offline music library." else "Hãy cấp quyền đọc âm thanh để quét thư viện nhạc offline.",
                                buttonLabel = if (strings.isEn) "Grant permission" else "Cấp quyền đọc nhạc",
                                onAction = onRequestAudioPermission,
                            )
                        } else if (baseSongs.isEmpty()) {
                            val tabEmptyMsg = when {
                                uiState.loading || uiState.scanning -> strings.loadingLibrary
                                libraryTab == LibraryTab.MOODS && uiState.tags.isEmpty() -> strings.noTagsPrompt
                                searchQuery.isNotBlank() || onlyUntagged ->
                                    if (strings.isEn) "No matching songs found." else "Chưa có bài hát phù hợp."
                                libraryTab == LibraryTab.MOST_PLAYED -> strings.emptyMostPlayed
                                libraryTab == LibraryTab.MOODS -> strings.emptyMoods
                                libraryTab == LibraryTab.FOLDERS -> strings.emptyFolders
                                libraryTab == LibraryTab.ARTISTS -> strings.emptyArtists
                                else -> strings.emptyAllSongs
                            }
                            EmptyLibraryView(
                                loading = uiState.loading || uiState.scanning,
                                message = tabEmptyMsg,
                                buttonLabel = if (libraryTab == LibraryTab.MOODS && uiState.tags.isEmpty()) strings.manageTags else strings.rescanDevice,
                                onAction = {
                                    if (libraryTab == LibraryTab.MOODS && uiState.tags.isEmpty()) {
                                        onOpenDestination("tags")
                                    } else {
                                        controller.scanLibrary()
                                    }
                                },
                            )
                        } else if (libraryTab == LibraryTab.ARTISTS || libraryTab == LibraryTab.FOLDERS) {
                            // Exact inline expandable accordion groups (`_GroupedSongList`)
                            LazyColumn(
                                state = groupedListState,
                                contentPadding = PaddingValues(bottom = bottomPad),
                                modifier = Modifier.fillMaxSize(),
                            ) {
                                groupedEntries.forEach { (groupKey, groupSongs) ->
                                    val storageKey = "${libraryTab.name}:$groupKey"
                                    val isExpanded = storageKey in expandedGroups
                                    item(key = "hdr_$storageKey") {
                                        ListItem(
                                            colors = ListItemDefaults.colors(
                                                containerColor = Color.Transparent,
                                                headlineColor = MaterialTheme.colorScheme.onSurface,
                                                supportingColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                                trailingIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                            ),
                                            headlineContent = { Text(groupKey.ifBlank { strings.unknown }, fontWeight = FontWeight.Medium) },
                                            supportingContent = { Text(strings.songCount(groupSongs.size)) },
                                            trailingContent = {
                                                Icon(
                                                    if (isExpanded) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore,
                                                    contentDescription = null,
                                                )
                                            },
                                            modifier = Modifier.clickable { onToggleGroup(storageKey) },
                                        )
                                    }
                                    if (isExpanded) {
                                        items(groupSongs, key = { "grp_${storageKey}_${it.id}" }) { song ->
                                            Row(
                                                modifier = Modifier
                                                    .fillMaxWidth()
                                                    .combinedClickable(
                                                        onClick = {
                                                            if (selectionMode) {
                                                                onToggleSelection(song.id)
                                                            } else {
                                                                val idx = groupSongs.indexOf(song).coerceAtLeast(0)
                                                                controller.playFromList(groupSongs, idx)
                                                                onOpenNowPlaying()
                                                            }
                                                        },
                                                        onLongClick = { onBeginSelection(song.id) },
                                                    )
                                                    .padding(start = 24.dp, end = 16.dp, top = 10.dp, bottom = 10.dp),
                                                verticalAlignment = Alignment.CenterVertically,
                                            ) {
                                                if (selectionMode) {
                                                    Checkbox(
                                                        checked = song.id in selectedIds,
                                                        colors = namsCheckboxColors(),
                                                        onCheckedChange = { onToggleSelection(song.id) },
                                                    )
                                                } else {
                                                    Icon(
                                                        Icons.Rounded.MusicNote,
                                                        contentDescription = null,
                                                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                                        modifier = Modifier.size(22.dp),
                                                    )
                                                }
                                                Spacer(Modifier.width(16.dp))
                                                Column(modifier = Modifier.weight(1f)) {
                                                    Text(
                                                        song.title,
                                                        color = MaterialTheme.colorScheme.onSurface,
                                                        maxLines = 1,
                                                        overflow = TextOverflow.Ellipsis,
                                                    )
                                                    Text(
                                                        "${song.artist} · ${strings.viewsCount(song.playCount)}",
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
                            }
                        } else {
                            Box(modifier = Modifier.fillMaxSize()) {
                                LazyColumn(
                                    state = listState,
                                    contentPadding = PaddingValues(bottom = bottomPad),
                                    modifier = Modifier.fillMaxSize(),
                                ) {
                                    itemsIndexed(baseSongs, key = { _, s -> s.id }) { idx, song ->
                                        val isCurrent = uiState.currentSong?.id == song.id
                                        HomeSongTile(
                                            index = idx,
                                            song = song,
                                            tab = libraryTab,
                                            isCurrent = isCurrent,
                                            isSelecting = selectionMode,
                                            selected = song.id in selectedIds,
                                            strings = strings,
                                            onClick = {
                                                if (selectionMode) {
                                                    onToggleSelection(song.id)
                                                } else {
                                                    controller.playFromList(baseSongs, idx)
                                                    onOpenNowPlaying()
                                                }
                                            },
                                            onLongClick = { onBeginSelection(song.id) },
                                            onPlayNext = { controller.addToQueueNext(song) },
                                            onAddToPlaylist = { onAddSongToPlaylist(song) },
                                            onEditTags = { onEditSongTags(song) },
                                            onSetRingtone = { onSetRingtone(song, false) },
                                            onSetAlarm = { onSetRingtone(song, true) },
                                        )
                                    }
                                }
                                if (baseSongs.size > 15) {
                                    AlphabetRail(
                                        onLetter = { letter ->
                                            val idx = if (letter == '#') {
                                                baseSongs.indexOfFirst { it.title.firstOrNull()?.isLetter() != true }
                                            } else {
                                                baseSongs.indexOfFirst { it.title.uppercase().startsWith(letter) }
                                            }
                                            if (idx >= 0) {
                                                coroutineScope.launch { listState.scrollToItem(idx) }
                                            }
                                        },
                                        modifier = Modifier
                                            .align(Alignment.CenterEnd)
                                            .padding(end = 2.dp, bottom = bottomPad),
                                    )
                                }
                            }
                        }
                    }

                    // Floating MiniPlayer at exact bottom of list area
                    uiState.currentSong?.let { cur ->
                        MiniPlayerBar(
                            song = cur,
                            isPlaying = uiState.isPlaying,
                            isDark = isDark,
                            onOpenNowPlaying = onOpenNowPlaying,
                            onTogglePlay = { controller.togglePlayPause() },
                            modifier = Modifier.align(Alignment.BottomCenter),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun NamsDenseSearchBar(
    query: String,
    hint: String,
    clearDescription: String,
    isDark: Boolean,
    onQueryChange: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    var focused by remember { mutableStateOf(false) }
    val shape = RoundedCornerShape(24.dp)
    val fill = if (isDark) OceanRaised.copy(alpha = 0.72f) else OceanLightCard
    val borderColor = if (focused) OceanAqua else OceanAqua.copy(alpha = 0.42f)
    val borderWidth = if (focused) 1.5.dp else 1.dp
    val accentText = namsAccentTextColor(isDark)

    Row(
        modifier = modifier
            .height(44.dp)
            .clip(shape)
            .background(fill)
            .border(borderWidth, borderColor, shape)
            .padding(start = 14.dp, end = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            imageVector = Icons.Rounded.Search,
            contentDescription = null,
            tint = if (focused) accentText else MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.size(20.dp),
        )
        Spacer(Modifier.width(10.dp))
        Box(
            modifier = Modifier.weight(1f),
            contentAlignment = Alignment.CenterStart,
        ) {
            if (query.isEmpty()) {
                Text(
                    text = hint,
                    style = MaterialTheme.typography.bodyLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.80f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            BasicTextField(
                value = query,
                onValueChange = onQueryChange,
                singleLine = true,
                textStyle = MaterialTheme.typography.bodyLarge.copy(
                    color = MaterialTheme.colorScheme.onSurface,
                ),
                cursorBrush = SolidColor(accentText),
                modifier = Modifier
                    .fillMaxWidth()
                    .onFocusChanged { focused = it.isFocused },
            )
        }
        if (query.isNotEmpty()) {
            IconButton(
                onClick = { onQueryChange("") },
                modifier = Modifier.size(34.dp),
            ) {
                Icon(
                    Icons.Rounded.Clear,
                    contentDescription = clearDescription,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(18.dp),
                )
            }
        }
    }
}

/**
 * Exact 1:1 port of Flutter's `NavigationBar` (`app_theme.dart:59-69`):
 * `18dp`-rounded `64x32dp` aqua-bordered indicator pill + high-contrast active/inactive icons & labels.
 */
@Composable
private fun NamsBottomNavigationBar(
    isDark: Boolean,
    selectedIndex: Int,
    items: List<Triple<ImageVector, String, () -> Unit>>,
) {
    val barBg = if (isDark) OceanDeep.copy(alpha = 0.94f) else OceanLightBg
    val accentText = namsAccentTextColor(isDark)
    val indicatorFill = OceanAqua.copy(alpha = if (isDark) 0.14f else 0.20f)
    val indicatorBorder = OceanAqua.copy(alpha = if (isDark) 0.24f else 0.34f)
    val pillShape = RoundedCornerShape(18.dp)

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(barBg),
    ) {
        HorizontalDivider(color = OceanAqua.copy(alpha = if (isDark) 0.20f else 0.26f))
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .height(74.dp)
                .padding(horizontal = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            items.forEachIndexed { idx, (icon, label, onClick) ->
                val selected = idx == selectedIndex
                val interactionSource = remember { MutableInteractionSource() }
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .clickable(
                            interactionSource = interactionSource,
                            indication = null,
                            onClick = onClick,
                        )
                        .padding(vertical = 8.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center,
                ) {
                    Box(
                        modifier = Modifier
                            .width(64.dp)
                            .height(32.dp)
                            .clip(pillShape)
                            .then(
                                if (selected) {
                                    Modifier
                                        .background(indicatorFill)
                                        .border(1.dp, indicatorBorder, pillShape)
                                } else {
                                    Modifier
                                },
                            ),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(
                            imageVector = icon,
                            contentDescription = label,
                            tint = if (selected) accentText else MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.size(23.dp),
                        )
                    }
                    Spacer(Modifier.height(4.dp))
                    Text(
                        text = label,
                        fontSize = 11.5.sp,
                        lineHeight = 14.sp,
                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                        color = if (selected) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

@Composable
private fun EmptyLibraryView(
    loading: Boolean,
    message: String,
    buttonLabel: String,
    onAction: () -> Unit,
) {
    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            modifier = Modifier.padding(horizontal = 24.dp),
        ) {
            Icon(
                Icons.Rounded.LibraryMusic,
                contentDescription = null,
                modifier = Modifier.size(64.dp),
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(16.dp))
            Text(
                message,
                textAlign = TextAlign.Center,
                color = MaterialTheme.colorScheme.onSurface,
            )
            Spacer(Modifier.height(12.dp))
            Button(
                enabled = !loading,
                colors = namsButtonColors(),
                onClick = onAction,
            ) {
                Text(buttonLabel)
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
private fun MoodCheckInBottomSheet(
    tags: List<com.namsapp.lab.domain.TagItem>,
    initialSelected: Set<String>,
    strings: NamsStrings,
    onShowAll: () -> Unit,
    onApply: (Set<String>) -> Unit,
    onDismiss: () -> Unit,
) {
    var selected by remember { mutableStateOf(initialSelected) }
    NamsModalBottomSheet(onDismissRequest = onDismiss) {
        NamsSheetContainer {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .navigationBarsPadding()
                    .padding(start = 20.dp, end = 20.dp, top = 6.dp, bottom = 24.dp),
            ) {
                Text(
                    strings.moodCheckInTitle,
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.onSurface,
                )
                Spacer(Modifier.height(6.dp))
                Text(
                    strings.moodCheckInHint,
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                Spacer(Modifier.height(14.dp))
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    tags.forEach { tag ->
                        val isSel = tag.name in selected
                        NamsChoiceChip(
                            selected = isSel,
                            label = tag.name,
                            leadingIcon = if (isSel) Icons.Rounded.Check else null,
                            onClick = { selected = if (isSel) selected - tag.name else selected + tag.name },
                        )
                    }
                }
                Spacer(Modifier.height(16.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.End,
                ) {
                    TextButton(
                        onClick = onShowAll,
                        colors = namsTextButtonColors(),
                    ) { Text(strings.showAllMoods) }
                    Spacer(Modifier.width(8.dp))
                    Button(
                        enabled = selected.isNotEmpty(),
                        colors = namsButtonColors(),
                        onClick = { onApply(selected) },
                    ) { Text(strings.showSongs) }
                }
            }
        }
    }
}
