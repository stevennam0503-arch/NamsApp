package com.namsapp.lab.data

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import java.io.File

object RingtoneHelper {
    fun canWriteSettings(context: Context): Boolean = Settings.System.canWrite(context)

    fun openWriteSettingsPermission(context: Context) {
        val intent = Intent(
            Settings.ACTION_MANAGE_WRITE_SETTINGS,
            Uri.parse("package:${context.packageName}"),
        ).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
        context.startActivity(intent)
    }

    fun setSystemSound(
        context: Context,
        path: String,
        title: String,
        isAlarm: Boolean,
        isEnglish: Boolean = false,
    ): Result<String> {
        if (!Settings.System.canWrite(context)) {
            val msg = if (isEnglish) "Permission to modify system settings (WRITE_SETTINGS) is required."
            else "Cần cấp quyền Sửa cài đặt hệ thống (WRITE_SETTINGS)."
            return Result.failure(IllegalStateException(msg))
        }
        val source = File(path)
        if (!source.isFile) {
            val msg = if (isEnglish) "Original audio file not found." else "Không tìm thấy file âm thanh gốc."
            return Result.failure(IllegalStateException(msg))
        }
        return try {
            val ext = source.extension.lowercase().ifBlank { "mp3" }
            val safeTitle = title.replace(Regex("[^A-Za-z0-9._ -]"), "_").trim().ifBlank { "NamsApp_audio" }
            val displayName = "NamsApp_$safeTitle.$ext"
            val relativePath = if (isAlarm) {
                "${Environment.DIRECTORY_ALARMS}/NamsApp/"
            } else {
                "${Environment.DIRECTORY_RINGTONES}/NamsApp/"
            }
            val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
            val resolver = context.contentResolver
            val mimeType = when (ext) {
                "flac" -> "audio/flac"
                "ogg", "opus" -> "audio/ogg"
                "wav" -> "audio/wav"
                "m4a", "aac" -> "audio/mp4"
                else -> "audio/mpeg"
            }
            // Reuse existing MediaStore row if present so repeated clicks never create duplicate `(1)` files!
            var existingUri: Uri? = null
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                resolver.query(
                    collection,
                    arrayOf(MediaStore.Audio.Media._ID),
                    "${MediaStore.Audio.Media.DISPLAY_NAME} = ? AND ${MediaStore.Audio.Media.RELATIVE_PATH} = ?",
                    arrayOf(displayName, relativePath),
                    null,
                )?.use { c ->
                    if (c.moveToFirst()) {
                        existingUri = ContentUris.withAppendedId(collection, c.getLong(0))
                    }
                }
            }
            val soundUri = existingUri ?: run {
                val values = ContentValues().apply {
                    put(MediaStore.Audio.Media.DISPLAY_NAME, displayName)
                    put(MediaStore.Audio.Media.MIME_TYPE, mimeType)
                    put(MediaStore.Audio.Media.IS_RINGTONE, !isAlarm)
                    put(MediaStore.Audio.Media.IS_ALARM, isAlarm)
                    put(MediaStore.Audio.Media.IS_MUSIC, false)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        put(MediaStore.Audio.Media.RELATIVE_PATH, relativePath)
                        put(MediaStore.Audio.Media.IS_PENDING, 1)
                    }
                }
                resolver.insert(collection, values)
                    ?: return Result.failure(
                        IllegalStateException(
                            if (isEnglish) "Android could not create the MediaStore entry."
                            else "Android không tạo được mục MediaStore.",
                        ),
                    )
            }
            source.inputStream().use { input ->
                resolver.openOutputStream(soundUri, "wt")?.use { out -> input.copyTo(out) }
                    ?: return Result.failure(
                        IllegalStateException(
                            if (isEnglish) "Could not open MediaStore output stream."
                            else "Không mở được luồng ghi MediaStore.",
                        ),
                    )
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                resolver.update(
                    soundUri,
                    ContentValues().apply {
                        put(MediaStore.Audio.Media.IS_PENDING, 0)
                        put(MediaStore.Audio.Media.IS_RINGTONE, !isAlarm)
                        put(MediaStore.Audio.Media.IS_ALARM, isAlarm)
                    },
                    null,
                    null,
                )
            }
            RingtoneManager.setActualDefaultRingtoneUri(
                context,
                if (isAlarm) RingtoneManager.TYPE_ALARM else RingtoneManager.TYPE_RINGTONE,
                soundUri,
            )
            val okMsg = when {
                isAlarm && isEnglish -> "Set as alarm tone!"
                isAlarm -> "Đã đặt làm âm báo thức!"
                isEnglish -> "Set as ringtone!"
                else -> "Đã đặt làm nhạc chuông!"
            }
            Result.success(okMsg)
        } catch (e: Exception) {
            Result.failure(e)
        }
    }
}
