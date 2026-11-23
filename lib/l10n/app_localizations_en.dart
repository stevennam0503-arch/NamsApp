// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'NamsApp';

  @override
  String get searchHint => 'Search songs, artists, or albums';

  @override
  String get allSongs => 'All';

  @override
  String get favorites => 'Favorites';

  @override
  String get mostPlayed => 'Most played';

  @override
  String get moods => 'Mood';

  @override
  String get folders => 'Folders';

  @override
  String get queue => 'Queue';

  @override
  String get playlists => 'My playlists';

  @override
  String get manageTags => 'Manage tags';

  @override
  String get addTag => 'Add tag';

  @override
  String get renameTagTitle => 'Rename tag';

  @override
  String get deleteTagTitle => 'Delete tag?';

  @override
  String deleteTagConfirmation(String name, int count) {
    return 'Delete “$name” and remove it from $count songs?';
  }

  @override
  String tagSongCount(int count) {
    return 'Used on $count songs';
  }

  @override
  String get tagHasNoSongs => 'No songs have this tag yet.';

  @override
  String tagDeletedFromSongs(int count) {
    return 'Tag removed from $count songs.';
  }

  @override
  String tagsForSong(String title) {
    return 'Tags · $title';
  }

  @override
  String get addNewTag => 'Add a new tag';

  @override
  String get createTag => 'Create tag';

  @override
  String get useExistingTag => 'Use existing tag';

  @override
  String existingTagSuggestion(String name) {
    return 'This tag already exists: $name';
  }

  @override
  String get noTagsPrompt =>
      'There are no tags yet. Create a tag to start organizing songs by mood.';

  @override
  String get tagName => 'Tag name';

  @override
  String get tagNameEmpty => 'Enter a tag name.';

  @override
  String get tagNameTooLong => 'Tag names can contain at most 24 characters.';

  @override
  String get tagNameDuplicate => 'A tag with this name already exists.';

  @override
  String get tagNoLongerExists =>
      'This tag no longer exists. Refresh and try again.';

  @override
  String get moodShuffleDisabled =>
      'Mood shuffle was turned off because none of its selected tags remain.';

  @override
  String get repeatOff => 'Repeat off';

  @override
  String get repeatOnce => 'Repeat once';

  @override
  String get repeatForever => 'Repeat forever';

  @override
  String repeatModeChanged(String mode) {
    return 'Repeat: $mode';
  }

  @override
  String repeatSaveFailure(String error) {
    return 'Could not save repeat mode: $error';
  }

  @override
  String get setAsRingtone => 'Set as phone ringtone';

  @override
  String get setAsAlarm => 'Set as alarm sound';

  @override
  String get soundSetAsRingtone => 'Song set as the phone ringtone.';

  @override
  String get soundSetAsAlarm => 'Song set as the alarm sound.';

  @override
  String get writeSettingsPermissionRequired =>
      'Allow NamsApp to modify system settings, then try again.';

  @override
  String get storagePermissionRequiredForSound =>
      'Allow storage access to copy this song to system sounds.';

  @override
  String get songFileUnavailable => 'The song file is no longer available.';

  @override
  String systemSoundFailure(String error) {
    return 'Could not set the system sound: $error';
  }

  @override
  String get statistics => 'Statistics';

  @override
  String get settings => 'Settings';

  @override
  String get theme => 'Theme';

  @override
  String get system => 'System';

  @override
  String get light => 'Light';

  @override
  String get dark => 'Dark';

  @override
  String get language => 'Language';

  @override
  String get vietnamese => 'Vietnamese';

  @override
  String get english => 'English';

  @override
  String get minimumDuration => 'Minimum track length (seconds)';

  @override
  String get scanDirectories => 'Additional scan directories';

  @override
  String get excludedDirectories => 'Excluded directories';

  @override
  String get saveAndScan => 'Save and rescan';

  @override
  String get eightD => '8D effect';

  @override
  String rotationPeriod(int seconds) {
    return 'Orbit period: $seconds seconds';
  }

  @override
  String orbitRadius(String radius) {
    return 'Orbit radius: $radius';
  }

  @override
  String get crossfade => 'Crossfade';

  @override
  String get lyrics => 'Lyrics';

  @override
  String get sleepTimer => 'Sleep timer';

  @override
  String get nowPlaying => 'NOW PLAYING';

  @override
  String get createPlaylist => 'Create playlist';

  @override
  String get addSong => 'Add songs';

  @override
  String selectedCount(int count) {
    return '$count selected';
  }

  @override
  String get selectAll => 'Select all';

  @override
  String get deselectAll => 'Deselect all';

  @override
  String get removeSelected => 'Remove selected';

  @override
  String deleteSelectedFromPlaylist(int count) {
    return 'Remove $count selected songs from this playlist?';
  }

  @override
  String get untaggedOnly => 'Untagged';

  @override
  String get addTags => 'Add tags';

  @override
  String get removeTags => 'Remove tags';

  @override
  String bulkTagsApplied(int tagCount, int songCount) {
    return 'Added $tagCount tags to $songCount songs.';
  }

  @override
  String bulkTagsRemoved(int tagCount, int songCount) {
    return 'Removed $tagCount tags from $songCount songs.';
  }

  @override
  String get tagOnAllSelectedSongs => 'Tag is on every selected song';

  @override
  String get tagOnSomeSelectedSongs => 'Tag is on some selected songs';

  @override
  String get tagOnNoSelectedSongs => 'Tag is on no selected songs';

  @override
  String get apply => 'Apply';

  @override
  String get playNext => 'Play next';

  @override
  String get removeFromQueue => 'Remove from queue';

  @override
  String get save => 'Save';

  @override
  String get cancel => 'Cancel';

  @override
  String get unknownArtist => 'Unknown artist';

  @override
  String get unknownAlbum => 'Unknown album';

  @override
  String get scanDevice => 'Scan device for music';

  @override
  String get turnEightDOn => 'Enable 8D effect';

  @override
  String get turnEightDOff => 'Disable 8D effect';

  @override
  String get shuffleMode => 'Shuffle mode';

  @override
  String get browseAlbums => 'Browse by album';

  @override
  String get browseArtists => 'Browse by artist';

  @override
  String get browseFolders => 'Browse by folder';

  @override
  String get retry => 'Retry';

  @override
  String get clearSearch => 'Clear search';

  @override
  String todayMoods(String moods) {
    return 'Today: $moods';
  }

  @override
  String get playbackMode => 'Playback mode';

  @override
  String get inOrder => 'In order';

  @override
  String get inOrderDescription => 'Play the library in order.';

  @override
  String get uniformShuffle => 'Uniform shuffle';

  @override
  String get uniformShuffleDescription =>
      'Fisher–Yates shuffle; play every track once.';

  @override
  String get leastPlayedShuffle => 'Least played first';

  @override
  String get leastPlayedDescription =>
      'Tracks with fewer plays are prioritized.';

  @override
  String get byMood => 'By mood';

  @override
  String get playSelectedMood => 'Play selected moods';

  @override
  String get invalidSelection => 'Invalid selection';

  @override
  String get moodCheckIn => 'How are you feeling today?';

  @override
  String get moodCheckInHint => 'Choose moods to find matching songs.';

  @override
  String get showAllMoods => 'Show all moods';

  @override
  String get showSongs => 'Show songs';

  @override
  String get songOptions => 'Song options';

  @override
  String get addToPlaylist => 'Add to playlist';

  @override
  String get editMood => 'Set or edit moods';

  @override
  String get removeFavorite => 'Remove favorite';

  @override
  String get addFavorite => 'Add to favorites';

  @override
  String get unknown => 'Unknown';

  @override
  String songCount(int count) {
    return '$count songs';
  }

  @override
  String moodForSong(String title) {
    return 'Mood · $title';
  }

  @override
  String get rescanDevice => 'Rescan device';

  @override
  String get queuePlay => 'Play queue';

  @override
  String get queueEmpty => 'The queue is empty';

  @override
  String get createPlaylistNew => 'Create a new playlist';

  @override
  String get noPlaylists => 'No playlists yet';

  @override
  String get playlistEmptyPrompt => 'Create a playlist to save favorite songs.';

  @override
  String get rename => 'Rename';

  @override
  String get delete => 'Delete';

  @override
  String get playlistEmpty => 'This playlist has no songs';

  @override
  String get removeFromPlaylist => 'Remove from playlist';

  @override
  String get playlistName => 'Playlist name';

  @override
  String get statisticsTitle => 'Listening statistics';

  @override
  String playCountUpdateFailure(String error) {
    return 'Could not update play count: $error';
  }

  @override
  String songViews(int count) {
    return '$count views';
  }

  @override
  String get topSongs => 'Most played songs';

  @override
  String get noListeningData => 'No listening data yet';

  @override
  String get byDay => 'By day';

  @override
  String get noDailyData => 'No daily data yet';

  @override
  String playCountDuration(int plays, String duration) {
    return '$plays views · $duration';
  }

  @override
  String dailyListeningMood(String duration, String mood) {
    return '$duration listened · Mood: $mood';
  }

  @override
  String hoursMinutes(int hours, int minutes) {
    return '$hours hr $minutes min';
  }

  @override
  String get lyricsReadError => 'Could not read lyrics.';

  @override
  String get lyricsNotFound => 'Lyrics not found.';

  @override
  String get noSongSelected => 'No song selected';

  @override
  String get embeddedLyricsUnavailable => 'Could not read the lyrics file.';

  @override
  String get timer15Minutes => '15 minutes';

  @override
  String get timer30Minutes => '30 minutes';

  @override
  String get timer60Minutes => '60 minutes';

  @override
  String get atTrackEnd => 'At end of track';

  @override
  String get cancelTimer => 'Cancel timer';

  @override
  String get librarySection => 'Library';

  @override
  String get minimumDurationHelp =>
      '30 seconds by default; set to 0 to include any duration.';

  @override
  String get directoryLinesHelp =>
      'NamsApp scans audio on all accessible storage each time. Add optional folder paths here for audio not listed by Android.';

  @override
  String get excludedLinesHelp => 'Enter one path to exclude per line.';

  @override
  String get savedAndScanned => 'Settings saved and library scanned.';

  @override
  String get audioSection => 'Audio';

  @override
  String get off => 'Off';

  @override
  String seconds(int count) {
    return '$count seconds';
  }

  @override
  String get soloudFormats =>
      'SoLoud supports MP3, FLAC, OGG, and WAV. M4A is not enabled because the current decoder does not advertise support.';

  @override
  String get minimumDurationError =>
      'Minimum duration must be between 0 and 3600 seconds.';

  @override
  String get scanDirectoryRequired => 'Enter at least one scan directory.';

  @override
  String saveSettingsError(String error) {
    return 'Could not save settings: $error';
  }

  @override
  String get playlistCreatedDefault => 'New playlist';

  @override
  String playlistAddedCount(Object count) {
    return '$count songs';
  }

  @override
  String get emptyAllSongs => 'No offline songs yet.';

  @override
  String get emptyFavorites => 'No favorite songs yet.';

  @override
  String get emptyMostPlayed => 'No songs have been played yet.';

  @override
  String get emptyMoods =>
      'No matching songs. Add moods with the tag button beside songs in All.';

  @override
  String get emptyFolders => 'No songs found on this device.';

  @override
  String get emptyAlbums => 'No albums found.';

  @override
  String get emptyArtists => 'No artists found.';

  @override
  String get loadingLibrary => 'Loading library…';

  @override
  String get moodCheckInTitle => 'How are you feeling today?';

  @override
  String get spatialAudioDescription =>
      'SoLoud 3D audio: the sound source orbits around the listener.';

  @override
  String get unknownTitle => 'Unknown title';

  @override
  String get renamePlaylistTitle => 'Rename playlist';

  @override
  String cannotPlay(String title, String error) {
    return 'Could not play \"$title\": $error';
  }

  @override
  String sleepTimerFailure(String error) {
    return 'Could not complete the sleep timer: $error';
  }

  @override
  String audioFocusFailure(String error) {
    return 'Audio focus error: $error';
  }

  @override
  String get audioFocusDenied => 'Could not acquire audio focus.';

  @override
  String audioStartupFailure(String error) {
    return 'Could not start audio: $error';
  }

  @override
  String databaseOpenFailure(String error) {
    return 'Could not open the database: $error';
  }

  @override
  String playerStateSaveFailure(String error) {
    return 'Could not save playback state: $error';
  }

  @override
  String get outputProfile => 'Output profile';

  @override
  String get outputProfileAuto => 'Automatic';

  @override
  String get outputProfileHeadphones => 'Headphones';

  @override
  String get outputProfileCar => 'Car';

  @override
  String get outputProfileSpeaker => 'Speaker';

  @override
  String get carMode => 'Car mode';

  @override
  String get carSeatPosition => 'Seat position';

  @override
  String get carSeatCenter => 'Center';

  @override
  String get carSeatDriver => 'Driver';

  @override
  String get carSeatPassenger => 'Passenger';

  @override
  String get animatedBackground => 'Animated background';

  @override
  String get leastPlayedException => 'Exception';

  @override
  String get leastPlayedExceptionOn =>
      'This track is an exception: its weight does not change with play count.';

  @override
  String get leastPlayedExceptionOff =>
      'Mark as an exception to keep its weight independent of play count.';

  @override
  String leastPlayedChance(String percentage) {
    return '$percentage selection chance';
  }

  @override
  String eightDStatus(Object status) {
    return '8D · $status';
  }

  @override
  String get eightDTuning => '8D Orbit Tuning';

  @override
  String get orbitSpeed => 'Orbit cycle';

  @override
  String get spaceLabel => 'SPACE';

  @override
  String get spaceTuning => 'Live Space Tuning';

  @override
  String spacePresetStatus(Object preset) {
    return 'SPACE · $preset';
  }

  @override
  String get turnLiveSpaceOn => 'Enable Live Space';

  @override
  String get turnLiveSpaceOff => 'Disable Live Space';

  @override
  String get quickSpaceTuning => 'Quick Space Tuning';

  @override
  String get spaceOutputProfile => 'Output device';

  @override
  String get spacePattern => 'Spatial trajectory';

  @override
  String get spaceLivePreset => 'Performance room';

  @override
  String get spaceLiveSpeed => 'Speed & pitch';

  @override
  String get spaceLiveSlowedReverb => 'Slowed + Reverb';

  @override
  String get spaceLiveNightcore => 'Nightcore';

  @override
  String get spaceLiveSlowedShort => 'Slowed';

  @override
  String get spaceLiveSpeedReset => 'Reset to 1.00x';

  @override
  String get spaceWidth => 'Spatial width';

  @override
  String get spaceLiveWidth => 'Stage width';

  @override
  String get spaceLiveDepth => 'Room depth';

  @override
  String get spaceLiveUnderwaterDepth => 'Depth underwater';

  @override
  String get spaceWarmth => 'Warmth';

  @override
  String get spaceTwsSynergy => 'TWS · JBL Synergy';

  @override
  String get spaceLiveLabel => 'SPACE · Live';

  @override
  String get spaceLiveDescription =>
      'A fixed front-facing stage with room reverb, or an underwater-style muffled tone. It does not orbit or separate instruments from the mix.';

  @override
  String spaceProfileStatus(Object profile) {
    return 'SPACE · $profile';
  }

  @override
  String get spacePatternOrbit => 'Orbit';

  @override
  String get spacePatternDome => 'Dome';

  @override
  String get spacePatternFigureEight => 'Figure 8';

  @override
  String get spacePatternSway => 'Sway';

  @override
  String get spacePatternStudioStage => 'Studio stage';

  @override
  String get spaceLiveSmallClub => 'Small club';

  @override
  String get spaceLiveHall => 'Live hall';

  @override
  String get spaceLiveOpenStage => 'Open stage';

  @override
  String get spaceLiveUnderwater => 'Underwater';

  @override
  String get quickSpaceSaveFailed => 'Could not save space tuning.';

  @override
  String get songSpatialPresetSaveTooltip => 'Open NamsIdea to tune this song';

  @override
  String get songSpatialPresetSavedTooltip =>
      'Edit this song\'s NamsIdea settings';

  @override
  String songSpatialPresetSaved(Object song) {
    return 'Saved spatial preset for $song.';
  }

  @override
  String songSpatialPresetCleared(Object song) {
    return 'Removed spatial preset for $song.';
  }

  @override
  String get songSpatialPresetClearTitle =>
      'Remove this song\'s spatial preset?';

  @override
  String songSpatialPresetClearConfirmation(Object song) {
    return '“$song” will use the app\'s default spatial settings.';
  }

  @override
  String get songSpatialPresetRemoveAction => 'Remove';

  @override
  String songSpatialPresetSaveFailure(Object error) {
    return 'Could not save the song\'s spatial preset: $error';
  }

  @override
  String get leastPlayedMoodShuffle => 'Least played by tag';

  @override
  String get leastPlayedMoodDescription =>
      'Play only tagged songs that are within the view threshold.';

  @override
  String get blockedLeastPlayedTitle => 'Songs over the play threshold';

  @override
  String get lowestLeastPlayedTitle => 'Least-played songs';

  @override
  String get leastPlayedExceptionsTitle => 'Play-count exceptions';

  @override
  String get disableSelectedExceptions => 'Disable selected exceptions';

  @override
  String exceptionsDisabled(int count) {
    return 'Disabled exceptions for $count songs.';
  }

  @override
  String leastPlayedExceptionUpdateFailure(String error) {
    return 'Could not update the exception: $error';
  }

  @override
  String leastPlayedViewBounds(int minViews, int maxViews, int threshold) {
    return 'Play counts: $minViews–$maxViews; threshold: $threshold.';
  }

  @override
  String get noBlockedLeastPlayedSongs =>
      'No songs are over the play threshold.';

  @override
  String get noLeastPlayedExceptions => 'No songs are marked as exceptions.';

  @override
  String get noLowestLeastPlayedSongs =>
      'There are no songs in the least-played group.';

  @override
  String get noPlayCountChanges => 'No songs were changed.';

  @override
  String get noSongMeetsCondition => 'No songs meet the condition.';

  @override
  String get releaseLeastPlayedSong => 'Release song';

  @override
  String get releaseSelectedLeastPlayedSongs => 'Release selected songs';

  @override
  String releasedLeastPlayedSongs(int count) {
    return 'Released $count songs.';
  }

  @override
  String get rescueLeastPlayedSong => 'Rescue song';

  @override
  String get rescueSelectedLeastPlayedSongs => 'Rescue selected songs';

  @override
  String rescuedLeastPlayedSongs(int count) {
    return 'Rescued $count songs.';
  }

  @override
  String get selectSongs => 'Select songs';

  @override
  String get spaceLivePitchDistort => 'Pitch changes';

  @override
  String get spaceLivePitchHint => 'Pitch changes with playback speed.';

  @override
  String get spaceLivePitchNeutralHint => 'Pitch is neutral at 1× speed.';

  @override
  String get spaceLivePitchPreserve => 'Preserve pitch';

  @override
  String get spaceLiveTone => 'Tone';

  @override
  String get spaceToneAcoustic => 'Acoustic';

  @override
  String get spaceToneBalanced => 'Balanced';

  @override
  String get spaceToneBassBoost => 'Bass boost';

  @override
  String get namsIdea => 'NamsIdea';

  @override
  String get namsIdeaTimeline => 'Segment timeline';

  @override
  String get namsIdeaAddSegment => 'Add segment at current position';

  @override
  String get namsIdeaApplyWholeSong => 'Apply to whole song';

  @override
  String get namsIdeaSegmentSettings => 'Segment settings';

  @override
  String get namsIdeaWholeSong => 'Whole-song settings';

  @override
  String get namsIdeaFrom => 'From';

  @override
  String get namsIdeaTo => 'To';

  @override
  String get namsIdeaSetStart => 'Set start here';

  @override
  String get namsIdeaSetEnd => 'Set end here';

  @override
  String get namsIdeaEndOfSong => 'End of song';

  @override
  String get namsIdeaDeleteSegment => 'Delete segment';

  @override
  String get namsIdeaPitch => 'Pitch';

  @override
  String get namsIdeaPreview => 'Preview';

  @override
  String get namsIdeaOriginalPitch => 'Original';

  @override
  String get namsIdeaResetPitch => 'Reset to 0 st';

  @override
  String get namsIdeaSpeed => 'Playback speed';

  @override
  String get namsIdeaResetSpeed => 'Reset to 1.00x';

  @override
  String get namsIdeaSpatialMode => 'Spatial mode';

  @override
  String get namsIdeaRoom => 'Room';

  @override
  String get namsIdeaPreviewFailure =>
      'Could not preview these audio settings.';

  @override
  String get play => 'Play';

  @override
  String get pause => 'Pause';

  @override
  String get undo => 'Undo';

  @override
  String leastPlayedMaxGapTitle(int gap) {
    return 'Least-played eligible gap (min + $gap)';
  }

  @override
  String leastPlayedMaxGapHelp(int gap) {
    return 'Songs with plays <= lowest + $gap stay eligible in Least Played shuffle (default: 4).';
  }

  @override
  String get leastPlayedImbalanceTitle => 'Play-count imbalance detected';

  @override
  String leastPlayedImbalanceMessage(
      String title, int blockedCount, int threshold) {
    return 'Only \"$title\" is still eligible ($blockedCount other songs exceed the $threshold-play threshold). Rescue this song to restore balance?';
  }

  @override
  String get leastPlayedImbalanceRescueAction => 'Rescue song';

  @override
  String get leastPlayedImbalanceLaterAction => 'Later';

  @override
  String tagEffectiveViews(int effective, int total) {
    return '$effective in tag ($total total)';
  }
}
