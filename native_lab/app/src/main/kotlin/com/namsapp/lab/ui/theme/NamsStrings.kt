package com.namsapp.lab.ui.theme

import com.example.eight_d_pulse_player.SpatialCarSeat
import com.example.eight_d_pulse_player.SpatialLiveRoomPreset
import com.example.eight_d_pulse_player.SpatialLiveTonePreset
import com.example.eight_d_pulse_player.SpatialOutputProfile
import com.example.eight_d_pulse_player.SpatialPatternKind
import com.namsapp.lab.domain.RepeatMode
import java.util.Locale

/**
 * Exact 1:1 VI/EN bilingual strings matching `nam.apk` (`lib/l10n/app_vi.arb` & `app_en.arb`),
 * reacting live to `AppSettings.languageCode` (`"system"`, `"vi"`, `"en"`).
 */
data class NamsStrings(val isEn: Boolean) {
    val appTitle get() = "NamsApp"
    val allSongs get() = if (isEn) "All" else "Tất cả"
    val mostPlayed get() = if (isEn) "Most played" else "Nghe nhiều"
    val moods get() = if (isEn) "Moods" else "Mood"
    val folders get() = if (isEn) "Folders" else "Thư mục"
    val browseArtists get() = if (isEn) "Browse by artist" else "Duyệt theo nghệ sĩ"
    val browseFolders get() = if (isEn) "Browse by folder" else "Duyệt theo thư mục"
    val nowPlaying get() = if (isEn) "NOW PLAYING" else "ĐANG PHÁT"
    val untaggedOnly get() = if (isEn) "Untagged" else "Chưa gắn tag"
    val searchHint get() = if (isEn) "Search songs or artists" else "Tìm bài hát hoặc nghệ sĩ"
    val clearSearch get() = if (isEn) "Clear search" else "Xóa tìm kiếm"
    val scanDevice get() = if (isEn) "Scan device" else "Quét nhạc trên thiết bị"
    val rescanDevice get() = if (isEn) "Rescan device" else "Quét lại thiết bị"
    val queue get() = if (isEn) "Queue" else "Hàng đợi"
    val queuePlay get() = if (isEn) "Play queue" else "Phát hàng đợi"
    val queueEmpty get() = if (isEn) "Queue is empty" else "Hàng đợi đang trống"
    val removeFromQueue get() = if (isEn) "Remove from queue" else "Xóa khỏi hàng đợi"
    val playlists get() = if (isEn) "My playlists" else "Playlist của tôi"
    val createPlaylist get() = if (isEn) "Create playlist" else "Tạo playlist"
    val createPlaylistNew get() = if (isEn) "Create new playlist" else "Tạo playlist mới"
    val renamePlaylistTitle get() = if (isEn) "Rename playlist" else "Đổi tên playlist"
    val playlistName get() = if (isEn) "Playlist name" else "Tên playlist"
    val playlistEmpty get() = if (isEn) "Playlist has no songs" else "Playlist chưa có bài hát"
    val playlistEmptyPrompt get() = if (isEn) "Create a playlist to save your favorite songs." else "Tạo playlist để lưu các bài yêu thích."
    val noPlaylists get() = if (isEn) "No playlists yet" else "Chưa có playlist nào"
    val addSong get() = if (isEn) "Add songs" else "Thêm bài hát"
    val addToPlaylist get() = if (isEn) "Add to playlist" else "Thêm vào playlist"
    val removeFromPlaylist get() = if (isEn) "Remove from playlist" else "Xóa khỏi playlist"
    val manageTags get() = if (isEn) "Manage tags" else "Quản lý tag"
    val addTag get() = if (isEn) "Add tag" else "Thêm tag"
    val addTags get() = if (isEn) "Add tags" else "Gắn tag"
    val removeTags get() = if (isEn) "Remove tags" else "Gỡ tag"
    val renameTagTitle get() = if (isEn) "Rename tag" else "Đổi tên tag"
    val deleteTagTitle get() = if (isEn) "Delete tag?" else "Xóa tag?"
    val tagName get() = if (isEn) "Tag name" else "Tên tag"
    val addNewTag get() = if (isEn) "Add new tag" else "Thêm tag mới"
    val createTag get() = if (isEn) "Create tag" else "Tạo tag"
    val useExistingTag get() = if (isEn) "Use existing tag" else "Dùng tag đã có"
    val noTagsPrompt get() = if (isEn) "No tags yet. Create a tag to organize songs by mood." else "Chưa có tag. Hãy tạo tag để bắt đầu phân loại bài hát theo mood."
    val tagHasNoSongs get() = if (isEn) "No songs have this tag yet." else "Chưa có bài hát nào được gắn tag này."
    val editMood get() = if (isEn) "Edit mood tags" else "Gắn hoặc sửa mood"
    val statistics get() = if (isEn) "Statistics" else "Thống kê"
    val statisticsTitle get() = if (isEn) "Listening statistics" else "Thống kê nghe nhạc"
    val topSongs get() = if (isEn) "Most played songs" else "Bài hát nghe nhiều"
    val noListeningData get() = if (isEn) "No listening data yet" else "Chưa có dữ liệu nghe nhạc"
    val byDay get() = if (isEn) "By day" else "Theo ngày"
    val noDailyData get() = if (isEn) "No daily data yet" else "Chưa có dữ liệu theo ngày"
    val settings get() = if (isEn) "Settings" else "Cài đặt"
    val lyrics get() = if (isEn) "Lyrics" else "Lời bài hát"
    val lyricsNotFound get() = if (isEn) "Lyrics not found." else "Không tìm thấy lời bài hát."
    val sleepTimer get() = if (isEn) "Sleep timer" else "Hẹn giờ tắt"
    val timer15Minutes get() = if (isEn) "15 minutes" else "15 phút"
    val timer30Minutes get() = if (isEn) "30 minutes" else "30 phút"
    val timer60Minutes get() = if (isEn) "60 minutes" else "60 phút"
    val atTrackEnd get() = if (isEn) "At end of track" else "Khi kết thúc bài hát"
    val cancelTimer get() = if (isEn) "Cancel timer" else "Hủy hẹn giờ"
    val exception get() = if (isEn) "Exception" else "Ngoại lệ"
    val playNext get() = if (isEn) "Play next" else "Phát tiếp theo"
    val save get() = if (isEn) "Save" else "Lưu"
    val apply get() = if (isEn) "Apply" else "Áp dụng"
    val cancel get() = if (isEn) "Cancel" else "Hủy"
    val delete get() = if (isEn) "Delete" else "Xóa"
    val rename get() = if (isEn) "Rename" else "Đổi tên"
    val close get() = if (isEn) "Close" else "Đóng"
    val retry get() = if (isEn) "Retry" else "Thử lại"
    val undo get() = if (isEn) "Undo" else "Hoàn tác"
    val selectAll get() = if (isEn) "Select all" else "Chọn tất cả"
    val deselectAll get() = if (isEn) "Deselect all" else "Bỏ chọn tất cả"
    val removeSelected get() = if (isEn) "Remove selected" else "Xóa mục đã chọn"
    val selectSongs get() = if (isEn) "Select songs" else "Chọn bài hát"
    val play get() = if (isEn) "Play" else "Phát"
    val pause get() = if (isEn) "Pause" else "Tạm dừng"
    val off get() = if (isEn) "Off" else "Tắt"
    val unknown get() = if (isEn) "Unknown" else "Không rõ"
    val noSongSelected get() = if (isEn) "No song selected" else "Chưa chọn bài hát"
    val loadingLibrary get() = if (isEn) "Loading library…" else "Đang tải thư viện…"

    // Mood & Shuffle
    val playbackMode get() = if (isEn) "Playback mode" else "Chế độ phát"
    val shuffleMode get() = if (isEn) "Shuffle mode" else "Chế độ phát ngẫu nhiên"
    val inOrder get() = if (isEn) "In order" else "Theo danh sách"
    val inOrderDescription get() = if (isEn) "Play sequentially from the library." else "Phát tuần tự từ thư viện."
    val uniformShuffle get() = if (isEn) "Uniform shuffle" else "Ngẫu nhiên đồng đều"
    val uniformShuffleDescription get() = if (isEn) "Fisher–Yates shuffle, plays every track once." else "Xáo trộn Fisher–Yates, phát hết lượt."
    val leastPlayedShuffle get() = if (isEn) "Least played" else "Ưu tiên bài ít nghe"
    val leastPlayedDescription get() = if (isEn) "Songs with lower play counts are prioritized." else "Bài có play_count thấp được ưu tiên."
    val leastPlayedMoodShuffle get() = if (isEn) "Least played by tag" else "Ưu tiên bài ít nghe theo tag"
    val leastPlayedMoodDescription get() = if (isEn) "Only plays songs with selected tags within the view threshold." else "Chỉ phát bài có tag đã chọn và chưa vượt ngưỡng lượt nghe."
    val byMood get() = if (isEn) "By mood" else "Theo tâm trạng"
    val playSelectedMood get() = if (isEn) "Play songs with selected mood tags." else "Phát theo mood đã chọn."
    val moodCheckInTitle get() = if (isEn) "How are you feeling today?" else "Hôm nay bạn thấy thế nào?"
    val moodCheckInHint get() = if (isEn) "Choose moods to find matching songs." else "Chọn mood để tìm những bài hát phù hợp."
    val showAllMoods get() = if (isEn) "Show all moods" else "Xem tất cả mood"
    val showSongs get() = if (isEn) "Show songs" else "Xem bài hát"

    // Least-Played Screens
    val leastPlayedExceptionsTitle get() = if (isEn) "Least-played exceptions" else "Ngoại lệ lượt nghe"
    val blockedLeastPlayedTitle get() = if (isEn) "Over-threshold songs" else "Bài vượt ngưỡng lượt nghe"
    val lowestLeastPlayedTitle get() = if (isEn) "Lowest-played songs" else "Bài ít nghe nhất"
    val noLeastPlayedExceptions get() = if (isEn) "No songs are marked as exceptions yet." else "Chưa có bài nào được đánh dấu ngoại lệ."
    val noBlockedLeastPlayedSongs get() = if (isEn) "No songs exceed the view threshold." else "Không có bài nào vượt ngưỡng lượt nghe."
    val noLowestLeastPlayedSongs get() = if (isEn) "No songs in the lowest-played group." else "Không có bài nào trong nhóm ít nghe nhất."
    val disableSelectedExceptions get() = if (isEn) "Disable selected exceptions" else "Tắt ngoại lệ đã chọn"
    val releaseLeastPlayedSong get() = if (isEn) "Unlock song" else "Mở khóa bài hát"
    val releaseSelectedLeastPlayedSongs get() = if (isEn) "Unlock selected" else "Mở khóa bài đã chọn"
    val rescueLeastPlayedSong get() = if (isEn) "Rescue song" else "Cứu bài hát"
    val rescueSelectedLeastPlayedSongs get() = if (isEn) "Rescue selected" else "Cứu bài đã chọn"
    val leastPlayedImbalanceTitle get() = if (isEn) "Play count imbalance" else "Mất cân bằng lượt nghe"
    val leastPlayedImbalanceRescueAction get() = if (isEn) "Rescue this song" else "Cứu bài này"
    val leastPlayedImbalanceLaterAction get() = if (isEn) "Later" else "Để sau"

    // 3-Tier Bioluminescent Exception Sanctuary
    val exceptionTierScreenTitle get() = if (isEn) "EXCEPTION TIERS" else "TẦNG NGOẠI LỆ"
    val bioluminescentShoreHint get() = if (isEn) {
        "Touch or sweep the shore to stir bioluminescent plankton"
    } else {
        "Chạm hoặc vuốt bờ biển để khuấy tảo phát quang"
    }
    val exceptionTierNoneLabel get() = if (isEn) "Regular song (Off)" else "Bài thường (Tắt ngoại lệ)"
    val exceptionTier1Title get() = if (isEn) "Tier 1 · Min + 1 Exception" else "Tầng 1 · Ngoại lệ min + 1"
    val exceptionTier1Badge get() = if (isEn) "GENTLE · LOWEST" else "THẤP NHẤT · DỊU NHẸ"
    val exceptionTier1Desc get() = if (isEn) {
        "Never blocked. Above min views, matches a min + 1 track (0.5 × lowestRatio) so least-played tracks always lead with zero streaks."
    } else {
        "Không bao giờ bị chặn. Khi vượt đáy, giữ tỷ lệ ngang bài min + 1 (0.5 × lowestRatio) — nhường bài ít nghe, tuyệt đối không lặp chuỗi."
    }
    val exceptionTier2Title get() = if (isEn) "Tier 2 · Regular Average" else "Tầng 2 · Ngoại lệ Trung bình"
    val exceptionTier2Badge get() = if (isEn) "BALANCED · FAIR SHARE" else "CÂN BẰNG · TỶ LỆ THẬT"
    val exceptionTier2Desc get() = if (isEn) {
        "Never blocked. Above min views, receives the mean weight of eligible regular tracks — invariant fair share with zero end-of-cycle spike."
    } else {
        "Không bao giờ bị chặn. Khi vượt đáy, nhận trọng số bằng trung bình bài thường hợp lệ — giữ đúng tỷ lệ tự nhiên, không dốc ngược cuối vòng."
    }
    val exceptionTier3Title get() = if (isEn) "Tier 3 · Peak Min Views" else "Tầng 3 · Ngoại lệ ngang min views"
    val exceptionTier3Badge get() = if (isEn) "MAX PRIORITY · LEGACY" else "ƯU TIÊN TỐI ĐA · GỐC"
    val exceptionTier3Desc get() = if (isEn) {
        "Never blocked. Always keeps weight 1.0 equal to the lowest-played tracks (original exception priority)."
    } else {
        "Không bao giờ bị chặn. Luôn giữ trọng số 1.0 ngang bằng nhóm bài ít lượt nghe nhất hiện tại (cơ chế ngoại lệ gốc)."
    }
    val disableExceptionAction get() = if (isEn) "Disable exception (return to regular)" else "Tắt ngoại lệ · Trở về bài thường"
    val exceptionSongsInLibrary get() = if (isEn) "ALL EXCEPTION SONGS" else "CÁC BÀI NGOẠI LỆ TRONG KHO"
    fun exceptionTierShort(tier: com.namsapp.lab.domain.LeastPlayedExceptionTier): String = when (tier) {
        com.namsapp.lab.domain.LeastPlayedExceptionTier.NONE -> if (isEn) "Off" else "Tắt"
        com.namsapp.lab.domain.LeastPlayedExceptionTier.MIN_PLUS_ONE -> if (isEn) "T1 · min+1" else "T1 · min+1"
        com.namsapp.lab.domain.LeastPlayedExceptionTier.REGULAR_AVERAGE -> if (isEn) "T2 · Avg" else "T2 · Trung bình"
        com.namsapp.lab.domain.LeastPlayedExceptionTier.MIN_VIEWS -> if (isEn) "T3 · min" else "T3 · min views"
    }
    fun exceptionChipLabel(tier: com.namsapp.lab.domain.LeastPlayedExceptionTier): String = when (tier) {
        com.namsapp.lab.domain.LeastPlayedExceptionTier.NONE -> exception
        com.namsapp.lab.domain.LeastPlayedExceptionTier.MIN_PLUS_ONE -> "$exception · T1"
        com.namsapp.lab.domain.LeastPlayedExceptionTier.REGULAR_AVERAGE -> "$exception · T2"
        com.namsapp.lab.domain.LeastPlayedExceptionTier.MIN_VIEWS -> "$exception · T3"
    }

    // 8D / Space / NamsIdea
    val eightD get() = if (isEn) "8D Audio" else "Hiệu ứng 8D"
    val eightDShort get() = if (isEn) "8D" else "Hiệu ứng 8D"
    val eightDTuning get() = if (isEn) "8D Orbit Tuning" else "Tinh chỉnh xoay 8D"
    val spaceLabel get() = "SPACE"
    val spaceTuning get() = if (isEn) "SPACE Stage Tuning" else "Tinh chỉnh sân khấu SPACE"
    val spaceOutputProfile get() = if (isEn) "Output device" else "Thiết bị đầu ra"
    val spacePattern get() = if (isEn) "Spatial trajectory" else "Quỹ đạo không gian"
    val spaceLivePreset get() = if (isEn) "Performance space" else "Không gian biểu diễn"
    val spaceLiveTone get() = if (isEn) "Tone color" else "Màu âm"
    val spaceLiveWidth get() = if (isEn) "Stage width" else "Độ rộng sân khấu"
    val spaceLiveDepth get() = if (isEn) "Room depth" else "Chiều sâu phòng"
    val spaceLiveUnderwaterDepth get() = if (isEn) "Underwater depth" else "Độ sâu dưới nước"
    val spaceLiveSpeed get() = if (isEn) "Speed & pitch" else "Tốc độ & cao độ"
    val spaceLiveSpeedReset get() = if (isEn) "Reset 1.00x" else "Đặt lại 1.00x"
    val spaceLivePitchDistort get() = if (isEn) "Shift pitch" else "Thay đổi cao độ"
    val spaceLivePitchPreserve get() = if (isEn) "Preserve pitch" else "Giữ cao độ"
    val spaceLivePitchHint get() = if (isEn) "Pitch changes with playback speed." else "Cao độ thay đổi theo tốc độ phát."
    val spaceLivePitchNeutralHint get() = if (isEn) "Pitch stays normal at 1× speed." else "Cao độ ở mức bình thường tại tốc độ 1×."
    val orbitSpeed get() = if (isEn) "Orbit period" else "Chu kỳ xoay"
    val spaceWidth get() = if (isEn) "Spatial width" else "Độ rộng không gian"
    val spaceWarmth get() = if (isEn) "Warmth" else "Độ ấm"
    val carSeatPosition get() = if (isEn) "Seat position" else "Vị trí ngồi"
    val namsIdea get() = "NamsIdea"
    val namsIdeaTimeline get() = if (isEn) "Segment timeline" else "Timeline phân đoạn"
    val namsIdeaAddSegment get() = if (isEn) "Add segment at playhead" else "Thêm khúc tại vị trí đang phát"
    val namsIdeaApplyWholeSong get() = if (isEn) "Apply to whole song" else "Áp dụng cho cả bài"
    val namsIdeaSegmentSettings get() = if (isEn) "Segment settings" else "Cấu hình phân đoạn"
    val namsIdeaWholeSong get() = if (isEn) "Whole song settings" else "Cấu hình cả bài"
    val namsIdeaFrom get() = if (isEn) "From" else "Từ"
    val namsIdeaTo get() = if (isEn) "To" else "Đến"
    val namsIdeaSetStart get() = if (isEn) "Set start" else "Lấy mốc bắt đầu"
    val namsIdeaSetEnd get() = if (isEn) "Set end" else "Lấy mốc kết thúc"
    val namsIdeaEndOfSong get() = if (isEn) "End of song" else "Hết bài"
    val namsIdeaDeleteSegment get() = if (isEn) "Delete segment" else "Xóa phân đoạn"
    val namsIdeaPitch get() = if (isEn) "Pitch" else "Cao độ"
    val namsIdeaOriginalPitch get() = if (isEn) "Original" else "Gốc"
    val namsIdeaSpeed get() = if (isEn) "Playback speed" else "Tốc độ phát"
    val namsIdeaSpatialMode get() = if (isEn) "Spatial mode" else "Chế độ không gian"
    val namsIdeaRoom get() = if (isEn) "Room" else "Phòng"
    val clearPresetTitle get() = if (isEn) "Remove custom spatial preset?" else "Xóa cấu hình không gian riêng?"

    // Settings
    val theme get() = if (isEn) "Theme" else "Chủ đề"
    val language get() = if (isEn) "Language" else "Ngôn ngữ"
    val system get() = if (isEn) "System" else "Theo hệ thống"
    val dark get() = if (isEn) "Dark" else "Tối"
    val light get() = if (isEn) "Light" else "Sáng"
    val vietnamese get() = "Tiếng Việt"
    val english get() = "English"
    val librarySection get() = if (isEn) "Library" else "Thư viện"
    val audioSection get() = if (isEn) "Audio" else "Âm thanh"
    val animatedBg get() = if (isEn) "Animated background" else "Hiệu ứng nền động"
    val carMode get() = if (isEn) "Car mode" else "Chế độ xe"
    val outputProfile get() = if (isEn) "Output profile" else "Hồ sơ đầu ra"
    val crossfade get() = "Crossfade"
    val saveAndScan get() = if (isEn) "Save and rescan" else "Lưu và quét lại"
    val scanDirs get() = if (isEn) "Additional scan folders" else "Thư mục quét bổ sung"
    val scanDirsHelp get() = if (isEn) "Scans all Android audio storage; add custom folder lines if needed." else "Mỗi lần quét, NamsApp tìm nhạc trên toàn bộ bộ nhớ được Android cho phép. Có thể thêm đường dẫn thư mục bổ sung."
    val excludeDirs get() = if (isEn) "Excluded folders" else "Thư mục loại trừ"
    val excludeDirsHelp get() = if (isEn) "One folder path per line to skip." else "Mỗi dòng là một đường dẫn cần bỏ qua."
    val minDuration get() = if (isEn) "Minimum duration (seconds)" else "Độ dài tối thiểu (giây)"
    val minDurationHelp get() = if (isEn) "Default 30s; set 0 to include all lengths." else "Mặc định 30 giây; đặt 0 để nhận mọi độ dài."
    val setRingtone get() = if (isEn) "Set as phone ringtone" else "Đặt làm nhạc chuông điện thoại"
    val setAlarm get() = if (isEn) "Set as alarm sound" else "Đặt làm âm báo thức"
    val writeSettingsPrompt get() = if (isEn) "Please allow Modify System Settings and try again." else "Vui lòng bật quyền Sửa cài đặt hệ thống rồi thử lại."
    val ringtoneFailed get() = if (isEn) "Could not set system sound." else "Không đặt được âm hệ thống."

    // Empty states & localized notices / errors
    val emptyAllSongs get() = if (isEn) "No songs found yet. Tap scan to load audio from your device." else "Chưa có bài hát nào. Hãy quét nhạc trên thiết bị."
    val emptyMostPlayed get() = if (isEn) "No listening history yet. Play a song to populate Most Played." else "Chưa có bài nghe nhiều. Hãy nghe vài bài để thống kê."
    val emptyMoods get() = if (isEn) "No songs match the selected mood tags." else "Không có bài hát nào khớp mood đang chọn."
    val emptyFolders get() = if (isEn) "No music folders found." else "Không tìm thấy thư mục nhạc nào."
    val emptyArtists get() = if (isEn) "No artists found." else "Không tìm thấy nghệ sĩ nào."
    val noAudioPermissionError get() = if (isEn) "Audio storage permission has not been granted." else "Chưa có quyền đọc nhạc trên thiết bị."
    val noLeastPlayedCandidate get() = if (isEn) "No eligible songs left for Least-Played shuffle." else "Không còn bài phù hợp điều kiện Nghe ít nhất."
    val moodDisabledAfterTagDelete get() = if (isEn) "Mood shuffle turned off because the tag was deleted." else "Đã tắt phát theo mood do tag đã bị xóa."
    val addedToPlaylist get() = if (isEn) "Added to playlist" else "Đã thêm vào playlist"
    val presetRemoved get() = if (isEn) "Removed custom spatial preset" else "Đã xóa preset riêng"
    val presetSaved get() = if (isEn) "Saved NamsIdea preset" else "Đã lưu preset NamsIdea"
    val dbExportOk get() = if (isEn) "Exported database backup (.db)" else "Đã xuất file backup database (.db)"
    val dbExportFail get() = if (isEn) "Failed to export database" else "Xuất database thất bại"
    val dbImportOk get() = if (isEn) "Database imported successfully!" else "Đã nhập dữ liệu từ file .db thành công!"
    val dbImportFail get() = if (isEn) "Invalid or corrupted .db file" else "File .db không hợp lệ hoặc bị lỗi"
    val audioFocusDeniedError get() = if (isEn) "Another app is currently holding audio focus." else "Ứng dụng khác đang chiếm quyền phát âm thanh."
    val startStallError get() = if (isEn) "Playback stalled while starting this track." else "Không thể bắt đầu phát bài hát này."
    val duplicateTagError get() = if (isEn) "This tag name already exists." else "Tên tag này đã tồn tại."
    val settingsSavedRescanned get() = if (isEn) "Settings saved & library rescanned." else "Đã lưu cài đặt và quét lại thư viện."

    // Offload / RAM diagnostics
    val diagTitle get() = if (isEn) "Audio Engine & Offload Telemetry" else "Chẩn đoán Audio Engine & Offload"
    val diagActivePipeline get() = if (isEn) "Active pipeline" else "Đường âm thanh đang chạy"
    val diagHalSupport get() = if (isEn) "HAL Offload support" else "HAL hỗ trợ Offload"
    val diagSupported get() = if (isEn) "Supported" else "Hỗ trợ"
    val diagUnsupported get() = if (isEn) "Not supported" else "Không hỗ trợ"
    val diagHwOffloadActive get() = if (isEn) "Hardware Offload active" else "Hardware Offload kích hoạt"
    val diagCpuSleepCount get() = if (isEn) "CPU Offload Sleep count" else "Số lần CPU ngủ Offload"
    val diagHandoffCount get() = if (isEn) "50ms handoff count" else "Số lần chuyển đường 50ms"
    val diagLastHandoff get() = if (isEn) "Last handoff" else "Lần chuyển gần nhất"
    val diagBlockReason get() = if (isEn) "Offload block reason" else "Lý do chưa vào Offload"
    val diagScreenState get() = if (isEn) "Screen" else "Màn hình"
    val diagScreenOff get() = if (isEn) "OFF" else "TẮT"
    val diagScreenOn get() = if (isEn) "ON" else "BẬT"
    val diagProcessRam get() = if (isEn) "Process RSS RAM" else "RAM tiến trình (RSS)"
    val diagYes get() = if (isEn) "YES" else "CÓ"
    val diagNo get() = if (isEn) "NO" else "KHÔNG"

    // Parameterized formatters
    fun scannedSongsNotice(total: Int, added: Int) =
        if (isEn) "Scanned $total songs (+$added new)" else "Đã quét $total bài (+$added mới)"
    fun scanErrorNotice(msg: String?) =
        if (isEn) "Scan error: ${msg.orEmpty()}" else "Lỗi quét nhạc: ${msg.orEmpty()}"
    fun queuedPlayNextNotice(title: String) =
        if (isEn) "Queued “$title” to play next" else "Đã thêm “$title” vào phát tiếp theo"
    fun rescuedSongNotice(title: String) =
        if (isEn) "Balanced play count for “$title”" else "Đã cân bằng lại lượt nghe cho “$title”"
    fun bulkTaggedNotice(tagName: String, count: Int) =
        if (isEn) "Added tag “$tagName” to $count songs" else "Đã gắn tag “$tagName” cho $count bài"
    fun bulkUntaggedNotice(tagName: String, count: Int) =
        if (isEn) "Removed tag “$tagName” from $count songs" else "Đã gỡ tag “$tagName” khỏi $count bài"
    fun bulkUpdatedTagsNotice(count: Int) =
        if (isEn) "Updated tags for $count songs" else "Đã cập nhật tag cho $count bài hát"
    fun addedToNamedPlaylist(name: String) =
        if (isEn) "Added to playlist “$name”" else "Đã thêm vào playlist “$name”"
    fun missingFileSkipped(title: String) =
        if (isEn) "File not found: $title" else "Không tìm thấy file nhạc: $title"
    fun songCount(n: Int) = if (isEn) "$n songs" else "$n bài hát"
    fun viewsCount(n: Int) = if (isEn) "$n plays" else "$n lượt nghe"
    fun selectedCount(n: Int) = if (isEn) "$n selected" else "Đã chọn $n"
    fun tagSongCount(n: Int) = if (isEn) "Used in $n songs" else "Đang dùng trong $n bài hát"
    fun tagsForSong(title: String) = "Tag · $title"
    fun existingTagSuggestion(name: String) = if (isEn) "Existing tag: $name" else "Tag này đã tồn tại: $name"
    fun deleteTagConfirmation(name: String, count: Int) = if (isEn) "Delete “$name” and remove from $count songs?" else "Xóa “$name” và gỡ khỏi $count bài hát?"
    fun todayMoods(moods: String) = if (isEn) "Today: $moods" else "Hôm nay: $moods"
    fun seconds(n: Int) = if (isEn) "$n seconds" else "$n giây"
    fun rotationPeriod(n: Int) = if (isEn) "Rotation period: $n s" else "Chu kỳ quay: $n giây"
    fun orbitRadius(v: String) = if (isEn) "Orbit radius: $v" else "Bán kính quỹ đạo: $v"
    fun leastPlayedChance(pct: String) = if (isEn) "Chance $pct" else "Tỷ lệ chọn $pct"
    fun leastPlayedViewBounds(min: Int, max: Int, th: Int) = if (isEn) "Plays: $min–$max; threshold: $th." else "Lượt nghe: $min–$max; ngưỡng: $th."
    fun leastPlayedMaxGapTitle(gap: Int) = if (isEn) "Least-played threshold (min + $gap)" else "Ngưỡng hợp lệ ít nghe (min + $gap)"
    fun leastPlayedMaxGapHelp(gap: Int) = if (isEn) "Songs with plays <= lowest + $gap join Least-Played shuffle (default: 4)." else "Bài hát có lượt nghe <= thấp nhất + $gap sẽ được tham gia trộn Ít nghe nhất (mặc định: 4)."
    fun tagEffectiveViews(eff: Int, total: Int) = if (isEn) "$eff in tag ($total total)" else "$eff lượt trong tag (tổng $total)"
    fun hoursMinutes(h: Long, m: Long) = if (isEn) "${h}h ${m}m" else "$h giờ $m phút"
    fun dailyListeningMood(dur: String, mood: String) = if (isEn) "$dur · Mood: $mood" else "$dur nghe · Mood: $mood"
    fun clearPresetConfirmation(title: String) = if (isEn) "$title will use the app's default spatial settings." else "$title sẽ dùng cấu hình không gian mặc định của ứng dụng."
    fun deleteSelectedFromPlaylist(count: Int) = if (isEn) "Remove $count selected songs from playlist?" else "Xóa $count bài hát đã chọn khỏi playlist?"

    fun repeatModeLabel(mode: RepeatMode): String = when (mode) {
        RepeatMode.OFF -> if (isEn) "Repeat off" else "Tắt lặp"
        RepeatMode.ONCE -> if (isEn) "Repeat once" else "Lặp một lần"
        RepeatMode.FOREVER -> if (isEn) "Repeat forever" else "Lặp vô hạn"
    }

    fun outputProfileLabel(p: SpatialOutputProfile): String = when (p) {
        SpatialOutputProfile.AUTO -> if (isEn) "Auto" else "Tự động"
        SpatialOutputProfile.HEADPHONES -> if (isEn) "Headphones" else "Tai nghe"
        SpatialOutputProfile.CAR -> if (isEn) "Car" else "Ô tô"
        SpatialOutputProfile.SPEAKER -> if (isEn) "Speaker" else "Loa"
        SpatialOutputProfile.TWS -> "TWS · JBL Synergy"
    }

    fun carSeatLabel(s: SpatialCarSeat): String = when (s) {
        SpatialCarSeat.CENTER -> if (isEn) "Center" else "Giữa"
        SpatialCarSeat.DRIVER -> if (isEn) "Driver" else "Ghế lái"
        SpatialCarSeat.PASSENGER -> if (isEn) "Passenger" else "Ghế phụ"
    }

    fun spatialPatternLabel(p: SpatialPatternKind): String = when (p) {
        SpatialPatternKind.ORBIT -> if (isEn) "Orbit" else "Quỹ đạo"
        SpatialPatternKind.DOME -> if (isEn) "Dome" else "Vòm"
        SpatialPatternKind.FIGURE_EIGHT -> if (isEn) "Figure 8" else "Hình số 8"
        SpatialPatternKind.SWAY -> if (isEn) "Sway" else "Đung đưa"
        SpatialPatternKind.STUDIO_STAGE -> if (isEn) "Stage" else "Sân khấu"
        SpatialPatternKind.WILD_BREEZE -> if (isEn) "Wild Breeze" else "Đổi gió"
        SpatialPatternKind.FSZ -> "fsz"
    }

    fun liveSpacePresetLabel(p: SpatialLiveRoomPreset, compact: Boolean = false): String = when (p) {
        SpatialLiveRoomPreset.SMALL_CLUB -> if (isEn) "Small club" else "Club nhỏ"
        SpatialLiveRoomPreset.LIVE_HALL -> if (isEn) "Live hall" else "Hội trường live"
        SpatialLiveRoomPreset.OPEN_STAGE -> if (isEn) "Open stage" else "Sân khấu mở"
        SpatialLiveRoomPreset.SLOWED_REVERB -> if (compact) (if (isEn) "Slowed" else "Chậm") else (if (isEn) "Slowed + Reverb" else "Chậm + âm vang")
        SpatialLiveRoomPreset.NIGHTCORE -> "Nightcore"
        SpatialLiveRoomPreset.UNDERWATER -> if (isEn) "Underwater" else "Dưới nước"
    }

    fun liveSpaceToneLabel(t: SpatialLiveTonePreset): String = when (t) {
        SpatialLiveTonePreset.BALANCED -> if (isEn) "Balanced" else "Cân bằng"
        SpatialLiveTonePreset.ACOUSTIC -> "Acoustic"
        SpatialLiveTonePreset.BASS_BOOST -> if (isEn) "Bass boost" else "Tăng bass"
    }

    companion object {
        fun forCode(code: String): NamsStrings {
            val isEn = when (code.lowercase()) {
                "en" -> true
                "vi" -> false
                // Exact parity with `nam.apk` (`music_controller.dart:214`): Vietnamese on `vi`, English otherwise.
                else -> Locale.getDefault().language.lowercase() != "vi"
            }
            return NamsStrings(isEn)
        }
    }
}
