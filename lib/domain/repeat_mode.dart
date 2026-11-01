enum RepeatMode { off, once, forever }

enum RepeatDecision {
  pause,
  replayAndKeep,
  replayAndResetToOff,
  continueNormally,
}

RepeatDecision decideAfterCompletion(
  RepeatMode mode, {
  required bool sleepAtTrackEnd,
  bool onceReplayAlreadyStarted = false,
}) {
  if (sleepAtTrackEnd) return RepeatDecision.pause;
  return switch (mode) {
    RepeatMode.off => RepeatDecision.continueNormally,
    RepeatMode.once => onceReplayAlreadyStarted
        ? RepeatDecision.continueNormally
        : RepeatDecision.replayAndResetToOff,
    RepeatMode.forever => RepeatDecision.replayAndKeep,
  };
}
