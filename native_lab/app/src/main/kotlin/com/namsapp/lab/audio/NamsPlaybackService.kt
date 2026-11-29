package com.namsapp.lab.audio

import android.app.PendingIntent
import android.content.Intent
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.SimpleBasePlayer
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import com.namsapp.lab.MainActivity
import com.namsapp.lab.NamsNativeApp
import com.namsapp.lab.domain.Song

/**
 * Pure Android Native Media3 [MediaSessionService] optimized for Android 14–17 / Samsung OneUI 9.0:
 * - Explicitly registers [mediaSession] via [addSession] so Media3's MediaNotificationManager
 *   manages Foreground promotion cleanly with ZERO ForegroundServiceDidNotStartInTimeException.
 * - Exposes a `[prev?, current, next?]` 3-slot window to [SimpleBasePlayer] so Samsung Lockscreen,
 *   Now Bar, Media Panel, and Bluetooth AVRCP always show active Previous / Play-Pause / Next controls.
 */
@OptIn(UnstableApi::class)
class NamsPlaybackService : MediaSessionService() {

    private var mediaSession: MediaSession? = null
    private var bridgePlayer: NamsSessionBridgePlayer? = null

    override fun onCreate() {
        super.onCreate()
        val app = application as NamsNativeApp
        val controller = app.controller
        val bridge = NamsSessionBridgePlayer(controller)
        bridgePlayer = bridge

        val openIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val session = MediaSession.Builder(this, bridge)
            .setSessionActivity(openIntent)
            .build()
        mediaSession = session
        addSession(session)
        controller.attachSessionBridge(bridge)
        triggerNotificationUpdate()
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = mediaSession

    override fun onTaskRemoved(rootIntent: Intent?) {
        val app = application as NamsNativeApp
        app.controller.flushStateBeforeStop()
        if (!app.controller.isPlayingNow()) {
            pauseAllPlayersAndStopSelf()
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        val app = application as? NamsNativeApp
        app?.controller?.detachSessionBridge(bridgePlayer)
        mediaSession?.let {
            removeSession(it)
            it.release()
        }
        mediaSession = null
        bridgePlayer = null
        super.onDestroy()
    }
}

@OptIn(UnstableApi::class)
class NamsSessionBridgePlayer(
    private val controller: MusicController,
) : SimpleBasePlayer(Looper.getMainLooper()) {

    private val mainHandler = Handler(Looper.getMainLooper())

    fun notifyStateUpdated() {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            invalidateState()
        } else {
            mainHandler.post { invalidateState() }
        }
    }

    override fun getState(): State {
        val snap = controller.sessionSnapshot()
        val commands = Player.Commands.Builder()
            .addAll(
                Player.COMMAND_PLAY_PAUSE,
                Player.COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM,
                Player.COMMAND_SEEK_TO_NEXT,
                Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM,
                Player.COMMAND_SEEK_TO_PREVIOUS,
                Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM,
                Player.COMMAND_STOP,
                Player.COMMAND_GET_CURRENT_MEDIA_ITEM,
                Player.COMMAND_GET_METADATA,
                Player.COMMAND_GET_TIMELINE,
            )
            .build()

        val builder = State.Builder()
            .setAvailableCommands(commands)
            .setPlayWhenReady(snap.isPlaying, PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST)
            .setPlaybackState(if (snap.song != null) Player.STATE_READY else Player.STATE_IDLE)
            .setPlaybackParameters(PlaybackParameters(snap.speed))
            .setContentPositionMs { controller.currentPositionMs() }

        val current = snap.song
        if (current != null) {
            val items = mutableListOf<MediaItemData>()
            var currentIndex = 0
            if (snap.hasPrevious) {
                items.add(toItemData(uid = "prev_${current.id}", song = snap.previousSong ?: current))
                currentIndex = 1
            }
            items.add(toItemData(uid = "cur_${current.id}", song = current))
            if (snap.hasNext) {
                items.add(toItemData(uid = "next_${current.id}", song = snap.nextSong ?: current))
            }
            builder.setPlaylist(items)
            builder.setCurrentMediaItemIndex(currentIndex)
        }
        return builder.build()
    }

    private fun toItemData(uid: String, song: Song): MediaItemData {
        val item = MediaItem.Builder()
            .setMediaId(song.id.toString())
            .setMediaMetadata(
                MediaMetadata.Builder()
                    .setTitle(song.title)
                    .setArtist(song.artist)
                    .setAlbumTitle(null)
                    .build(),
            )
            .build()
        return MediaItemData.Builder(uid)
            .setMediaItem(item)
            .setDurationUs(song.durationMs.coerceAtLeast(1L) * 1000L)
            .build()
    }

    override fun handleSetPlayWhenReady(playWhenReady: Boolean): ListenableFuture<*> {
        if (playWhenReady) controller.play() else controller.pause()
        return Futures.immediateVoidFuture()
    }

    override fun handleSeek(
        mediaItemIndex: Int,
        positionMs: Long,
        seekCommand: Int,
    ): ListenableFuture<*> {
        when (seekCommand) {
            Player.COMMAND_SEEK_TO_NEXT, Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM -> controller.next()
            Player.COMMAND_SEEK_TO_PREVIOUS, Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM -> controller.previous()
            else -> controller.seekTo(positionMs.coerceAtLeast(0L))
        }
        return Futures.immediateVoidFuture()
    }

    override fun handleStop(): ListenableFuture<*> {
        controller.stop()
        return Futures.immediateVoidFuture()
    }
}
