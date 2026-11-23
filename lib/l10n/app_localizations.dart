import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_vi.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('vi')
  ];

  /// No description provided for @appTitle.
  ///
  /// In vi, this message translates to:
  /// **'NamsApp'**
  String get appTitle;

  /// No description provided for @searchHint.
  ///
  /// In vi, this message translates to:
  /// **'Tìm bài hát, nghệ sĩ hoặc album'**
  String get searchHint;

  /// No description provided for @allSongs.
  ///
  /// In vi, this message translates to:
  /// **'Tất cả'**
  String get allSongs;

  /// No description provided for @favorites.
  ///
  /// In vi, this message translates to:
  /// **'Yêu thích'**
  String get favorites;

  /// No description provided for @mostPlayed.
  ///
  /// In vi, this message translates to:
  /// **'Nghe nhiều'**
  String get mostPlayed;

  /// No description provided for @moods.
  ///
  /// In vi, this message translates to:
  /// **'Mood'**
  String get moods;

  /// No description provided for @folders.
  ///
  /// In vi, this message translates to:
  /// **'Thư mục'**
  String get folders;

  /// No description provided for @queue.
  ///
  /// In vi, this message translates to:
  /// **'Hàng đợi'**
  String get queue;

  /// No description provided for @playlists.
  ///
  /// In vi, this message translates to:
  /// **'Playlist của tôi'**
  String get playlists;

  /// No description provided for @manageTags.
  ///
  /// In vi, this message translates to:
  /// **'Quản lý tag'**
  String get manageTags;

  /// No description provided for @addTag.
  ///
  /// In vi, this message translates to:
  /// **'Thêm tag'**
  String get addTag;

  /// No description provided for @renameTagTitle.
  ///
  /// In vi, this message translates to:
  /// **'Đổi tên tag'**
  String get renameTagTitle;

  /// No description provided for @deleteTagTitle.
  ///
  /// In vi, this message translates to:
  /// **'Xóa tag?'**
  String get deleteTagTitle;

  /// No description provided for @deleteTagConfirmation.
  ///
  /// In vi, this message translates to:
  /// **'Xóa “{name}” và gỡ khỏi {count} bài hát?'**
  String deleteTagConfirmation(String name, int count);

  /// No description provided for @tagSongCount.
  ///
  /// In vi, this message translates to:
  /// **'Đang dùng trong {count} bài hát'**
  String tagSongCount(int count);

  /// No description provided for @tagHasNoSongs.
  ///
  /// In vi, this message translates to:
  /// **'Chưa có bài hát nào được gắn tag này.'**
  String get tagHasNoSongs;

  /// No description provided for @tagDeletedFromSongs.
  ///
  /// In vi, this message translates to:
  /// **'Đã gỡ tag khỏi {count} bài hát.'**
  String tagDeletedFromSongs(int count);

  /// No description provided for @tagsForSong.
  ///
  /// In vi, this message translates to:
  /// **'Tag · {title}'**
  String tagsForSong(String title);

  /// No description provided for @addNewTag.
  ///
  /// In vi, this message translates to:
  /// **'Thêm tag mới'**
  String get addNewTag;

  /// No description provided for @createTag.
  ///
  /// In vi, this message translates to:
  /// **'Tạo tag'**
  String get createTag;

  /// No description provided for @useExistingTag.
  ///
  /// In vi, this message translates to:
  /// **'Dùng tag đã có'**
  String get useExistingTag;

  /// No description provided for @existingTagSuggestion.
  ///
  /// In vi, this message translates to:
  /// **'Tag này đã tồn tại: {name}'**
  String existingTagSuggestion(String name);

  /// No description provided for @noTagsPrompt.
  ///
  /// In vi, this message translates to:
  /// **'Chưa có tag. Hãy tạo tag để bắt đầu phân loại bài hát theo mood.'**
  String get noTagsPrompt;

  /// No description provided for @tagName.
  ///
  /// In vi, this message translates to:
  /// **'Tên tag'**
  String get tagName;

  /// No description provided for @tagNameEmpty.
  ///
  /// In vi, this message translates to:
  /// **'Hãy nhập tên tag.'**
  String get tagNameEmpty;

  /// No description provided for @tagNameTooLong.
  ///
  /// In vi, this message translates to:
  /// **'Tên tag tối đa 24 ký tự.'**
  String get tagNameTooLong;

  /// No description provided for @tagNameDuplicate.
  ///
  /// In vi, this message translates to:
  /// **'Tag này đã tồn tại.'**
  String get tagNameDuplicate;

  /// No description provided for @tagNoLongerExists.
  ///
  /// In vi, this message translates to:
  /// **'Tag không còn tồn tại. Hãy làm mới rồi thử lại.'**
  String get tagNoLongerExists;

  /// No description provided for @moodShuffleDisabled.
  ///
  /// In vi, this message translates to:
  /// **'Đã tắt phát ngẫu nhiên theo mood vì không còn tag nào được chọn.'**
  String get moodShuffleDisabled;

  /// No description provided for @repeatOff.
  ///
  /// In vi, this message translates to:
  /// **'Tắt lặp'**
  String get repeatOff;

  /// No description provided for @repeatOnce.
  ///
  /// In vi, this message translates to:
  /// **'Lặp một lần'**
  String get repeatOnce;

  /// No description provided for @repeatForever.
  ///
  /// In vi, this message translates to:
  /// **'Lặp vô hạn'**
  String get repeatForever;

  /// No description provided for @repeatModeChanged.
  ///
  /// In vi, this message translates to:
  /// **'Lặp: {mode}'**
  String repeatModeChanged(String mode);

  /// No description provided for @repeatSaveFailure.
  ///
  /// In vi, this message translates to:
  /// **'Không thể lưu chế độ lặp: {error}'**
  String repeatSaveFailure(String error);

  /// No description provided for @setAsRingtone.
  ///
  /// In vi, this message translates to:
  /// **'Đặt làm nhạc chuông điện thoại'**
  String get setAsRingtone;

  /// No description provided for @setAsAlarm.
  ///
  /// In vi, this message translates to:
  /// **'Đặt làm âm báo thức'**
  String get setAsAlarm;

  /// No description provided for @soundSetAsRingtone.
  ///
  /// In vi, this message translates to:
  /// **'Đã đặt bài hát làm nhạc chuông điện thoại.'**
  String get soundSetAsRingtone;

  /// No description provided for @soundSetAsAlarm.
  ///
  /// In vi, this message translates to:
  /// **'Đã đặt bài hát làm âm báo thức.'**
  String get soundSetAsAlarm;

  /// No description provided for @writeSettingsPermissionRequired.
  ///
  /// In vi, this message translates to:
  /// **'Hãy cho phép NamsApp sửa đổi cài đặt hệ thống rồi thử lại.'**
  String get writeSettingsPermissionRequired;

  /// No description provided for @storagePermissionRequiredForSound.
  ///
  /// In vi, this message translates to:
  /// **'Hãy cấp quyền lưu trữ để sao chép bài hát vào âm thanh hệ thống.'**
  String get storagePermissionRequiredForSound;

  /// No description provided for @songFileUnavailable.
  ///
  /// In vi, this message translates to:
  /// **'Không tìm thấy tệp bài hát.'**
  String get songFileUnavailable;

  /// No description provided for @systemSoundFailure.
  ///
  /// In vi, this message translates to:
  /// **'Không thể đặt âm thanh hệ thống: {error}'**
  String systemSoundFailure(String error);

  /// No description provided for @statistics.
  ///
  /// In vi, this message translates to:
  /// **'Thống kê'**
  String get statistics;

  /// No description provided for @settings.
  ///
  /// In vi, this message translates to:
  /// **'Cài đặt'**
  String get settings;

  /// No description provided for @theme.
  ///
  /// In vi, this message translates to:
  /// **'Chủ đề'**
  String get theme;

  /// No description provided for @system.
  ///
  /// In vi, this message translates to:
  /// **'Theo hệ thống'**
  String get system;

  /// No description provided for @light.
  ///
  /// In vi, this message translates to:
  /// **'Sáng'**
  String get light;

  /// No description provided for @dark.
  ///
  /// In vi, this message translates to:
  /// **'Tối'**
  String get dark;

  /// No description provided for @language.
  ///
  /// In vi, this message translates to:
  /// **'Ngôn ngữ'**
  String get language;

  /// No description provided for @vietnamese.
  ///
  /// In vi, this message translates to:
  /// **'Tiếng Việt'**
  String get vietnamese;

  /// No description provided for @english.
  ///
  /// In vi, this message translates to:
  /// **'English'**
  String get english;

  /// No description provided for @minimumDuration.
  ///
  /// In vi, this message translates to:
  /// **'Độ dài tối thiểu (giây)'**
  String get minimumDuration;

  /// No description provided for @scanDirectories.
  ///
  /// In vi, this message translates to:
  /// **'Thư mục quét bổ sung'**
  String get scanDirectories;

  /// No description provided for @excludedDirectories.
  ///
  /// In vi, this message translates to:
  /// **'Thư mục loại trừ'**
  String get excludedDirectories;

  /// No description provided for @saveAndScan.
  ///
  /// In vi, this message translates to:
  /// **'Lưu và quét lại'**
  String get saveAndScan;

  /// No description provided for @eightD.
  ///
  /// In vi, this message translates to:
  /// **'Hiệu ứng 8D'**
  String get eightD;

  /// No description provided for @rotationPeriod.
  ///
  /// In vi, this message translates to:
  /// **'Chu kỳ quay: {seconds} giây'**
  String rotationPeriod(int seconds);

  /// No description provided for @orbitRadius.
  ///
  /// In vi, this message translates to:
  /// **'Bán kính quỹ đạo: {radius}'**
  String orbitRadius(String radius);

  /// No description provided for @crossfade.
  ///
  /// In vi, this message translates to:
  /// **'Crossfade'**
  String get crossfade;

  /// No description provided for @lyrics.
  ///
  /// In vi, this message translates to:
  /// **'Lời bài hát'**
  String get lyrics;

  /// No description provided for @sleepTimer.
  ///
  /// In vi, this message translates to:
  /// **'Hẹn giờ tắt'**
  String get sleepTimer;

  /// No description provided for @nowPlaying.
  ///
  /// In vi, this message translates to:
  /// **'ĐANG PHÁT'**
  String get nowPlaying;

  /// No description provided for @createPlaylist.
  ///
  /// In vi, this message translates to:
  /// **'Tạo playlist'**
  String get createPlaylist;

  /// No description provided for @addSong.
  ///
  /// In vi, this message translates to:
  /// **'Thêm bài hát'**
  String get addSong;

  /// No description provided for @selectedCount.
  ///
  /// In vi, this message translates to:
  /// **'Đã chọn {count}'**
  String selectedCount(int count);

  /// No description provided for @selectAll.
  ///
  /// In vi, this message translates to:
  /// **'Chọn tất cả'**
  String get selectAll;

  /// No description provided for @deselectAll.
  ///
  /// In vi, this message translates to:
  /// **'Bỏ chọn tất cả'**
  String get deselectAll;

  /// No description provided for @removeSelected.
  ///
  /// In vi, this message translates to:
  /// **'Xóa mục đã chọn'**
  String get removeSelected;

  /// No description provided for @deleteSelectedFromPlaylist.
  ///
  /// In vi, this message translates to:
  /// **'Xóa {count} bài hát đã chọn khỏi playlist?'**
  String deleteSelectedFromPlaylist(int count);

  /// No description provided for @untaggedOnly.
  ///
  /// In vi, this message translates to:
  /// **'Chưa gắn tag'**
  String get untaggedOnly;

  /// No description provided for @addTags.
  ///
  /// In vi, this message translates to:
  /// **'Gắn tag'**
  String get addTags;

  /// No description provided for @removeTags.
  ///
  /// In vi, this message translates to:
  /// **'Gỡ tag'**
  String get removeTags;

  /// No description provided for @bulkTagsApplied.
  ///
  /// In vi, this message translates to:
  /// **'Đã gắn {tagCount} tag cho {songCount} bài.'**
  String bulkTagsApplied(int tagCount, int songCount);

  /// No description provided for @bulkTagsRemoved.
  ///
  /// In vi, this message translates to:
  /// **'Đã gỡ {tagCount} tag khỏi {songCount} bài.'**
  String bulkTagsRemoved(int tagCount, int songCount);

  /// No description provided for @tagOnAllSelectedSongs.
  ///
  /// In vi, this message translates to:
  /// **'Tag đã có trên tất cả bài được chọn'**
  String get tagOnAllSelectedSongs;

  /// No description provided for @tagOnSomeSelectedSongs.
  ///
  /// In vi, this message translates to:
  /// **'Tag đã có trên một số bài được chọn'**
  String get tagOnSomeSelectedSongs;

  /// No description provided for @tagOnNoSelectedSongs.
  ///
  /// In vi, this message translates to:
  /// **'Tag chưa có trên bài nào được chọn'**
  String get tagOnNoSelectedSongs;

  /// No description provided for @apply.
  ///
  /// In vi, this message translates to:
  /// **'Áp dụng'**
  String get apply;

  /// No description provided for @playNext.
  ///
  /// In vi, this message translates to:
  /// **'Phát tiếp theo'**
  String get playNext;

  /// No description provided for @removeFromQueue.
  ///
  /// In vi, this message translates to:
  /// **'Xóa khỏi hàng đợi'**
  String get removeFromQueue;

  /// No description provided for @save.
  ///
  /// In vi, this message translates to:
  /// **'Lưu'**
  String get save;

  /// No description provided for @cancel.
  ///
  /// In vi, this message translates to:
  /// **'Hủy'**
  String get cancel;

  /// No description provided for @unknownArtist.
  ///
  /// In vi, this message translates to:
  /// **'Không rõ nghệ sĩ'**
  String get unknownArtist;

  /// No description provided for @unknownAlbum.
  ///
  /// In vi, this message translates to:
  /// **'Không rõ album'**
  String get unknownAlbum;

  /// No description provided for @scanDevice.
  ///
  /// In vi, this message translates to:
  /// **'Quét nhạc trên thiết bị'**
  String get scanDevice;

  /// No description provided for @turnEightDOn.
  ///
  /// In vi, this message translates to:
  /// **'Bật hiệu ứng 8D'**
  String get turnEightDOn;

  /// No description provided for @turnEightDOff.
  ///
  /// In vi, this message translates to:
  /// **'Tắt hiệu ứng 8D'**
  String get turnEightDOff;

  /// No description provided for @shuffleMode.
  ///
  /// In vi, this message translates to:
  /// **'Chế độ phát ngẫu nhiên'**
  String get shuffleMode;

  /// No description provided for @browseAlbums.
  ///
  /// In vi, this message translates to:
  /// **'Duyệt theo album'**
  String get browseAlbums;

  /// No description provided for @browseArtists.
  ///
  /// In vi, this message translates to:
  /// **'Duyệt theo nghệ sĩ'**
  String get browseArtists;

  /// No description provided for @browseFolders.
  ///
  /// In vi, this message translates to:
  /// **'Duyệt theo thư mục'**
  String get browseFolders;

  /// No description provided for @retry.
  ///
  /// In vi, this message translates to:
  /// **'Thử lại'**
  String get retry;

  /// No description provided for @clearSearch.
  ///
  /// In vi, this message translates to:
  /// **'Xóa tìm kiếm'**
  String get clearSearch;

  /// No description provided for @todayMoods.
  ///
  /// In vi, this message translates to:
  /// **'Hôm nay: {moods}'**
  String todayMoods(String moods);

  /// No description provided for @playbackMode.
  ///
  /// In vi, this message translates to:
  /// **'Chế độ phát'**
  String get playbackMode;

  /// No description provided for @inOrder.
  ///
  /// In vi, this message translates to:
  /// **'Theo danh sách'**
  String get inOrder;

  /// No description provided for @inOrderDescription.
  ///
  /// In vi, this message translates to:
  /// **'Phát tuần tự từ thư viện.'**
  String get inOrderDescription;

  /// No description provided for @uniformShuffle.
  ///
  /// In vi, this message translates to:
  /// **'Ngẫu nhiên đồng đều'**
  String get uniformShuffle;

  /// No description provided for @uniformShuffleDescription.
  ///
  /// In vi, this message translates to:
  /// **'Xáo trộn Fisher–Yates, phát hết lượt.'**
  String get uniformShuffleDescription;

  /// No description provided for @leastPlayedShuffle.
  ///
  /// In vi, this message translates to:
  /// **'Ưu tiên bài ít nghe'**
  String get leastPlayedShuffle;

  /// No description provided for @leastPlayedDescription.
  ///
  /// In vi, this message translates to:
  /// **'Bài có play_count thấp được ưu tiên.'**
  String get leastPlayedDescription;

  /// No description provided for @byMood.
  ///
  /// In vi, this message translates to:
  /// **'Theo tâm trạng'**
  String get byMood;

  /// No description provided for @playSelectedMood.
  ///
  /// In vi, this message translates to:
  /// **'Phát theo mood đã chọn'**
  String get playSelectedMood;

  /// No description provided for @invalidSelection.
  ///
  /// In vi, this message translates to:
  /// **'Lựa chọn không hợp lệ'**
  String get invalidSelection;

  /// No description provided for @moodCheckIn.
  ///
  /// In vi, this message translates to:
  /// **'Hôm nay bạn thấy thế nào?'**
  String get moodCheckIn;

  /// No description provided for @moodCheckInHint.
  ///
  /// In vi, this message translates to:
  /// **'Chọn mood để tìm những bài hát phù hợp.'**
  String get moodCheckInHint;

  /// No description provided for @showAllMoods.
  ///
  /// In vi, this message translates to:
  /// **'Xem tất cả mood'**
  String get showAllMoods;

  /// No description provided for @showSongs.
  ///
  /// In vi, this message translates to:
  /// **'Xem bài hát'**
  String get showSongs;

  /// No description provided for @songOptions.
  ///
  /// In vi, this message translates to:
  /// **'Tùy chọn bài hát'**
  String get songOptions;

  /// No description provided for @addToPlaylist.
  ///
  /// In vi, this message translates to:
  /// **'Thêm vào playlist'**
  String get addToPlaylist;

  /// No description provided for @editMood.
  ///
  /// In vi, this message translates to:
  /// **'Gắn hoặc sửa mood'**
  String get editMood;

  /// No description provided for @removeFavorite.
  ///
  /// In vi, this message translates to:
  /// **'Bỏ yêu thích'**
  String get removeFavorite;

  /// No description provided for @addFavorite.
  ///
  /// In vi, this message translates to:
  /// **'Yêu thích'**
  String get addFavorite;

  /// No description provided for @unknown.
  ///
  /// In vi, this message translates to:
  /// **'Không rõ'**
  String get unknown;

  /// No description provided for @songCount.
  ///
  /// In vi, this message translates to:
  /// **'{count} bài hát'**
  String songCount(int count);

  /// No description provided for @moodForSong.
  ///
  /// In vi, this message translates to:
  /// **'Mood · {title}'**
  String moodForSong(String title);

  /// No description provided for @rescanDevice.
  ///
  /// In vi, this message translates to:
  /// **'Quét lại thiết bị'**
  String get rescanDevice;

  /// No description provided for @queuePlay.
  ///
  /// In vi, this message translates to:
  /// **'Phát hàng đợi'**
  String get queuePlay;

  /// No description provided for @queueEmpty.
  ///
  /// In vi, this message translates to:
  /// **'Hàng đợi đang trống'**
  String get queueEmpty;

  /// No description provided for @createPlaylistNew.
  ///
  /// In vi, this message translates to:
  /// **'Tạo playlist mới'**
  String get createPlaylistNew;

  /// No description provided for @noPlaylists.
  ///
  /// In vi, this message translates to:
  /// **'Chưa có playlist nào'**
  String get noPlaylists;

  /// No description provided for @playlistEmptyPrompt.
  ///
  /// In vi, this message translates to:
  /// **'Tạo playlist để lưu các bài yêu thích.'**
  String get playlistEmptyPrompt;

  /// No description provided for @rename.
  ///
  /// In vi, this message translates to:
  /// **'Đổi tên'**
  String get rename;

  /// No description provided for @delete.
  ///
  /// In vi, this message translates to:
  /// **'Xóa'**
  String get delete;

  /// No description provided for @playlistEmpty.
  ///
  /// In vi, this message translates to:
  /// **'Playlist chưa có bài hát'**
  String get playlistEmpty;

  /// No description provided for @removeFromPlaylist.
  ///
  /// In vi, this message translates to:
  /// **'Xóa khỏi playlist'**
  String get removeFromPlaylist;

  /// No description provided for @playlistName.
  ///
  /// In vi, this message translates to:
  /// **'Tên playlist'**
  String get playlistName;

  /// No description provided for @statisticsTitle.
  ///
  /// In vi, this message translates to:
  /// **'Thống kê nghe nhạc'**
  String get statisticsTitle;

  /// No description provided for @playCountUpdateFailure.
  ///
  /// In vi, this message translates to:
  /// **'Không thể cập nhật lượt nghe: {error}'**
  String playCountUpdateFailure(String error);

  /// No description provided for @songViews.
  ///
  /// In vi, this message translates to:
  /// **'{count} lượt nghe'**
  String songViews(int count);

  /// No description provided for @topSongs.
  ///
  /// In vi, this message translates to:
  /// **'Bài hát nghe nhiều'**
  String get topSongs;

  /// No description provided for @noListeningData.
  ///
  /// In vi, this message translates to:
  /// **'Chưa có dữ liệu nghe nhạc'**
  String get noListeningData;

  /// No description provided for @byDay.
  ///
  /// In vi, this message translates to:
  /// **'Theo ngày'**
  String get byDay;

  /// No description provided for @noDailyData.
  ///
  /// In vi, this message translates to:
  /// **'Chưa có dữ liệu theo ngày'**
  String get noDailyData;

  /// No description provided for @playCountDuration.
  ///
  /// In vi, this message translates to:
  /// **'{plays} lượt nghe · {duration}'**
  String playCountDuration(int plays, String duration);

  /// No description provided for @dailyListeningMood.
  ///
  /// In vi, this message translates to:
  /// **'{duration} nghe · Mood: {mood}'**
  String dailyListeningMood(String duration, String mood);

  /// No description provided for @hoursMinutes.
  ///
  /// In vi, this message translates to:
  /// **'{hours} giờ {minutes} phút'**
  String hoursMinutes(int hours, int minutes);

  /// No description provided for @lyricsReadError.
  ///
  /// In vi, this message translates to:
  /// **'Không thể đọc lời bài hát.'**
  String get lyricsReadError;

  /// No description provided for @lyricsNotFound.
  ///
  /// In vi, this message translates to:
  /// **'Không tìm thấy lời bài hát.'**
  String get lyricsNotFound;

  /// No description provided for @noSongSelected.
  ///
  /// In vi, this message translates to:
  /// **'Chưa chọn bài hát'**
  String get noSongSelected;

  /// No description provided for @embeddedLyricsUnavailable.
  ///
  /// In vi, this message translates to:
  /// **'Không thể đọc tệp lời bài hát.'**
  String get embeddedLyricsUnavailable;

  /// No description provided for @timer15Minutes.
  ///
  /// In vi, this message translates to:
  /// **'15 phút'**
  String get timer15Minutes;

  /// No description provided for @timer30Minutes.
  ///
  /// In vi, this message translates to:
  /// **'30 phút'**
  String get timer30Minutes;

  /// No description provided for @timer60Minutes.
  ///
  /// In vi, this message translates to:
  /// **'60 phút'**
  String get timer60Minutes;

  /// No description provided for @atTrackEnd.
  ///
  /// In vi, this message translates to:
  /// **'Khi kết thúc bài hát'**
  String get atTrackEnd;

  /// No description provided for @cancelTimer.
  ///
  /// In vi, this message translates to:
  /// **'Hủy hẹn giờ'**
  String get cancelTimer;

  /// No description provided for @librarySection.
  ///
  /// In vi, this message translates to:
  /// **'Thư viện'**
  String get librarySection;

  /// No description provided for @minimumDurationHelp.
  ///
  /// In vi, this message translates to:
  /// **'Mặc định 30 giây; đặt 0 để nhận mọi độ dài.'**
  String get minimumDurationHelp;

  /// No description provided for @directoryLinesHelp.
  ///
  /// In vi, this message translates to:
  /// **'Mỗi lần quét, NamsApp tìm nhạc trên toàn bộ bộ nhớ được Android cho phép. Có thể thêm đường dẫn thư mục để tìm nhạc Android chưa lập chỉ mục.'**
  String get directoryLinesHelp;

  /// No description provided for @excludedLinesHelp.
  ///
  /// In vi, this message translates to:
  /// **'Mỗi dòng là một đường dẫn cần bỏ qua.'**
  String get excludedLinesHelp;

  /// No description provided for @savedAndScanned.
  ///
  /// In vi, this message translates to:
  /// **'Đã lưu và quét thư viện.'**
  String get savedAndScanned;

  /// No description provided for @audioSection.
  ///
  /// In vi, this message translates to:
  /// **'Âm thanh'**
  String get audioSection;

  /// No description provided for @off.
  ///
  /// In vi, this message translates to:
  /// **'Tắt'**
  String get off;

  /// No description provided for @seconds.
  ///
  /// In vi, this message translates to:
  /// **'{count} giây'**
  String seconds(int count);

  /// No description provided for @soloudFormats.
  ///
  /// In vi, this message translates to:
  /// **'SoLoud hỗ trợ MP3, FLAC, OGG và WAV. M4A chưa được bật vì decoder của phiên bản hiện tại không công bố hỗ trợ.'**
  String get soloudFormats;

  /// No description provided for @minimumDurationError.
  ///
  /// In vi, this message translates to:
  /// **'Độ dài tối thiểu phải từ 0 đến 3600 giây.'**
  String get minimumDurationError;

  /// No description provided for @scanDirectoryRequired.
  ///
  /// In vi, this message translates to:
  /// **'Cần nhập ít nhất một thư mục quét.'**
  String get scanDirectoryRequired;

  /// No description provided for @saveSettingsError.
  ///
  /// In vi, this message translates to:
  /// **'Không thể lưu cài đặt: {error}'**
  String saveSettingsError(String error);

  /// No description provided for @playlistCreatedDefault.
  ///
  /// In vi, this message translates to:
  /// **'Playlist mới'**
  String get playlistCreatedDefault;

  /// No description provided for @playlistAddedCount.
  ///
  /// In vi, this message translates to:
  /// **'{count} bài hát'**
  String playlistAddedCount(Object count);

  /// No description provided for @emptyAllSongs.
  ///
  /// In vi, this message translates to:
  /// **'Chưa có bài hát ngoại tuyến.'**
  String get emptyAllSongs;

  /// No description provided for @emptyFavorites.
  ///
  /// In vi, this message translates to:
  /// **'Chưa có bài hát yêu thích.'**
  String get emptyFavorites;

  /// No description provided for @emptyMostPlayed.
  ///
  /// In vi, this message translates to:
  /// **'Chưa có bài nào được phát.'**
  String get emptyMostPlayed;

  /// No description provided for @emptyMoods.
  ///
  /// In vi, this message translates to:
  /// **'Chưa có bài phù hợp. Hãy gắn mood bằng nút thẻ bên cạnh bài hát trong mục Tất cả.'**
  String get emptyMoods;

  /// No description provided for @emptyFolders.
  ///
  /// In vi, this message translates to:
  /// **'Chưa tìm thấy bài hát trong thiết bị.'**
  String get emptyFolders;

  /// No description provided for @emptyAlbums.
  ///
  /// In vi, this message translates to:
  /// **'Chưa tìm thấy album.'**
  String get emptyAlbums;

  /// No description provided for @emptyArtists.
  ///
  /// In vi, this message translates to:
  /// **'Chưa tìm thấy nghệ sĩ.'**
  String get emptyArtists;

  /// No description provided for @loadingLibrary.
  ///
  /// In vi, this message translates to:
  /// **'Đang tải thư viện…'**
  String get loadingLibrary;

  /// No description provided for @moodCheckInTitle.
  ///
  /// In vi, this message translates to:
  /// **'Hôm nay bạn thấy thế nào?'**
  String get moodCheckInTitle;

  /// No description provided for @spatialAudioDescription.
  ///
  /// In vi, this message translates to:
  /// **'Âm thanh 3D SoLoud: nguồn âm quay quanh vị trí người nghe.'**
  String get spatialAudioDescription;

  /// No description provided for @unknownTitle.
  ///
  /// In vi, this message translates to:
  /// **'Không rõ tên bài'**
  String get unknownTitle;

  /// No description provided for @renamePlaylistTitle.
  ///
  /// In vi, this message translates to:
  /// **'Đổi tên playlist'**
  String get renamePlaylistTitle;

  /// No description provided for @cannotPlay.
  ///
  /// In vi, this message translates to:
  /// **'Không thể phát \"{title}\": {error}'**
  String cannotPlay(String title, String error);

  /// No description provided for @sleepTimerFailure.
  ///
  /// In vi, this message translates to:
  /// **'Không thể hoàn tất hẹn giờ tắt: {error}'**
  String sleepTimerFailure(String error);

  /// No description provided for @audioFocusFailure.
  ///
  /// In vi, this message translates to:
  /// **'Lỗi xử lý quyền ưu tiên âm thanh: {error}'**
  String audioFocusFailure(String error);

  /// No description provided for @audioFocusDenied.
  ///
  /// In vi, this message translates to:
  /// **'Không thể lấy quyền ưu tiên âm thanh.'**
  String get audioFocusDenied;

  /// No description provided for @audioStartupFailure.
  ///
  /// In vi, this message translates to:
  /// **'Không thể khởi động âm thanh: {error}'**
  String audioStartupFailure(String error);

  /// No description provided for @databaseOpenFailure.
  ///
  /// In vi, this message translates to:
  /// **'Không thể mở cơ sở dữ liệu: {error}'**
  String databaseOpenFailure(String error);

  /// No description provided for @playerStateSaveFailure.
  ///
  /// In vi, this message translates to:
  /// **'Không thể lưu trạng thái phát: {error}'**
  String playerStateSaveFailure(String error);

  /// No description provided for @outputProfile.
  ///
  /// In vi, this message translates to:
  /// **'Hồ sơ đầu ra'**
  String get outputProfile;

  /// No description provided for @outputProfileAuto.
  ///
  /// In vi, this message translates to:
  /// **'Tự động'**
  String get outputProfileAuto;

  /// No description provided for @outputProfileHeadphones.
  ///
  /// In vi, this message translates to:
  /// **'Tai nghe'**
  String get outputProfileHeadphones;

  /// No description provided for @outputProfileCar.
  ///
  /// In vi, this message translates to:
  /// **'Ô tô'**
  String get outputProfileCar;

  /// No description provided for @outputProfileSpeaker.
  ///
  /// In vi, this message translates to:
  /// **'Loa'**
  String get outputProfileSpeaker;

  /// No description provided for @carMode.
  ///
  /// In vi, this message translates to:
  /// **'Chế độ xe'**
  String get carMode;

  /// No description provided for @carSeatPosition.
  ///
  /// In vi, this message translates to:
  /// **'Vị trí ngồi'**
  String get carSeatPosition;

  /// No description provided for @carSeatCenter.
  ///
  /// In vi, this message translates to:
  /// **'Giữa'**
  String get carSeatCenter;

  /// No description provided for @carSeatDriver.
  ///
  /// In vi, this message translates to:
  /// **'Ghế lái'**
  String get carSeatDriver;

  /// No description provided for @carSeatPassenger.
  ///
  /// In vi, this message translates to:
  /// **'Ghế phụ'**
  String get carSeatPassenger;

  /// No description provided for @animatedBackground.
  ///
  /// In vi, this message translates to:
  /// **'Hiệu ứng nền động'**
  String get animatedBackground;

  /// No description provided for @leastPlayedException.
  ///
  /// In vi, this message translates to:
  /// **'Ngoại lệ'**
  String get leastPlayedException;

  /// No description provided for @leastPlayedExceptionOn.
  ///
  /// In vi, this message translates to:
  /// **'Bài này là Ngoại lệ: trọng số không đổi theo lượt nghe.'**
  String get leastPlayedExceptionOn;

  /// No description provided for @leastPlayedExceptionOff.
  ///
  /// In vi, this message translates to:
  /// **'Đánh dấu Ngoại lệ để trọng số không đổi theo lượt nghe.'**
  String get leastPlayedExceptionOff;

  /// No description provided for @leastPlayedChance.
  ///
  /// In vi, this message translates to:
  /// **'Tỷ lệ chọn {percentage}'**
  String leastPlayedChance(String percentage);

  /// No description provided for @eightDStatus.
  ///
  /// In vi, this message translates to:
  /// **'8D · {status}'**
  String eightDStatus(Object status);

  /// No description provided for @eightDTuning.
  ///
  /// In vi, this message translates to:
  /// **'Tinh chỉnh xoay 8D'**
  String get eightDTuning;

  /// No description provided for @orbitSpeed.
  ///
  /// In vi, this message translates to:
  /// **'Chu kỳ xoay'**
  String get orbitSpeed;

  /// No description provided for @spaceLabel.
  ///
  /// In vi, this message translates to:
  /// **'SPACE'**
  String get spaceLabel;

  /// No description provided for @spaceTuning.
  ///
  /// In vi, this message translates to:
  /// **'Tinh chỉnh sân khấu SPACE'**
  String get spaceTuning;

  /// No description provided for @spacePresetStatus.
  ///
  /// In vi, this message translates to:
  /// **'SPACE · {preset}'**
  String spacePresetStatus(Object preset);

  /// No description provided for @turnLiveSpaceOn.
  ///
  /// In vi, this message translates to:
  /// **'Bật hiệu ứng sân khấu'**
  String get turnLiveSpaceOn;

  /// No description provided for @turnLiveSpaceOff.
  ///
  /// In vi, this message translates to:
  /// **'Tắt hiệu ứng sân khấu'**
  String get turnLiveSpaceOff;

  /// No description provided for @quickSpaceTuning.
  ///
  /// In vi, this message translates to:
  /// **'Tinh chỉnh không gian'**
  String get quickSpaceTuning;

  /// No description provided for @spaceOutputProfile.
  ///
  /// In vi, this message translates to:
  /// **'Thiết bị đầu ra'**
  String get spaceOutputProfile;

  /// No description provided for @spacePattern.
  ///
  /// In vi, this message translates to:
  /// **'Quỹ đạo không gian'**
  String get spacePattern;

  /// No description provided for @spaceLivePreset.
  ///
  /// In vi, this message translates to:
  /// **'Không gian biểu diễn'**
  String get spaceLivePreset;

  /// No description provided for @spaceLiveSpeed.
  ///
  /// In vi, this message translates to:
  /// **'Tốc độ & cao độ'**
  String get spaceLiveSpeed;

  /// No description provided for @spaceLiveSlowedReverb.
  ///
  /// In vi, this message translates to:
  /// **'Chậm + âm vang'**
  String get spaceLiveSlowedReverb;

  /// No description provided for @spaceLiveNightcore.
  ///
  /// In vi, this message translates to:
  /// **'Nightcore'**
  String get spaceLiveNightcore;

  /// No description provided for @spaceLiveSlowedShort.
  ///
  /// In vi, this message translates to:
  /// **'Chậm'**
  String get spaceLiveSlowedShort;

  /// No description provided for @spaceLiveSpeedReset.
  ///
  /// In vi, this message translates to:
  /// **'Đặt lại 1.00x'**
  String get spaceLiveSpeedReset;

  /// No description provided for @spaceWidth.
  ///
  /// In vi, this message translates to:
  /// **'Độ rộng không gian'**
  String get spaceWidth;

  /// No description provided for @spaceLiveWidth.
  ///
  /// In vi, this message translates to:
  /// **'Độ rộng sân khấu'**
  String get spaceLiveWidth;

  /// No description provided for @spaceLiveDepth.
  ///
  /// In vi, this message translates to:
  /// **'Chiều sâu phòng'**
  String get spaceLiveDepth;

  /// No description provided for @spaceLiveUnderwaterDepth.
  ///
  /// In vi, this message translates to:
  /// **'Độ sâu dưới nước'**
  String get spaceLiveUnderwaterDepth;

  /// No description provided for @spaceWarmth.
  ///
  /// In vi, this message translates to:
  /// **'Độ ấm'**
  String get spaceWarmth;

  /// No description provided for @spaceTwsSynergy.
  ///
  /// In vi, this message translates to:
  /// **'TWS · JBL Synergy'**
  String get spaceTwsSynergy;

  /// No description provided for @spaceLiveLabel.
  ///
  /// In vi, this message translates to:
  /// **'SPACE · Sân khấu'**
  String get spaceLiveLabel;

  /// No description provided for @spaceLiveDescription.
  ///
  /// In vi, this message translates to:
  /// **'Sân khấu cố định phía trước với âm vang phòng hoặc âm sắc bị bịt như dưới nước. Không xoay và không tách nhạc cụ khỏi bản phối.'**
  String get spaceLiveDescription;

  /// No description provided for @spaceProfileStatus.
  ///
  /// In vi, this message translates to:
  /// **'SPACE · {profile}'**
  String spaceProfileStatus(Object profile);

  /// No description provided for @spacePatternOrbit.
  ///
  /// In vi, this message translates to:
  /// **'Quỹ đạo'**
  String get spacePatternOrbit;

  /// No description provided for @spacePatternDome.
  ///
  /// In vi, this message translates to:
  /// **'Vòm'**
  String get spacePatternDome;

  /// No description provided for @spacePatternFigureEight.
  ///
  /// In vi, this message translates to:
  /// **'Hình số 8'**
  String get spacePatternFigureEight;

  /// No description provided for @spacePatternSway.
  ///
  /// In vi, this message translates to:
  /// **'Đung đưa'**
  String get spacePatternSway;

  /// No description provided for @spacePatternStudioStage.
  ///
  /// In vi, this message translates to:
  /// **'Sân khấu'**
  String get spacePatternStudioStage;

  /// No description provided for @spaceLiveSmallClub.
  ///
  /// In vi, this message translates to:
  /// **'Club nhỏ'**
  String get spaceLiveSmallClub;

  /// No description provided for @spaceLiveHall.
  ///
  /// In vi, this message translates to:
  /// **'Hội trường live'**
  String get spaceLiveHall;

  /// No description provided for @spaceLiveOpenStage.
  ///
  /// In vi, this message translates to:
  /// **'Sân khấu mở'**
  String get spaceLiveOpenStage;

  /// No description provided for @spaceLiveUnderwater.
  ///
  /// In vi, this message translates to:
  /// **'Dưới nước'**
  String get spaceLiveUnderwater;

  /// No description provided for @quickSpaceSaveFailed.
  ///
  /// In vi, this message translates to:
  /// **'Không thể lưu tinh chỉnh không gian.'**
  String get quickSpaceSaveFailed;

  /// No description provided for @songSpatialPresetSaveTooltip.
  ///
  /// In vi, this message translates to:
  /// **'Mở NamsIdea để chỉnh không gian, tốc độ và cao độ'**
  String get songSpatialPresetSaveTooltip;

  /// No description provided for @songSpatialPresetSavedTooltip.
  ///
  /// In vi, this message translates to:
  /// **'Chỉnh cấu hình NamsIdea đã lưu'**
  String get songSpatialPresetSavedTooltip;

  /// No description provided for @songSpatialPresetSaved.
  ///
  /// In vi, this message translates to:
  /// **'Đã lưu cấu hình không gian cho {song}.'**
  String songSpatialPresetSaved(Object song);

  /// No description provided for @songSpatialPresetCleared.
  ///
  /// In vi, this message translates to:
  /// **'Đã xóa cấu hình riêng của {song}.'**
  String songSpatialPresetCleared(Object song);

  /// No description provided for @songSpatialPresetClearTitle.
  ///
  /// In vi, this message translates to:
  /// **'Xóa cấu hình không gian riêng?'**
  String get songSpatialPresetClearTitle;

  /// No description provided for @songSpatialPresetClearConfirmation.
  ///
  /// In vi, this message translates to:
  /// **'{song} sẽ dùng cấu hình không gian mặc định của ứng dụng.'**
  String songSpatialPresetClearConfirmation(Object song);

  /// No description provided for @songSpatialPresetRemoveAction.
  ///
  /// In vi, this message translates to:
  /// **'Xóa'**
  String get songSpatialPresetRemoveAction;

  /// No description provided for @songSpatialPresetSaveFailure.
  ///
  /// In vi, this message translates to:
  /// **'Không thể lưu cấu hình không gian riêng: {error}'**
  String songSpatialPresetSaveFailure(Object error);

  /// No description provided for @leastPlayedMoodShuffle.
  ///
  /// In vi, this message translates to:
  /// **'Ưu tiên bài ít nghe theo tag'**
  String get leastPlayedMoodShuffle;

  /// No description provided for @leastPlayedMoodDescription.
  ///
  /// In vi, this message translates to:
  /// **'Chỉ phát bài có tag đã chọn và chưa vượt ngưỡng lượt nghe.'**
  String get leastPlayedMoodDescription;

  /// No description provided for @blockedLeastPlayedTitle.
  ///
  /// In vi, this message translates to:
  /// **'Bài vượt ngưỡng lượt nghe'**
  String get blockedLeastPlayedTitle;

  /// No description provided for @lowestLeastPlayedTitle.
  ///
  /// In vi, this message translates to:
  /// **'Bài ít nghe nhất'**
  String get lowestLeastPlayedTitle;

  /// No description provided for @leastPlayedExceptionsTitle.
  ///
  /// In vi, this message translates to:
  /// **'Ngoại lệ lượt nghe'**
  String get leastPlayedExceptionsTitle;

  /// No description provided for @disableSelectedExceptions.
  ///
  /// In vi, this message translates to:
  /// **'Tắt ngoại lệ đã chọn'**
  String get disableSelectedExceptions;

  /// No description provided for @exceptionsDisabled.
  ///
  /// In vi, this message translates to:
  /// **'Đã tắt ngoại lệ cho {count} bài.'**
  String exceptionsDisabled(int count);

  /// No description provided for @leastPlayedExceptionUpdateFailure.
  ///
  /// In vi, this message translates to:
  /// **'Không thể cập nhật ngoại lệ: {error}'**
  String leastPlayedExceptionUpdateFailure(String error);

  /// No description provided for @leastPlayedViewBounds.
  ///
  /// In vi, this message translates to:
  /// **'Lượt nghe: {minViews}–{maxViews}; ngưỡng: {threshold}.'**
  String leastPlayedViewBounds(int minViews, int maxViews, int threshold);

  /// No description provided for @noBlockedLeastPlayedSongs.
  ///
  /// In vi, this message translates to:
  /// **'Không có bài nào vượt ngưỡng lượt nghe.'**
  String get noBlockedLeastPlayedSongs;

  /// No description provided for @noLeastPlayedExceptions.
  ///
  /// In vi, this message translates to:
  /// **'Chưa có bài nào được đánh dấu ngoại lệ.'**
  String get noLeastPlayedExceptions;

  /// No description provided for @noLowestLeastPlayedSongs.
  ///
  /// In vi, this message translates to:
  /// **'Không có bài nào trong nhóm ít nghe nhất.'**
  String get noLowestLeastPlayedSongs;

  /// No description provided for @noPlayCountChanges.
  ///
  /// In vi, this message translates to:
  /// **'Không có bài nào thay đổi.'**
  String get noPlayCountChanges;

  /// No description provided for @noSongMeetsCondition.
  ///
  /// In vi, this message translates to:
  /// **'Không có bài hát nào thỏa điều kiện.'**
  String get noSongMeetsCondition;

  /// No description provided for @releaseLeastPlayedSong.
  ///
  /// In vi, this message translates to:
  /// **'Mở khóa bài hát'**
  String get releaseLeastPlayedSong;

  /// No description provided for @releaseSelectedLeastPlayedSongs.
  ///
  /// In vi, this message translates to:
  /// **'Mở khóa bài đã chọn'**
  String get releaseSelectedLeastPlayedSongs;

  /// No description provided for @releasedLeastPlayedSongs.
  ///
  /// In vi, this message translates to:
  /// **'Đã mở khóa {count} bài.'**
  String releasedLeastPlayedSongs(int count);

  /// No description provided for @rescueLeastPlayedSong.
  ///
  /// In vi, this message translates to:
  /// **'Cứu bài hát'**
  String get rescueLeastPlayedSong;

  /// No description provided for @rescueSelectedLeastPlayedSongs.
  ///
  /// In vi, this message translates to:
  /// **'Cứu bài đã chọn'**
  String get rescueSelectedLeastPlayedSongs;

  /// No description provided for @rescuedLeastPlayedSongs.
  ///
  /// In vi, this message translates to:
  /// **'Đã cứu {count} bài.'**
  String rescuedLeastPlayedSongs(int count);

  /// No description provided for @selectSongs.
  ///
  /// In vi, this message translates to:
  /// **'Chọn bài hát'**
  String get selectSongs;

  /// No description provided for @spaceLivePitchDistort.
  ///
  /// In vi, this message translates to:
  /// **'Thay đổi cao độ'**
  String get spaceLivePitchDistort;

  /// No description provided for @spaceLivePitchHint.
  ///
  /// In vi, this message translates to:
  /// **'Cao độ thay đổi theo tốc độ phát.'**
  String get spaceLivePitchHint;

  /// No description provided for @spaceLivePitchNeutralHint.
  ///
  /// In vi, this message translates to:
  /// **'Cao độ ở mức bình thường tại tốc độ 1×.'**
  String get spaceLivePitchNeutralHint;

  /// No description provided for @spaceLivePitchPreserve.
  ///
  /// In vi, this message translates to:
  /// **'Giữ cao độ'**
  String get spaceLivePitchPreserve;

  /// No description provided for @spaceLiveTone.
  ///
  /// In vi, this message translates to:
  /// **'Màu âm'**
  String get spaceLiveTone;

  /// No description provided for @spaceToneAcoustic.
  ///
  /// In vi, this message translates to:
  /// **'Acoustic'**
  String get spaceToneAcoustic;

  /// No description provided for @spaceToneBalanced.
  ///
  /// In vi, this message translates to:
  /// **'Cân bằng'**
  String get spaceToneBalanced;

  /// No description provided for @spaceToneBassBoost.
  ///
  /// In vi, this message translates to:
  /// **'Tăng bass'**
  String get spaceToneBassBoost;

  /// No description provided for @namsIdea.
  ///
  /// In vi, this message translates to:
  /// **'NamsIdea'**
  String get namsIdea;

  /// No description provided for @namsIdeaTimeline.
  ///
  /// In vi, this message translates to:
  /// **'Timeline phân đoạn'**
  String get namsIdeaTimeline;

  /// No description provided for @namsIdeaAddSegment.
  ///
  /// In vi, this message translates to:
  /// **'Thêm khúc tại vị trí đang phát'**
  String get namsIdeaAddSegment;

  /// No description provided for @namsIdeaApplyWholeSong.
  ///
  /// In vi, this message translates to:
  /// **'Áp dụng cho cả bài'**
  String get namsIdeaApplyWholeSong;

  /// No description provided for @namsIdeaSegmentSettings.
  ///
  /// In vi, this message translates to:
  /// **'Cấu hình phân đoạn'**
  String get namsIdeaSegmentSettings;

  /// No description provided for @namsIdeaWholeSong.
  ///
  /// In vi, this message translates to:
  /// **'Cấu hình cả bài'**
  String get namsIdeaWholeSong;

  /// No description provided for @namsIdeaFrom.
  ///
  /// In vi, this message translates to:
  /// **'Từ'**
  String get namsIdeaFrom;

  /// No description provided for @namsIdeaTo.
  ///
  /// In vi, this message translates to:
  /// **'Đến'**
  String get namsIdeaTo;

  /// No description provided for @namsIdeaSetStart.
  ///
  /// In vi, this message translates to:
  /// **'Lấy mốc bắt đầu'**
  String get namsIdeaSetStart;

  /// No description provided for @namsIdeaSetEnd.
  ///
  /// In vi, this message translates to:
  /// **'Lấy mốc kết thúc'**
  String get namsIdeaSetEnd;

  /// No description provided for @namsIdeaEndOfSong.
  ///
  /// In vi, this message translates to:
  /// **'Hết bài'**
  String get namsIdeaEndOfSong;

  /// No description provided for @namsIdeaDeleteSegment.
  ///
  /// In vi, this message translates to:
  /// **'Xóa phân đoạn'**
  String get namsIdeaDeleteSegment;

  /// No description provided for @namsIdeaPitch.
  ///
  /// In vi, this message translates to:
  /// **'Cao độ'**
  String get namsIdeaPitch;

  /// No description provided for @namsIdeaPreview.
  ///
  /// In vi, this message translates to:
  /// **'Nghe thử'**
  String get namsIdeaPreview;

  /// No description provided for @namsIdeaOriginalPitch.
  ///
  /// In vi, this message translates to:
  /// **'Gốc'**
  String get namsIdeaOriginalPitch;

  /// No description provided for @namsIdeaResetPitch.
  ///
  /// In vi, this message translates to:
  /// **'Đặt lại 0 st'**
  String get namsIdeaResetPitch;

  /// No description provided for @namsIdeaSpeed.
  ///
  /// In vi, this message translates to:
  /// **'Tốc độ phát'**
  String get namsIdeaSpeed;

  /// No description provided for @namsIdeaResetSpeed.
  ///
  /// In vi, this message translates to:
  /// **'Đặt lại 1.00x'**
  String get namsIdeaResetSpeed;

  /// No description provided for @namsIdeaSpatialMode.
  ///
  /// In vi, this message translates to:
  /// **'Chế độ không gian'**
  String get namsIdeaSpatialMode;

  /// No description provided for @namsIdeaRoom.
  ///
  /// In vi, this message translates to:
  /// **'Phòng'**
  String get namsIdeaRoom;

  /// No description provided for @namsIdeaPreviewFailure.
  ///
  /// In vi, this message translates to:
  /// **'Không thể áp dụng thử cấu hình âm thanh.'**
  String get namsIdeaPreviewFailure;

  /// No description provided for @play.
  ///
  /// In vi, this message translates to:
  /// **'Phát'**
  String get play;

  /// No description provided for @pause.
  ///
  /// In vi, this message translates to:
  /// **'Tạm dừng'**
  String get pause;

  /// No description provided for @undo.
  ///
  /// In vi, this message translates to:
  /// **'Hoàn tác'**
  String get undo;

  /// No description provided for @leastPlayedMaxGapTitle.
  ///
  /// In vi, this message translates to:
  /// **'Ngưỡng hợp lệ ít nghe (min + {gap})'**
  String leastPlayedMaxGapTitle(int gap);

  /// No description provided for @leastPlayedMaxGapHelp.
  ///
  /// In vi, this message translates to:
  /// **'Bài hát có lượt nghe <= thấp nhất + {gap} sẽ được tham gia trộn Ít nghe nhất (mặc định: 4).'**
  String leastPlayedMaxGapHelp(int gap);

  /// No description provided for @leastPlayedImbalanceTitle.
  ///
  /// In vi, this message translates to:
  /// **'Mất cân bằng lượt nghe'**
  String get leastPlayedImbalanceTitle;

  /// No description provided for @leastPlayedImbalanceMessage.
  ///
  /// In vi, this message translates to:
  /// **'Chỉ còn duy nhất bài \"{title}\" hợp lệ ({blockedCount} bài khác đều vượt ngưỡng {threshold} lượt nghe). Bạn có muốn cứu bài này để khôi phục cân bằng không?'**
  String leastPlayedImbalanceMessage(
      String title, int blockedCount, int threshold);

  /// No description provided for @leastPlayedImbalanceRescueAction.
  ///
  /// In vi, this message translates to:
  /// **'Cứu bài này'**
  String get leastPlayedImbalanceRescueAction;

  /// No description provided for @leastPlayedImbalanceLaterAction.
  ///
  /// In vi, this message translates to:
  /// **'Để sau'**
  String get leastPlayedImbalanceLaterAction;

  /// No description provided for @tagEffectiveViews.
  ///
  /// In vi, this message translates to:
  /// **'{effective} lượt trong tag (tổng {total})'**
  String tagEffectiveViews(int effective, int total);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'vi'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'vi':
      return AppLocalizationsVi();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
