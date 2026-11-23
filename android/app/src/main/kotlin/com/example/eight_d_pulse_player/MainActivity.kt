package com.example.eight_d_pulse_player

import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

private data class PendingSoundRequest(
    val path: String,
    val title: String,
    val isAlarm: Boolean,
    val result: MethodChannel.Result,
    var waitingForWriteSettings: Boolean = false,
)

class MainActivity : AudioServiceActivity() {
    private val soundChannelName =
        "com.example.eight_d_pulse_player/system_sounds"
    private val writeSettingsRequestCode = 8101
    private val writeStorageRequestCode = 8102
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private var pendingSoundRequest: PendingSoundRequest? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NativeAudioEngine.attach(
            applicationContext,
            flutterEngine.dartExecutor.binaryMessenger,
        )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, soundChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "listAudioFilePaths" -> listAudioFilePaths(result)
                    "setRingtone", "setAlarm" -> handleSoundCall(call, result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun listAudioFilePaths(result: MethodChannel.Result) {
        ioExecutor.execute {
            try {
                val paths = linkedSetOf<String>()
                val volumes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    MediaStore.getExternalVolumeNames(this)
                } else {
                    setOf("external")
                }
                val projection = arrayOf(MediaStore.Audio.Media.DATA)
                for (volume in volumes) {
                    val collection =
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            MediaStore.Audio.Media.getContentUri(volume)
                        } else {
                            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                        }
                    val selection =
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            "${MediaStore.Audio.Media.IS_PENDING} = 0"
                        } else {
                            null
                        }
                    val cursor = contentResolver.query(
                        collection,
                        projection,
                        selection,
                        null,
                        null,
                    ) ?: continue
                    cursor.use {
                        val dataColumn =
                            it.getColumnIndex(MediaStore.Audio.Media.DATA)
                        if (dataColumn >= 0) {
                            while (it.moveToNext()) {
                                val path = it.getString(dataColumn)
                                if (!path.isNullOrBlank()) paths.add(path)
                            }
                        }
                    }
                }
                runOnUiThread { result.success(paths.toList()) }
            } catch (error: SecurityException) {
                runOnUiThread {
                    result.error(
                        "audio_library_permission_denied",
                        "Android denied access to the device audio library.",
                        error.message,
                    )
                }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error(
                        "audio_library_query_failed",
                        error.message ?: "Could not query the device audio library.",
                        null,
                    )
                }
            }
        }
    }

    private fun handleSoundCall(call: MethodCall, result: MethodChannel.Result) {
        val isAlarm = when (call.method) {
            "setRingtone" -> false
            "setAlarm" -> true
            else -> {
                result.notImplemented()
                return
            }
        }
        val path = call.argument<String>("path")
        val title = call.argument<String>("title")
        if (path.isNullOrBlank() || title.isNullOrBlank()) {
            result.error("invalid_sound", "A song path and title are required.", null)
            return
        }
        if (pendingSoundRequest != null) {
            result.error("sound_request_in_progress", "A sound request is already in progress.", null)
            return
        }
        pendingSoundRequest = PendingSoundRequest(path, title, isAlarm, result)
        continuePendingSoundRequest()
    }

    private fun continuePendingSoundRequest() {
        val request = pendingSoundRequest ?: return
        if (!File(request.path).isFile) {
            finishWithError("source_not_found", "The selected audio file is no longer available.")
            return
        }
        if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P &&
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.WRITE_EXTERNAL_STORAGE,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(
                arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                writeStorageRequestCode,
            )
            return
        }
        if (!Settings.System.canWrite(this)) {
            request.waitingForWriteSettings = true
            val intent = Intent(
                Settings.ACTION_MANAGE_WRITE_SETTINGS,
                Uri.parse("package:$packageName"),
            )
            startActivityForResult(intent, writeSettingsRequestCode)
            return
        }
        applySystemSound(request)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != writeStorageRequestCode) return
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            continuePendingSoundRequest()
        } else {
            finishWithError(
                "storage_permission_denied",
                "Storage permission is required to copy the song to system sounds.",
            )
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == writeSettingsRequestCode) finishWriteSettingsRequest()
    }

    override fun onResume() {
        super.onResume()
        if (pendingSoundRequest?.waitingForWriteSettings == true &&
            Settings.System.canWrite(this)
        ) {
            finishWriteSettingsRequest()
        }
    }

    private fun finishWriteSettingsRequest() {
        val request = pendingSoundRequest ?: return
        if (!request.waitingForWriteSettings) return
        request.waitingForWriteSettings = false
        if (!Settings.System.canWrite(this)) {
            finishWithError(
                "write_settings_denied",
                "Allow NamsApp to modify system settings, then try again.",
            )
            return
        }
        applySystemSound(request)
    }

    private fun applySystemSound(request: PendingSoundRequest) {
        ioExecutor.execute {
          try {
            val source = File(request.path)
            val extension = source.extension.lowercase().ifBlank { "mp3" }
            val safeTitle = request.title
                .replace(Regex("[^A-Za-z0-9._ -]"), "_")
                .trim()
                .ifBlank { "NamsApp audio" }
            val displayName = "NamsApp_$safeTitle.$extension"
            val relativePath = if (request.isAlarm) {
                "${Environment.DIRECTORY_ALARMS}/NamsApp/"
            } else {
                "${Environment.DIRECTORY_RINGTONES}/NamsApp/"
            }
            val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
            val resolver = contentResolver
            val projection = arrayOf(MediaStore.Audio.Media._ID)
            val selection = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                "${MediaStore.Audio.Media.DISPLAY_NAME} = ? AND ${MediaStore.Audio.Media.RELATIVE_PATH} = ?"
            } else {
                "${MediaStore.Audio.Media.DISPLAY_NAME} = ?"
            }
            val selectionArgs = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                arrayOf(displayName, relativePath)
            } else {
                arrayOf(displayName)
            }
            val existing = resolver.query(
                collection,
                projection,
                selection,
                selectionArgs,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    Uri.withAppendedPath(
                        collection,
                        cursor.getLong(cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID))
                            .toString(),
                    )
                } else {
                    null
                }
            }
            val mimeType = when (extension.lowercase()) {
                "mp3" -> "audio/mpeg"
                "flac" -> "audio/flac"
                "ogg" -> "audio/ogg"
                "wav" -> "audio/wav"
                else -> "audio/mpeg"
            }
            val values = ContentValues().apply {
                put(MediaStore.Audio.Media.DISPLAY_NAME, displayName)
                put(MediaStore.Audio.Media.MIME_TYPE, mimeType)
                put(MediaStore.Audio.Media.IS_RINGTONE, !request.isAlarm)
                put(MediaStore.Audio.Media.IS_ALARM, request.isAlarm)
                put(MediaStore.Audio.Media.IS_MUSIC, false)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    put(MediaStore.Audio.Media.RELATIVE_PATH, relativePath)
                    put(MediaStore.Audio.Media.IS_PENDING, 1)
                }
            }
            val soundUri = existing?.also { resolver.update(it, values, null, null) }
                ?: resolver.insert(collection, values)
                ?: throw IllegalStateException("Android could not register the audio file.")
            source.inputStream().use { input ->
                val output = resolver.openOutputStream(soundUri, "wt")
                    ?: throw IllegalStateException("Android could not open the destination audio file.")
                output.use { input.copyTo(it) }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                resolver.update(
                    soundUri,
                    ContentValues().apply {
                        put(MediaStore.Audio.Media.IS_PENDING, 0)
                    },
                    null,
                    null,
                )
            }
            RingtoneManager.setActualDefaultRingtoneUri(
                this,
                if (request.isAlarm) {
                    RingtoneManager.TYPE_ALARM
                } else {
                    RingtoneManager.TYPE_RINGTONE
                },
                soundUri,
            )
            runOnUiThread {
                if (pendingSoundRequest === request) {
                    request.result.success(null)
                    pendingSoundRequest = null
                }
            }
          } catch (error: Exception) {
            runOnUiThread {
                if (pendingSoundRequest === request) {
                    finishWithError(
                        "sound_apply_failed",
                        error.message ?: "Could not set the system sound.",
                    )
                }
            }
          }
        }
    }

    private fun finishWithError(code: String, message: String) {
        val request = pendingSoundRequest ?: return
        pendingSoundRequest = null
        request.result.error(code, message, null)
    }

    override fun onDestroy() {
        ioExecutor.shutdown()
        super.onDestroy()
    }
}
