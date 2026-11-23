// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Vietnamese (`vi`).
class AppLocalizationsVi extends AppLocalizations {
  AppLocalizationsVi([String locale = 'vi']) : super(locale);

  @override
  String get appTitle => 'NamsApp';

  @override
  String get searchHint => 'Tìm bài hát, nghệ sĩ hoặc album';

  @override
  String get allSongs => 'Tất cả';

  @override
  String get favorites => 'Yêu thích';

  @override
  String get mostPlayed => 'Nghe nhiều';

  @override
  String get moods => 'Mood';

  @override
  String get folders => 'Thư mục';

  @override
  String get queue => 'Hàng đợi';

  @override
  String get playlists => 'Playlist của tôi';

  @override
  String get manageTags => 'Quản lý tag';

  @override
  String get addTag => 'Thêm tag';

  @override
  String get renameTagTitle => 'Đổi tên tag';

  @override
  String get deleteTagTitle => 'Xóa tag?';

  @override
  String deleteTagConfirmation(String name, int count) {
    return 'Xóa “$name” và gỡ khỏi $count bài hát?';
  }

  @override
  String tagSongCount(int count) {
    return 'Đang dùng trong $count bài hát';
  }

  @override
  String get tagHasNoSongs => 'Chưa có bài hát nào được gắn tag này.';

  @override
  String tagDeletedFromSongs(int count) {
    return 'Đã gỡ tag khỏi $count bài hát.';
  }

  @override
  String tagsForSong(String title) {
    return 'Tag · $title';
  }

  @override
  String get addNewTag => 'Thêm tag mới';

  @override
  String get createTag => 'Tạo tag';

  @override
  String get useExistingTag => 'Dùng tag đã có';

  @override
  String existingTagSuggestion(String name) {
    return 'Tag này đã tồn tại: $name';
  }

  @override
  String get noTagsPrompt =>
      'Chưa có tag. Hãy tạo tag để bắt đầu phân loại bài hát theo mood.';

  @override
  String get tagName => 'Tên tag';

  @override
  String get tagNameEmpty => 'Hãy nhập tên tag.';

  @override
  String get tagNameTooLong => 'Tên tag tối đa 24 ký tự.';

  @override
  String get tagNameDuplicate => 'Tag này đã tồn tại.';

  @override
  String get tagNoLongerExists =>
      'Tag không còn tồn tại. Hãy làm mới rồi thử lại.';

  @override
  String get moodShuffleDisabled =>
      'Đã tắt phát ngẫu nhiên theo mood vì không còn tag nào được chọn.';

  @override
  String get repeatOff => 'Tắt lặp';

  @override
  String get repeatOnce => 'Lặp một lần';

  @override
  String get repeatForever => 'Lặp vô hạn';

  @override
  String repeatModeChanged(String mode) {
    return 'Lặp: $mode';
  }

  @override
  String repeatSaveFailure(String error) {
    return 'Không thể lưu chế độ lặp: $error';
  }

  @override
  String get setAsRingtone => 'Đặt làm nhạc chuông điện thoại';

  @override
  String get setAsAlarm => 'Đặt làm âm báo thức';

  @override
  String get soundSetAsRingtone => 'Đã đặt bài hát làm nhạc chuông điện thoại.';

  @override
  String get soundSetAsAlarm => 'Đã đặt bài hát làm âm báo thức.';

  @override
  String get writeSettingsPermissionRequired =>
      'Hãy cho phép NamsApp sửa đổi cài đặt hệ thống rồi thử lại.';

  @override
  String get storagePermissionRequiredForSound =>
      'Hãy cấp quyền lưu trữ để sao chép bài hát vào âm thanh hệ thống.';

  @override
  String get songFileUnavailable => 'Không tìm thấy tệp bài hát.';

  @override
  String systemSoundFailure(String error) {
    return 'Không thể đặt âm thanh hệ thống: $error';
  }

  @override
  String get statistics => 'Thống kê';

  @override
  String get settings => 'Cài đặt';

  @override
  String get theme => 'Chủ đề';

  @override
  String get system => 'Theo hệ thống';

  @override
  String get light => 'Sáng';

  @override
  String get dark => 'Tối';

  @override
  String get language => 'Ngôn ngữ';

  @override
  String get vietnamese => 'Tiếng Việt';

  @override
  String get english => 'English';

  @override
  String get minimumDuration => 'Độ dài tối thiểu (giây)';

  @override
  String get scanDirectories => 'Thư mục quét bổ sung';

  @override
  String get excludedDirectories => 'Thư mục loại trừ';

  @override
  String get saveAndScan => 'Lưu và quét lại';

  @override
  String get eightD => 'Hiệu ứng 8D';

  @override
  String rotationPeriod(int seconds) {
    return 'Chu kỳ quay: $seconds giây';
  }

  @override
  String orbitRadius(String radius) {
    return 'Bán kính quỹ đạo: $radius';
  }

  @override
  String get crossfade => 'Crossfade';

  @override
  String get lyrics => 'Lời bài hát';

  @override
  String get sleepTimer => 'Hẹn giờ tắt';

  @override
  String get nowPlaying => 'ĐANG PHÁT';

  @override
  String get createPlaylist => 'Tạo playlist';

  @override
  String get addSong => 'Thêm bài hát';

  @override
  String selectedCount(int count) {
    return 'Đã chọn $count';
  }

  @override
  String get selectAll => 'Chọn tất cả';

  @override
  String get deselectAll => 'Bỏ chọn tất cả';

  @override
  String get removeSelected => 'Xóa mục đã chọn';

  @override
  String deleteSelectedFromPlaylist(int count) {
    return 'Xóa $count bài hát đã chọn khỏi playlist?';
  }

  @override
  String get untaggedOnly => 'Chưa gắn tag';

  @override
  String get addTags => 'Gắn tag';

  @override
  String get removeTags => 'Gỡ tag';

  @override
  String bulkTagsApplied(int tagCount, int songCount) {
    return 'Đã gắn $tagCount tag cho $songCount bài.';
  }

  @override
  String bulkTagsRemoved(int tagCount, int songCount) {
    return 'Đã gỡ $tagCount tag khỏi $songCount bài.';
  }

  @override
  String get tagOnAllSelectedSongs => 'Tag đã có trên tất cả bài được chọn';

  @override
  String get tagOnSomeSelectedSongs => 'Tag đã có trên một số bài được chọn';

  @override
  String get tagOnNoSelectedSongs => 'Tag chưa có trên bài nào được chọn';

  @override
  String get apply => 'Áp dụng';

  @override
  String get playNext => 'Phát tiếp theo';

  @override
  String get removeFromQueue => 'Xóa khỏi hàng đợi';

  @override
  String get save => 'Lưu';

  @override
  String get cancel => 'Hủy';

  @override
  String get unknownArtist => 'Không rõ nghệ sĩ';

  @override
  String get unknownAlbum => 'Không rõ album';

  @override
  String get scanDevice => 'Quét nhạc trên thiết bị';

  @override
  String get turnEightDOn => 'Bật hiệu ứng 8D';

  @override
  String get turnEightDOff => 'Tắt hiệu ứng 8D';

  @override
  String get shuffleMode => 'Chế độ phát ngẫu nhiên';

  @override
  String get browseAlbums => 'Duyệt theo album';

  @override
  String get browseArtists => 'Duyệt theo nghệ sĩ';

  @override
  String get browseFolders => 'Duyệt theo thư mục';

  @override
  String get retry => 'Thử lại';

  @override
  String get clearSearch => 'Xóa tìm kiếm';

  @override
  String todayMoods(String moods) {
    return 'Hôm nay: $moods';
  }

  @override
  String get playbackMode => 'Chế độ phát';

  @override
  String get inOrder => 'Theo danh sách';

  @override
  String get inOrderDescription => 'Phát tuần tự từ thư viện.';

  @override
  String get uniformShuffle => 'Ngẫu nhiên đồng đều';

  @override
  String get uniformShuffleDescription =>
      'Xáo trộn Fisher–Yates, phát hết lượt.';

  @override
  String get leastPlayedShuffle => 'Ưu tiên bài ít nghe';

  @override
  String get leastPlayedDescription => 'Bài có play_count thấp được ưu tiên.';

  @override
  String get byMood => 'Theo tâm trạng';

  @override
  String get playSelectedMood => 'Phát theo mood đã chọn';

  @override
  String get invalidSelection => 'Lựa chọn không hợp lệ';

  @override
  String get moodCheckIn => 'Hôm nay bạn thấy thế nào?';

  @override
  String get moodCheckInHint => 'Chọn mood để tìm những bài hát phù hợp.';

  @override
  String get showAllMoods => 'Xem tất cả mood';

  @override
  String get showSongs => 'Xem bài hát';

  @override
  String get songOptions => 'Tùy chọn bài hát';

  @override
  String get addToPlaylist => 'Thêm vào playlist';

  @override
  String get editMood => 'Gắn hoặc sửa mood';

  @override
  String get removeFavorite => 'Bỏ yêu thích';

  @override
  String get addFavorite => 'Yêu thích';

  @override
  String get unknown => 'Không rõ';

  @override
  String songCount(int count) {
    return '$count bài hát';
  }

  @override
  String moodForSong(String title) {
    return 'Mood · $title';
  }

  @override
  String get rescanDevice => 'Quét lại thiết bị';

  @override
  String get queuePlay => 'Phát hàng đợi';

  @override
  String get queueEmpty => 'Hàng đợi đang trống';

  @override
  String get createPlaylistNew => 'Tạo playlist mới';

  @override
  String get noPlaylists => 'Chưa có playlist nào';

  @override
  String get playlistEmptyPrompt => 'Tạo playlist để lưu các bài yêu thích.';

  @override
  String get rename => 'Đổi tên';

  @override
  String get delete => 'Xóa';

  @override
  String get playlistEmpty => 'Playlist chưa có bài hát';

  @override
  String get removeFromPlaylist => 'Xóa khỏi playlist';

  @override
  String get playlistName => 'Tên playlist';

  @override
  String get statisticsTitle => 'Thống kê nghe nhạc';

  @override
  String playCountUpdateFailure(String error) {
    return 'Không thể cập nhật lượt nghe: $error';
  }

  @override
  String songViews(int count) {
    return '$count lượt nghe';
  }

  @override
  String get topSongs => 'Bài hát nghe nhiều';

  @override
  String get noListeningData => 'Chưa có dữ liệu nghe nhạc';

  @override
  String get byDay => 'Theo ngày';

  @override
  String get noDailyData => 'Chưa có dữ liệu theo ngày';

  @override
  String playCountDuration(int plays, String duration) {
    return '$plays lượt nghe · $duration';
  }

  @override
  String dailyListeningMood(String duration, String mood) {
    return '$duration nghe · Mood: $mood';
  }

  @override
  String hoursMinutes(int hours, int minutes) {
    return '$hours giờ $minutes phút';
  }

  @override
  String get lyricsReadError => 'Không thể đọc lời bài hát.';

  @override
  String get lyricsNotFound => 'Không tìm thấy lời bài hát.';

  @override
  String get noSongSelected => 'Chưa chọn bài hát';

  @override
  String get embeddedLyricsUnavailable => 'Không thể đọc tệp lời bài hát.';

  @override
  String get timer15Minutes => '15 phút';

  @override
  String get timer30Minutes => '30 phút';

  @override
  String get timer60Minutes => '60 phút';

  @override
  String get atTrackEnd => 'Khi kết thúc bài hát';

  @override
  String get cancelTimer => 'Hủy hẹn giờ';

  @override
  String get librarySection => 'Thư viện';

  @override
  String get minimumDurationHelp =>
      'Mặc định 30 giây; đặt 0 để nhận mọi độ dài.';

  @override
  String get directoryLinesHelp =>
      'Mỗi lần quét, NamsApp tìm nhạc trên toàn bộ bộ nhớ được Android cho phép. Có thể thêm đường dẫn thư mục để tìm nhạc Android chưa lập chỉ mục.';

  @override
  String get excludedLinesHelp => 'Mỗi dòng là một đường dẫn cần bỏ qua.';

  @override
  String get savedAndScanned => 'Đã lưu và quét thư viện.';

  @override
  String get audioSection => 'Âm thanh';

  @override
  String get off => 'Tắt';

  @override
  String seconds(int count) {
    return '$count giây';
  }

  @override
  String get soloudFormats =>
      'SoLoud hỗ trợ MP3, FLAC, OGG và WAV. M4A chưa được bật vì decoder của phiên bản hiện tại không công bố hỗ trợ.';

  @override
  String get minimumDurationError =>
      'Độ dài tối thiểu phải từ 0 đến 3600 giây.';

  @override
  String get scanDirectoryRequired => 'Cần nhập ít nhất một thư mục quét.';

  @override
  String saveSettingsError(String error) {
    return 'Không thể lưu cài đặt: $error';
  }

  @override
  String get playlistCreatedDefault => 'Playlist mới';

  @override
  String playlistAddedCount(Object count) {
    return '$count bài hát';
  }

  @override
  String get emptyAllSongs => 'Chưa có bài hát ngoại tuyến.';

  @override
  String get emptyFavorites => 'Chưa có bài hát yêu thích.';

  @override
  String get emptyMostPlayed => 'Chưa có bài nào được phát.';

  @override
  String get emptyMoods =>
      'Chưa có bài phù hợp. Hãy gắn mood bằng nút thẻ bên cạnh bài hát trong mục Tất cả.';

  @override
  String get emptyFolders => 'Chưa tìm thấy bài hát trong thiết bị.';

  @override
  String get emptyAlbums => 'Chưa tìm thấy album.';

  @override
  String get emptyArtists => 'Chưa tìm thấy nghệ sĩ.';

  @override
  String get loadingLibrary => 'Đang tải thư viện…';

  @override
  String get moodCheckInTitle => 'Hôm nay bạn thấy thế nào?';

  @override
  String get spatialAudioDescription =>
      'Âm thanh 3D SoLoud: nguồn âm quay quanh vị trí người nghe.';

  @override
  String get unknownTitle => 'Không rõ tên bài';

  @override
  String get renamePlaylistTitle => 'Đổi tên playlist';

  @override
  String cannotPlay(String title, String error) {
    return 'Không thể phát \"$title\": $error';
  }

  @override
  String sleepTimerFailure(String error) {
    return 'Không thể hoàn tất hẹn giờ tắt: $error';
  }

  @override
  String audioFocusFailure(String error) {
    return 'Lỗi xử lý quyền ưu tiên âm thanh: $error';
  }

  @override
  String get audioFocusDenied => 'Không thể lấy quyền ưu tiên âm thanh.';

  @override
  String audioStartupFailure(String error) {
    return 'Không thể khởi động âm thanh: $error';
  }

  @override
  String databaseOpenFailure(String error) {
    return 'Không thể mở cơ sở dữ liệu: $error';
  }

  @override
  String playerStateSaveFailure(String error) {
    return 'Không thể lưu trạng thái phát: $error';
  }

  @override
  String get outputProfile => 'Hồ sơ đầu ra';

  @override
  String get outputProfileAuto => 'Tự động';

  @override
  String get outputProfileHeadphones => 'Tai nghe';

  @override
  String get outputProfileCar => 'Ô tô';

  @override
  String get outputProfileSpeaker => 'Loa';

  @override
  String get carMode => 'Chế độ xe';

  @override
  String get carSeatPosition => 'Vị trí ngồi';

  @override
  String get carSeatCenter => 'Giữa';

  @override
  String get carSeatDriver => 'Ghế lái';

  @override
  String get carSeatPassenger => 'Ghế phụ';

  @override
  String get animatedBackground => 'Hiệu ứng nền động';

  @override
  String get leastPlayedException => 'Ngoại lệ';

  @override
  String get leastPlayedExceptionOn =>
      'Bài này là Ngoại lệ: trọng số không đổi theo lượt nghe.';

  @override
  String get leastPlayedExceptionOff =>
      'Đánh dấu Ngoại lệ để trọng số không đổi theo lượt nghe.';

  @override
  String leastPlayedChance(String percentage) {
    return 'Tỷ lệ chọn $percentage';
  }

  @override
  String eightDStatus(Object status) {
    return '8D · $status';
  }

  @override
  String get eightDTuning => 'Tinh chỉnh xoay 8D';

  @override
  String get orbitSpeed => 'Chu kỳ xoay';

  @override
  String get spaceLabel => 'SPACE';

  @override
  String get spaceTuning => 'Tinh chỉnh sân khấu SPACE';

  @override
  String spacePresetStatus(Object preset) {
    return 'SPACE · $preset';
  }

  @override
  String get turnLiveSpaceOn => 'Bật hiệu ứng sân khấu';

  @override
  String get turnLiveSpaceOff => 'Tắt hiệu ứng sân khấu';

  @override
  String get quickSpaceTuning => 'Tinh chỉnh không gian';

  @override
  String get spaceOutputProfile => 'Thiết bị đầu ra';

  @override
  String get spacePattern => 'Quỹ đạo không gian';

  @override
  String get spaceLivePreset => 'Không gian biểu diễn';

  @override
  String get spaceLiveSpeed => 'Tốc độ & cao độ';

  @override
  String get spaceLiveSlowedReverb => 'Chậm + âm vang';

  @override
  String get spaceLiveNightcore => 'Nightcore';

  @override
  String get spaceLiveSlowedShort => 'Chậm';

  @override
  String get spaceLiveSpeedReset => 'Đặt lại 1.00x';

  @override
  String get spaceWidth => 'Độ rộng không gian';

  @override
  String get spaceLiveWidth => 'Độ rộng sân khấu';

  @override
  String get spaceLiveDepth => 'Chiều sâu phòng';

  @override
  String get spaceLiveUnderwaterDepth => 'Độ sâu dưới nước';

  @override
  String get spaceWarmth => 'Độ ấm';

  @override
  String get spaceTwsSynergy => 'TWS · JBL Synergy';

  @override
  String get spaceLiveLabel => 'SPACE · Sân khấu';

  @override
  String get spaceLiveDescription =>
      'Sân khấu cố định phía trước với âm vang phòng hoặc âm sắc bị bịt như dưới nước. Không xoay và không tách nhạc cụ khỏi bản phối.';

  @override
  String spaceProfileStatus(Object profile) {
    return 'SPACE · $profile';
  }

  @override
  String get spacePatternOrbit => 'Quỹ đạo';

  @override
  String get spacePatternDome => 'Vòm';

  @override
  String get spacePatternFigureEight => 'Hình số 8';

  @override
  String get spacePatternSway => 'Đung đưa';

  @override
  String get spacePatternStudioStage => 'Sân khấu';

  @override
  String get spaceLiveSmallClub => 'Club nhỏ';

  @override
  String get spaceLiveHall => 'Hội trường live';

  @override
  String get spaceLiveOpenStage => 'Sân khấu mở';

  @override
  String get spaceLiveUnderwater => 'Dưới nước';

  @override
  String get quickSpaceSaveFailed => 'Không thể lưu tinh chỉnh không gian.';

  @override
  String get songSpatialPresetSaveTooltip =>
      'Mở NamsIdea để chỉnh không gian, tốc độ và cao độ';

  @override
  String get songSpatialPresetSavedTooltip => 'Chỉnh cấu hình NamsIdea đã lưu';

  @override
  String songSpatialPresetSaved(Object song) {
    return 'Đã lưu cấu hình không gian cho $song.';
  }

  @override
  String songSpatialPresetCleared(Object song) {
    return 'Đã xóa cấu hình riêng của $song.';
  }

  @override
  String get songSpatialPresetClearTitle => 'Xóa cấu hình không gian riêng?';

  @override
  String songSpatialPresetClearConfirmation(Object song) {
    return '$song sẽ dùng cấu hình không gian mặc định của ứng dụng.';
  }

  @override
  String get songSpatialPresetRemoveAction => 'Xóa';

  @override
  String songSpatialPresetSaveFailure(Object error) {
    return 'Không thể lưu cấu hình không gian riêng: $error';
  }

  @override
  String get leastPlayedMoodShuffle => 'Ưu tiên bài ít nghe theo tag';

  @override
  String get leastPlayedMoodDescription =>
      'Chỉ phát bài có tag đã chọn và chưa vượt ngưỡng lượt nghe.';

  @override
  String get blockedLeastPlayedTitle => 'Bài vượt ngưỡng lượt nghe';

  @override
  String get lowestLeastPlayedTitle => 'Bài ít nghe nhất';

  @override
  String get leastPlayedExceptionsTitle => 'Ngoại lệ lượt nghe';

  @override
  String get disableSelectedExceptions => 'Tắt ngoại lệ đã chọn';

  @override
  String exceptionsDisabled(int count) {
    return 'Đã tắt ngoại lệ cho $count bài.';
  }

  @override
  String leastPlayedExceptionUpdateFailure(String error) {
    return 'Không thể cập nhật ngoại lệ: $error';
  }

  @override
  String leastPlayedViewBounds(int minViews, int maxViews, int threshold) {
    return 'Lượt nghe: $minViews–$maxViews; ngưỡng: $threshold.';
  }

  @override
  String get noBlockedLeastPlayedSongs =>
      'Không có bài nào vượt ngưỡng lượt nghe.';

  @override
  String get noLeastPlayedExceptions =>
      'Chưa có bài nào được đánh dấu ngoại lệ.';

  @override
  String get noLowestLeastPlayedSongs =>
      'Không có bài nào trong nhóm ít nghe nhất.';

  @override
  String get noPlayCountChanges => 'Không có bài nào thay đổi.';

  @override
  String get noSongMeetsCondition => 'Không có bài hát nào thỏa điều kiện.';

  @override
  String get releaseLeastPlayedSong => 'Mở khóa bài hát';

  @override
  String get releaseSelectedLeastPlayedSongs => 'Mở khóa bài đã chọn';

  @override
  String releasedLeastPlayedSongs(int count) {
    return 'Đã mở khóa $count bài.';
  }

  @override
  String get rescueLeastPlayedSong => 'Cứu bài hát';

  @override
  String get rescueSelectedLeastPlayedSongs => 'Cứu bài đã chọn';

  @override
  String rescuedLeastPlayedSongs(int count) {
    return 'Đã cứu $count bài.';
  }

  @override
  String get selectSongs => 'Chọn bài hát';

  @override
  String get spaceLivePitchDistort => 'Thay đổi cao độ';

  @override
  String get spaceLivePitchHint => 'Cao độ thay đổi theo tốc độ phát.';

  @override
  String get spaceLivePitchNeutralHint =>
      'Cao độ ở mức bình thường tại tốc độ 1×.';

  @override
  String get spaceLivePitchPreserve => 'Giữ cao độ';

  @override
  String get spaceLiveTone => 'Màu âm';

  @override
  String get spaceToneAcoustic => 'Acoustic';

  @override
  String get spaceToneBalanced => 'Cân bằng';

  @override
  String get spaceToneBassBoost => 'Tăng bass';

  @override
  String get namsIdea => 'NamsIdea';

  @override
  String get namsIdeaTimeline => 'Timeline phân đoạn';

  @override
  String get namsIdeaAddSegment => 'Thêm khúc tại vị trí đang phát';

  @override
  String get namsIdeaApplyWholeSong => 'Áp dụng cho cả bài';

  @override
  String get namsIdeaSegmentSettings => 'Cấu hình phân đoạn';

  @override
  String get namsIdeaWholeSong => 'Cấu hình cả bài';

  @override
  String get namsIdeaFrom => 'Từ';

  @override
  String get namsIdeaTo => 'Đến';

  @override
  String get namsIdeaSetStart => 'Lấy mốc bắt đầu';

  @override
  String get namsIdeaSetEnd => 'Lấy mốc kết thúc';

  @override
  String get namsIdeaEndOfSong => 'Hết bài';

  @override
  String get namsIdeaDeleteSegment => 'Xóa phân đoạn';

  @override
  String get namsIdeaPitch => 'Cao độ';

  @override
  String get namsIdeaPreview => 'Nghe thử';

  @override
  String get namsIdeaOriginalPitch => 'Gốc';

  @override
  String get namsIdeaResetPitch => 'Đặt lại 0 st';

  @override
  String get namsIdeaSpeed => 'Tốc độ phát';

  @override
  String get namsIdeaResetSpeed => 'Đặt lại 1.00x';

  @override
  String get namsIdeaSpatialMode => 'Chế độ không gian';

  @override
  String get namsIdeaRoom => 'Phòng';

  @override
  String get namsIdeaPreviewFailure =>
      'Không thể áp dụng thử cấu hình âm thanh.';

  @override
  String get play => 'Phát';

  @override
  String get pause => 'Tạm dừng';

  @override
  String get undo => 'Hoàn tác';

  @override
  String leastPlayedMaxGapTitle(int gap) {
    return 'Ngưỡng hợp lệ ít nghe (min + $gap)';
  }

  @override
  String leastPlayedMaxGapHelp(int gap) {
    return 'Bài hát có lượt nghe <= thấp nhất + $gap sẽ được tham gia trộn Ít nghe nhất (mặc định: 4).';
  }

  @override
  String get leastPlayedImbalanceTitle => 'Mất cân bằng lượt nghe';

  @override
  String leastPlayedImbalanceMessage(
      String title, int blockedCount, int threshold) {
    return 'Chỉ còn duy nhất bài \"$title\" hợp lệ ($blockedCount bài khác đều vượt ngưỡng $threshold lượt nghe). Bạn có muốn cứu bài này để khôi phục cân bằng không?';
  }

  @override
  String get leastPlayedImbalanceRescueAction => 'Cứu bài này';

  @override
  String get leastPlayedImbalanceLaterAction => 'Để sau';

  @override
  String tagEffectiveViews(int effective, int total) {
    return '$effective lượt trong tag (tổng $total)';
  }
}
