package com.namsapp.lab

import android.app.Application
import android.content.ComponentCallbacks2
import com.namsapp.lab.audio.MusicController
import com.namsapp.lab.ui.ocean.OceanEyeTextureCache

class NamsNativeApp : Application() {
    lateinit var controller: MusicController
        private set

    override fun onCreate() {
        super.onCreate()
        controller = MusicController(applicationContext)
        controller.initialize()
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= ComponentCallbacks2.TRIM_MEMORY_BACKGROUND) {
            OceanEyeTextureCache.evictIfUnused()
        }
    }
}
