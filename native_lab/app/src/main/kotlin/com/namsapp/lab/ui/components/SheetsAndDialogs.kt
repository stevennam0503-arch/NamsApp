package com.namsapp.lab.ui.components

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.Label
import androidx.compose.material.icons.automirrored.rounded.PlaylistAdd
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.CheckBox
import androidx.compose.material.icons.rounded.CheckBoxOutlineBlank
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Deselect
import androidx.compose.material.icons.rounded.IndeterminateCheckBox
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.SelectAll
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.namsapp.lab.audio.MusicController
import com.namsapp.lab.domain.ShuffleMode
import com.namsapp.lab.domain.Song
import com.namsapp.lab.domain.TagItem
import com.namsapp.lab.domain.UserPlaylist
import com.namsapp.lab.domain.normalizeVietnameseSearch
import com.namsapp.lab.ui.theme.NamsDarkOceanTheme
import com.namsapp.lab.ui.theme.NamsStrings
import com.namsapp.lab.ui.theme.namsAccentTextColor
import com.namsapp.lab.ui.theme.namsButtonColors
import com.namsapp.lab.ui.theme.namsCheckboxColors
import com.namsapp.lab.ui.theme.namsTextButtonColors
import com.namsapp.lab.ui.theme.namsTextFieldColors

@Composable
private fun MaybeDarkOcean(
    forceDarkOcean: Boolean,
    content: @Composable () -> Unit,
) {
    if (forceDarkOcean) {
        NamsDarkOceanTheme(content = content)
    } else {
        content()
    }
}

/**
 * 1:1 port of `showShuffleModeSheet` from `lib/presentation/shuffle_mode_sheet.dart`.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ShuffleModeBottomSheet(
    currentMode: ShuffleMode,
    strings: NamsStrings,
    onSelectMode: (ShuffleMode) -> Unit,
    onOpenMoodShuffleScreen: () -> Unit,
    onDismiss: () -> Unit,
    forceDarkOcean: Boolean = false,
) {
    NamsModalBottomSheet(onDismissRequest = onDismiss) {
        MaybeDarkOcean(forceDarkOcean) {
            NamsSheetContainer {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .navigationBarsPadding()
                        .verticalScroll(rememberScrollState())
                        .padding(start = 20.dp, end = 20.dp, top = 6.dp, bottom = 24.dp),
                ) {
                    Text(
                        strings.playbackMode,
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                    Spacer(Modifier.height(10.dp))
                    ShuffleOptionRow(
                        title = strings.inOrder,
                        subtitle = strings.inOrderDescription,
                        selected = currentMode == ShuffleMode.OFF,
                        onClick = { onSelectMode(ShuffleMode.OFF); onDismiss() },
                    )
                    ShuffleOptionRow(
                        title = strings.uniformShuffle,
                        subtitle = strings.uniformShuffleDescription,
                        selected = currentMode == ShuffleMode.UNIFORM,
                        onClick = { onSelectMode(ShuffleMode.UNIFORM); onDismiss() },
                    )
                    ShuffleOptionRow(
                        title = strings.leastPlayedShuffle,
                        subtitle = strings.leastPlayedDescription,
                        selected = currentMode == ShuffleMode.LEAST_PLAYED,
                        onClick = { onSelectMode(ShuffleMode.LEAST_PLAYED); onDismiss() },
                    )
                    ListItem(
                        colors = ListItemDefaults.colors(
                            containerColor = Color.Transparent,
                            headlineColor = MaterialTheme.colorScheme.onSurface,
                            supportingColor = MaterialTheme.colorScheme.onSurfaceVariant,
                            leadingIconColor = namsAccentTextColor(),
                            trailingIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                        ),
                        leadingContent = { Icon(Icons.AutoMirrored.Rounded.Label, contentDescription = null) },
                        headlineContent = { Text(strings.leastPlayedMoodShuffle) },
                        supportingContent = { Text(strings.leastPlayedMoodDescription) },
                        trailingContent = { Icon(Icons.Rounded.ChevronRight, contentDescription = null) },
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                onDismiss()
                                onOpenMoodShuffleScreen()
                            },
                    )
                }
            }
        }
    }
}

@Composable
private fun ShuffleOptionRow(
    title: String,
    subtitle: String,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val accent = namsAccentTextColor()
    ListItem(
        colors = ListItemDefaults.colors(
            containerColor = Color.Transparent,
            headlineColor = if (selected) accent else MaterialTheme.colorScheme.onSurface,
            supportingColor = MaterialTheme.colorScheme.onSurfaceVariant,
        ),
        headlineContent = {
            Text(
                title,
                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            )
        },
        supportingContent = { Text(subtitle) },
        trailingContent = {
            if (selected) {
                Icon(Icons.Rounded.Check, contentDescription = null, tint = accent)
            }
        },
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick),
    )
}

/**
 * 1:1 port of `_MoodShuffleScreen` from `lib/presentation/mood_shuffle_screen.dart`.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MoodShuffleScreen(
    tags: List<TagItem>,
    songs: List<Song>,
    initialMoods: Set<String>,
    initialMode: ShuffleMode,
    strings: NamsStrings,
    onApply: (ShuffleMode, Set<String>) -> Unit,
    onBack: () -> Unit,
) {
    var search by remember { mutableStateOf("") }
    var selectedMoods by remember { mutableStateOf(initialMoods) }
    var mode by remember {
        mutableStateOf(
            if (initialMode == ShuffleMode.MOOD) ShuffleMode.MOOD else ShuffleMode.LEAST_PLAYED_MOOD,
        )
    }

    val tagCounts = remember(songs) {
        val m = HashMap<String, Int>()
        for (s in songs) {
            for (t in s.moodTags) {
                val key = t.lowercase()
                m[key] = (m[key] ?: 0) + 1
            }
        }
        m
    }
    val normQ = normalizeVietnameseSearch(search)
    val visibleTags = remember(tags, normQ) {
        if (normQ.isEmpty()) tags else tags.filter { normalizeVietnameseSearch(it.name).contains(normQ) }
    }
    val allVisibleSelected = visibleTags.isNotEmpty() && visibleTags.all { it.name in selectedMoods }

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
                title = { Text(strings.playbackMode) },
                actions = {
                    IconButton(
                        enabled = visibleTags.isNotEmpty(),
                        onClick = {
                            selectedMoods = if (allVisibleSelected) {
                                selectedMoods - visibleTags.map { it.name }.toSet()
                            } else {
                                selectedMoods + visibleTags.map { it.name }.toSet()
                            }
                        },
                    ) {
                        Icon(
                            imageVector = if (allVisibleSelected) Icons.Rounded.Deselect else Icons.Rounded.SelectAll,
                            contentDescription = if (allVisibleSelected) strings.deselectAll else strings.selectAll,
                        )
                    }
                },
            )
        },
        bottomBar = {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .navigationBarsPadding()
                    .padding(horizontal = 16.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    strings.selectedCount(selectedMoods.size),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurface,
                )
                Spacer(Modifier.weight(1f))
                TextButton(
                    onClick = onBack,
                    colors = namsTextButtonColors(),
                ) { Text(strings.cancel) }
                Spacer(Modifier.width(8.dp))
                Button(
                    enabled = selectedMoods.isNotEmpty(),
                    colors = namsButtonColors(),
                    onClick = { onApply(mode, selectedMoods) },
                ) {
                    Text(strings.apply)
                }
            }
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 8.dp),
            ) {
                SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
                    SegmentedButton(
                        selected = mode == ShuffleMode.LEAST_PLAYED_MOOD,
                        onClick = { mode = ShuffleMode.LEAST_PLAYED_MOOD },
                        shape = SegmentedButtonDefaults.itemShape(0, 2),
                        colors = namsSegmentedButtonColors(),
                    ) { Text(strings.leastPlayedShuffle) }
                    SegmentedButton(
                        selected = mode == ShuffleMode.MOOD,
                        onClick = { mode = ShuffleMode.MOOD },
                        shape = SegmentedButtonDefaults.itemShape(1, 2),
                        colors = namsSegmentedButtonColors(),
                    ) { Text(strings.byMood) }
                }
                Spacer(Modifier.height(8.dp))
                Text(
                    text = if (mode == ShuffleMode.LEAST_PLAYED_MOOD) {
                        strings.leastPlayedMoodDescription
                    } else {
                        strings.playSelectedMood
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                Spacer(Modifier.height(12.dp))
                OutlinedTextField(
                    value = search,
                    onValueChange = { search = it },
                    singleLine = true,
                    placeholder = { Text(strings.searchHint) },
                    leadingIcon = { Icon(Icons.Rounded.Search, contentDescription = null) },
                    shape = RoundedCornerShape(24.dp),
                    colors = namsTextFieldColors(),
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            LazyColumn(modifier = Modifier.weight(1f)) {
                items(visibleTags, key = { it.id }) { tag ->
                    val checked = tag.name in selectedMoods
                    val count = tagCounts[tag.name.lowercase()] ?: 0
                    ListItem(
                        colors = ListItemDefaults.colors(
                            containerColor = Color.Transparent,
                            headlineColor = MaterialTheme.colorScheme.onSurface,
                            supportingColor = MaterialTheme.colorScheme.onSurfaceVariant,
                        ),
                        headlineContent = { Text(tag.name) },
                        supportingContent = { Text(strings.tagSongCount(count)) },
                        trailingContent = {
                            Checkbox(
                                checked = checked,
                                colors = namsCheckboxColors(),
                                onCheckedChange = { c ->
                                    selectedMoods = if (c) selectedMoods + tag.name else selectedMoods - tag.name
                                },
                            )
                        },
                        modifier = Modifier.clickable {
                            selectedMoods = if (checked) selectedMoods - tag.name else selectedMoods + tag.name
                        },
                    )
                }
            }
        }
    }
}

/**
 * 1:1 port of `showSongTagsSheet` from `lib/presentation/song_tags_sheet.dart`.
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun SongTagsBottomSheet(
    song: Song,
    allTags: List<TagItem>,
    strings: NamsStrings,
    controller: MusicController,
    onDismiss: () -> Unit,
    forceDarkOcean: Boolean = false,
) {
    var selectedNames by remember(song.id) { mutableStateOf(song.moodTags.toSet()) }
    var newTagInput by remember { mutableStateOf("") }

    val cleanQuery = newTagInput.trim().replace(Regex("\\s+"), " ")
    val existingMatch = allTags.firstOrNull { it.name.equals(cleanQuery, ignoreCase = true) }

    NamsModalBottomSheet(onDismissRequest = onDismiss) {
        MaybeDarkOcean(forceDarkOcean) {
            NamsSheetContainer {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .imePadding()
                        .navigationBarsPadding()
                        .padding(start = 20.dp, end = 20.dp, top = 6.dp, bottom = 20.dp),
                ) {
                    Text(
                        strings.tagsForSong(song.title),
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                    Spacer(Modifier.height(12.dp))
                    if (allTags.isEmpty()) {
                        Text(
                            strings.noTagsPrompt,
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.height(8.dp))
                    }
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(max = 210.dp)
                            .verticalScroll(rememberScrollState()),
                    ) {
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            allTags.forEach { tag ->
                                val isSel = selectedNames.any { it.equals(tag.name, ignoreCase = true) }
                                NamsChoiceChip(
                                    selected = isSel,
                                    label = tag.name,
                                    leadingIcon = if (isSel) Icons.Rounded.Check else null,
                                    onClick = {
                                        selectedNames = if (isSel) {
                                            selectedNames.filterNot { it.equals(tag.name, ignoreCase = true) }.toSet()
                                        } else {
                                            selectedNames + tag.name
                                        }
                                    },
                                )
                            }
                        }
                    }
                    Spacer(Modifier.height(12.dp))
                    OutlinedTextField(
                        value = newTagInput,
                        onValueChange = { if (it.length <= 24) newTagInput = it },
                        singleLine = true,
                        label = { Text(strings.addNewTag) },
                        supportingText = { Text("${newTagInput.length}/24") },
                        shape = RoundedCornerShape(16.dp),
                        colors = namsTextFieldColors(),
                        trailingIcon = {
                            IconButton(
                                enabled = cleanQuery.isNotEmpty(),
                                onClick = {
                                    if (existingMatch != null) {
                                        selectedNames = selectedNames + existingMatch.name
                                        newTagInput = ""
                                    } else if (cleanQuery.isNotEmpty()) {
                                        controller.createTag(cleanQuery)
                                        val next = selectedNames + cleanQuery
                                        controller.setSongTags(song.id, next)
                                        onDismiss()
                                    }
                                },
                            ) {
                                Icon(
                                    imageVector = if (existingMatch == null) Icons.Rounded.Add else Icons.Rounded.Check,
                                    contentDescription = if (existingMatch == null) strings.createTag else strings.useExistingTag,
                                )
                            }
                        },
                        modifier = Modifier.fillMaxWidth(),
                    )
                    if (existingMatch != null) {
                        TextButton(
                            onClick = {
                                selectedNames = selectedNames + existingMatch.name
                                newTagInput = ""
                            },
                            colors = namsTextButtonColors(),
                        ) {
                            Text(strings.existingTagSuggestion(existingMatch.name))
                        }
                    }
                    Spacer(Modifier.height(8.dp))
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.End,
                    ) {
                        TextButton(
                            onClick = onDismiss,
                            colors = namsTextButtonColors(),
                        ) { Text(strings.cancel) }
                        Spacer(Modifier.width(8.dp))
                        Button(
                            colors = namsButtonColors(),
                            onClick = {
                                controller.setSongTags(song.id, selectedNames)
                                onDismiss()
                            },
                        ) {
                            Text(strings.save)
                        }
                    }
                }
            }
        }
    }
}

/**
 * 1:1 port of `showBulkTagsSheet` from `lib/presentation/bulk_tags_sheet.dart`
 * with exact 3-state membership icons (`check_box`, `indeterminate_check_box`, `check_box_outline_blank`).
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun BulkTagsBottomSheet(
    songs: List<Song>,
    allTags: List<TagItem>,
    remove: Boolean,
    strings: NamsStrings,
    controller: MusicController,
    onApply: (Set<String>) -> Unit,
    onDismiss: () -> Unit,
    forceDarkOcean: Boolean = false,
) {
    var selectedTagNames by remember { mutableStateOf<Set<String>>(emptySet()) }
    var newTagInput by remember { mutableStateOf("") }

    val cleanQuery = newTagInput.trim().replace(Regex("\\s+"), " ")
    val existingMatch = allTags.firstOrNull { it.name.equals(cleanQuery, ignoreCase = true) }

    NamsModalBottomSheet(onDismissRequest = onDismiss) {
        MaybeDarkOcean(forceDarkOcean) {
            NamsSheetContainer {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .imePadding()
                        .navigationBarsPadding()
                        .padding(start = 20.dp, end = 20.dp, top = 6.dp, bottom = 20.dp),
                ) {
                    Text(
                        if (remove) strings.removeTags else strings.addTags,
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                    Spacer(Modifier.height(4.dp))
                    Text(
                        strings.selectedCount(songs.size),
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(Modifier.height(12.dp))
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(max = 260.dp)
                            .verticalScroll(rememberScrollState()),
                    ) {
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            allTags.forEach { tag ->
                                val presentCount = songs.count { s ->
                                    s.moodTags.any { it.equals(tag.name, ignoreCase = true) }
                                }
                                val membershipIcon = when {
                                    presentCount == songs.size && songs.isNotEmpty() -> Icons.Rounded.CheckBox
                                    presentCount == 0 -> Icons.Rounded.CheckBoxOutlineBlank
                                    else -> Icons.Rounded.IndeterminateCheckBox
                                }
                                val isSel = tag.name in selectedTagNames
                                NamsChoiceChip(
                                    selected = isSel,
                                    enabled = !(remove && presentCount == 0),
                                    leadingIcon = membershipIcon,
                                    label = tag.name,
                                    onClick = {
                                        selectedTagNames = if (isSel) selectedTagNames - tag.name else selectedTagNames + tag.name
                                    },
                                )
                            }
                        }
                    }
                    Spacer(Modifier.height(12.dp))
                    OutlinedTextField(
                        value = newTagInput,
                        onValueChange = { if (it.length <= 24) newTagInput = it },
                        singleLine = true,
                        label = { Text(strings.addNewTag) },
                        supportingText = { Text("${newTagInput.length}/24") },
                        shape = RoundedCornerShape(16.dp),
                        colors = namsTextFieldColors(),
                        trailingIcon = {
                            IconButton(
                                enabled = cleanQuery.isNotEmpty(),
                                onClick = {
                                    if (existingMatch != null) {
                                        selectedTagNames = selectedTagNames + existingMatch.name
                                        newTagInput = ""
                                    } else if (cleanQuery.isNotEmpty()) {
                                        controller.createTag(cleanQuery)
                                        selectedTagNames = selectedTagNames + cleanQuery
                                        newTagInput = ""
                                    }
                                },
                            ) {
                                Icon(
                                    imageVector = if (existingMatch == null) Icons.Rounded.Add else Icons.Rounded.Check,
                                    contentDescription = if (existingMatch == null) strings.createTag else strings.useExistingTag,
                                )
                            }
                        },
                        modifier = Modifier.fillMaxWidth(),
                    )
                    if (existingMatch != null) {
                        TextButton(
                            onClick = {
                                selectedTagNames = selectedTagNames + existingMatch.name
                                newTagInput = ""
                            },
                            colors = namsTextButtonColors(),
                        ) {
                            Text(strings.existingTagSuggestion(existingMatch.name))
                        }
                    }
                    Spacer(Modifier.height(8.dp))
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.End,
                    ) {
                        TextButton(
                            onClick = onDismiss,
                            colors = namsTextButtonColors(),
                        ) { Text(strings.cancel) }
                        Spacer(Modifier.width(8.dp))
                        Button(
                            enabled = selectedTagNames.isNotEmpty(),
                            colors = namsButtonColors(),
                            onClick = {
                                onApply(selectedTagNames)
                                onDismiss()
                            },
                        ) {
                            Text(strings.apply)
                        }
                    }
                }
            }
        }
    }
}

/**
 * 1:1 port of `showAddToPlaylistSheet` from `lib/presentation/queue_screen.dart`.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AddToPlaylistBottomSheet(
    song: Song,
    playlists: List<UserPlaylist>,
    strings: NamsStrings,
    controller: MusicController,
    onDismiss: () -> Unit,
    forceDarkOcean: Boolean = false,
) {
    NamsModalBottomSheet(onDismissRequest = onDismiss) {
        MaybeDarkOcean(forceDarkOcean) {
            NamsSheetContainer {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .navigationBarsPadding()
                        .padding(top = 4.dp, bottom = 20.dp),
                ) {
                    ListItem(
                        colors = ListItemDefaults.colors(
                            containerColor = Color.Transparent,
                            headlineColor = MaterialTheme.colorScheme.onSurface,
                            leadingIconColor = namsAccentTextColor(),
                        ),
                        leadingContent = { Icon(Icons.AutoMirrored.Rounded.PlaylistAdd, contentDescription = null) },
                        headlineContent = { Text(strings.createPlaylistNew, fontWeight = FontWeight.Medium) },
                        modifier = Modifier.clickable {
                            controller.createPlaylistAndAddSong(if (strings.isEn) "New playlist" else "Playlist mới", song)
                            onDismiss()
                        },
                    )
                    if (playlists.isEmpty()) {
                        ListItem(
                            colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                            headlineContent = { Text(strings.noPlaylists, color = MaterialTheme.colorScheme.onSurfaceVariant) },
                        )
                    } else {
                        playlists.forEach { pl ->
                            ListItem(
                                colors = ListItemDefaults.colors(
                                    containerColor = Color.Transparent,
                                    headlineColor = MaterialTheme.colorScheme.onSurface,
                                    leadingIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                ),
                                leadingContent = { Icon(Icons.AutoMirrored.Rounded.QueueMusic, contentDescription = null) },
                                headlineContent = { Text(pl.name) },
                                modifier = Modifier.clickable {
                                    controller.addSongsToPlaylist(pl.id, listOf(song.id))
                                    onDismiss()
                                },
                            )
                        }
                    }
                }
            }
        }
    }
}
