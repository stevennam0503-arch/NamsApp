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
  });

  final int? currentSongId;
  final int positionMs;
  final List<int> queueSongIds;
  final ShuffleMode shuffleMode;
  final Set<String> selectedMoods;
  final bool isEightDEnabled;
  final bool isLiveSpaceEnabled;
}
