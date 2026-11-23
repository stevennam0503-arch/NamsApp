import 'package:flutter/foundation.dart';

import 'shuffle_mode.dart';

@immutable
class PlayerState {
  const PlayerState({
    required this.currentSongId,
    required this.positionMs,
    required this.queueSongIds,
    required this.shuffleMode,
    required this.selectedMoods,
    required this.isEightDEnabled,
    this.isLiveSpaceEnabled = false,
    this.playCountCounted = false,
    this.playCountAccumulatedMs = 0,
    this.pendingListenMs = 0,
    this.queueIndex = -1,
    this.cycleSongIds = const [],
  });

  final int? currentSongId;
  final int positionMs;
  final List<int> queueSongIds;
  final ShuffleMode shuffleMode;
  final Set<String> selectedMoods;
  final bool isEightDEnabled;
  final bool isLiveSpaceEnabled;
  final bool playCountCounted;
  final int playCountAccumulatedMs;
  final int pendingListenMs;
  final int queueIndex;
  final List<int> cycleSongIds;
}
