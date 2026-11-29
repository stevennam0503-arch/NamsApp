package com.namsapp.lab

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.lifecycleScope
import com.namsapp.lab.data.RingtoneHelper
import com.namsapp.lab.domain.Song
import com.namsapp.lab.ui.screens.NamsRootApp
import com.namsapp.lab.ui.theme.NamsStrings
import com.namsapp.lab.ui.theme.NamsTheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : ComponentActivity() {

    private var hasAudioPermission by mutableStateOf(false)
    private var hasRequestedPermissionOnce = false

    private val audioPermissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions(),
    ) {
        val granted = checkAudioPermissionGranted()
        hasAudioPermission = granted
        if (granted) {
            (application as NamsNativeApp).controller.onPermissionsReady(true)
        }
    }

    private val exportDbLauncher = registerForActivityResult(
        ActivityResultContracts.CreateDocument("application/octet-stream"),
    ) { uri ->
        if (uri == null) return@registerForActivityResult
        val out = contentResolver.openOutputStream(uri) ?: return@registerForActivityResult
        (application as NamsNativeApp).controller.exportDatabase(out) {
            try {
                out.close()
            } catch (_: Exception) {
            }
        }
    }

    private val importDbLauncher = registerForActivityResult(
        ActivityResultContracts.OpenDocument(),
    ) { uri ->
        if (uri == null) return@registerForActivityResult
        val input = contentResolver.openInputStream(uri) ?: return@registerForActivityResult
        (application as NamsNativeApp).controller.importDatabase(input) {
            try {
                input.close()
            } catch (_: Exception) {
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        val app = application as NamsNativeApp
        val controller = app.controller
        hasAudioPermission = checkAudioPermissionGranted()

        if (!hasAudioPermission) {
            requestRuntimePermissions(allowSettingsFallback = false)
        } else {
            controller.onPermissionsReady(true)
        }

        setContent {
            val uiState by controller.uiState.collectAsState()

            NamsTheme(preference = uiState.settings.themePreference) {
                NamsRootApp(
                    uiState = uiState,
                    controller = controller,
                    hasAudioPermission = hasAudioPermission,
                    onRequestAudioPermission = { requestRuntimePermissions(allowSettingsFallback = true) },
                    onSetRingtone = ::handleSetRingtone,
                    onExportDb = { exportDbLauncher.launch("eight_d_pulse_backup.db") },
                    onImportDb = { importDbLauncher.launch(arrayOf("*/*")) },
                )
            }
        }
    }

    override fun onStart() {
        super.onStart()
        val granted = checkAudioPermissionGranted()
        if (granted != hasAudioPermission) {
            hasAudioPermission = granted
            if (granted) (application as NamsNativeApp).controller.onPermissionsReady(true)
        }
        (application as NamsNativeApp).controller.setUiForeground(true)
    }

    override fun onResume() {
        super.onResume()
        (application as NamsNativeApp).controller.setUiForeground(true)
    }

    override fun onStop() {
        (application as NamsNativeApp).controller.setUiForeground(false)
        super.onStop()
    }

    private fun audioReadPermission(): String = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        Manifest.permission.READ_MEDIA_AUDIO
    } else {
        Manifest.permission.READ_EXTERNAL_STORAGE
    }

    private fun checkAudioPermissionGranted(): Boolean =
        ContextCompat.checkSelfPermission(this, audioReadPermission()) == PackageManager.PERMISSION_GRANTED

    private fun requestRuntimePermissions(allowSettingsFallback: Boolean) {
        val readPerm = audioReadPermission()
        if (allowSettingsFallback &&
            hasRequestedPermissionOnce &&
            !checkAudioPermissionGranted() &&
            !ActivityCompat.shouldShowRequestPermissionRationale(this, readPerm)
        ) {
            try {
                startActivity(
                    Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", packageName, null),
                    ),
                )
            } catch (_: Exception) {
            }
            return
        }
        hasRequestedPermissionOnce = true
        val perms = buildList {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                add(Manifest.permission.READ_MEDIA_AUDIO)
                add(Manifest.permission.POST_NOTIFICATIONS)
            } else {
                add(Manifest.permission.READ_EXTERNAL_STORAGE)
            }
        }
        audioPermissionLauncher.launch(perms.toTypedArray())
    }

    private fun handleSetRingtone(song: Song, isAlarm: Boolean) {
        val controller = (application as NamsNativeApp).controller
        val strings = NamsStrings.forCode(controller.uiState.value.settings.languageCode)
        if (!RingtoneHelper.canWriteSettings(this)) {
            Toast.makeText(this, strings.writeSettingsPrompt, Toast.LENGTH_LONG).show()
            RingtoneHelper.openWriteSettingsPermission(this)
            return
        }
        lifecycleScope.launch {
            val res = withContext(Dispatchers.IO) {
                RingtoneHelper.setSystemSound(
                    context = applicationContext,
                    path = song.path,
                    title = song.title,
                    isAlarm = isAlarm,
                    isEnglish = strings.isEn,
                )
            }
            val msg = res.getOrElse { it.message ?: strings.ringtoneFailed }
            Toast.makeText(this@MainActivity, msg, Toast.LENGTH_SHORT).show()
        }
    }
}
