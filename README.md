# NamsApp

NamsApp is an offline Android music player built with Flutter. Its code keeps
the existing `domain`, `data`, and `presentation` layers, with SQLite for the
library and settings, `audio_service` for background controls, and SoLoud for
playback.

## Requirements and run

- Flutter stable with Dart 3.3 or newer
- Android Studio and an Android SDK for the installed Flutter version
- Android device or emulator (audio library scanning requires Android storage
  permission)

```powershell
flutter pub get
flutter run
```

Each scan queries Android MediaStore across all accessible external storage
volumes, so audio in folders such as `Nhac_YT2` is included without adding each
folder manually. Optional extra paths can be set in Settings for audio that
Android has not indexed. Scanning filters tracks shorter than the configured
minimum (30 seconds by default), skips excluded folders, parses metadata off
the UI isolate, and incrementally re-indexes files when their modification
time or size changes.

## Features

- SQLite library with favorites, play counts, editable mood tags, user playlists,
  listening statistics, versioned migrations, and persisted player state.
- Play counts increase as soon as a track starts in any playback mode, are shown
  beside tracks, and power a ranked Top 20 list in the Most played tab.
- One-tap library rescans across all Android-indexed external storage volumes,
  with optional extra folders and configurable exclusions.
- Create, rename, and delete tags; assign them from the library or while a song
  is playing. Mood filters, search, and mood shuffle use the same tag library.
- Manage tags in bulk from Tag Management: select songs, then add or remove
  multiple tags in one operation. Album artwork is also shared with Android
  media notifications and the lock screen when embedded in a track.
- Tap a tag in Tag Management to see its songs and each song's play count, with
  quick access to edit that song's tags.
- Select multiple songs or all visible songs to add/remove playlist entries and
  attach or remove mood tags in bulk. The Untagged filter helps find songs that
  have not been categorized yet.
- Queue management (reorder, remove, play next), search by title/artist/album/tag,
  and browsing by album, artist, or folder.
- Repeat off/once/forever playback with gapless per-voice looping, and set a
  library track as the Android phone ringtone or alarm sound from song menus.
  Android may ask for permission to modify system settings before applying it.
- Background playback and lock-screen/media-button controls; interruptions
  pause/resume playback and unplugging headphones pauses playback.
- MP3, FLAC, OGG, and WAV playback with SoLoud `LoadMode.disk`. M4A is not
  indexed because the current SoLoud decoder setup does not advertise support.
- Fisher–Yates, weighted least-played, and mood-filtered shuffle.
- 8D spatial playback rotates the audio source around a stationary listener;
  speed and orbit radius are configurable. Optional crossfade is available.
- Sleep timers for 15/30/60 minutes or end of track; timed shutdown fades volume
  over the final 10 seconds.
- Synchronized `.lrc` lyrics with tap-to-seek; embedded ID3 USLT/SYLT lyrics
  are used when no sidecar file is present.
- Light/dark/system themes, album-art-derived dynamic color, Vietnamese and
  English localization, scan settings, and daily listening statistics.
- Embedded artwork thumbnails are resized off the UI isolate and kept in a
  bounded 4 MiB least-recently-used memory cache.
- Branded adaptive Android launcher icon and native launch splash screen.
- Animated ocean-wave backdrops are visible on Home and Now Playing; the native
  splash and launcher background use the matching ocean palette.

## Quality checks

Run the same checks used by GitHub Actions:

```powershell
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug
flutter build apk --release
```

## Release signing

Release builds enable R8 code shrinking and resource shrinking. A release APK
can be built unsigned for local validation. To sign it, set these environment
variables before running `flutter build apk --release`:

- `ANDROID_KEYSTORE_PATH`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

Never commit a keystore or its passwords. The optional GitHub Actions release
job reads its signing material from repository secrets and runs only for
version tags (`v*`). Configure the repository secrets
`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and
`ANDROID_KEY_PASSWORD` before pushing a release tag.
