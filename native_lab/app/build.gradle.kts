plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

val releaseSigningValues = listOf(
    System.getenv("ANDROID_KEYSTORE_PATH"),
    System.getenv("ANDROID_KEYSTORE_PASSWORD"),
    System.getenv("ANDROID_KEY_ALIAS"),
    System.getenv("ANDROID_KEY_PASSWORD"),
)
val configuredSigningValues = releaseSigningValues.count { !it.isNullOrBlank() }
require(configuredSigningValues == 0 || configuredSigningValues == releaseSigningValues.size) {
    "Set all signing environment variables or leave them unset for a debug-signed release."
}

val sharedDspDir = layout.buildDirectory.dir("generated/sharedDsp")
val syncSharedDsp by tasks.registering(Sync::class) {
    from(file("../../android/app/src/main/kotlin/com/example/eight_d_pulse_player")) {
        include(
            "SpatialAudioProcessor.kt",
            "NativeSpatialDsp.kt",
            "FszMusicDirector.kt",
            "FszProducerPlanner.kt",
            "FszTrackAnalyzer.kt",
        )
    }
    into(sharedDspDir.map { it.dir("com/example/eight_d_pulse_player") })
}

val sharedAssetsDir = layout.buildDirectory.dir("generated/sharedAssets")
val syncSharedAssets by tasks.registering(Sync::class) {
    from(file("../../assets")) {
        include(
            "branding/ocean_wave.mp4",
            "videos/ocean_eye_demo.mp4",
            "images/ocean_eye_demo.png",
            "ocean/bioluminescent_shore.webp",
        )
    }
    into(sharedAssetsDir)
}

android {
    namespace = "com.namsapp.lab"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    defaultConfig {
        applicationId = "com.example.eight_d_pulse_player"
        minSdk = 26
        targetSdk = 36
        versionCode = 2023
        versionName = "2.0.4"

        ndk {
            abiFilters += listOf("arm64-v8a", "armeabi-v7a")
        }
    }

    flavorDimensions += "channel"
    productFlavors {
        create("prod") {
            dimension = "channel"
            applicationId = "com.example.eight_d_pulse_player"
            manifestPlaceholders["appLabel"] = "NamsApp"
        }
        create("lab") {
            dimension = "channel"
            applicationId = "com.namsapp.lab"
            versionCode = 2025
            versionName = "2.0.6-lab"
            manifestPlaceholders["appLabel"] = "NamsApp Native"
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    externalNativeBuild {
        cmake {
            path = file("../../android/app/src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    sourceSets {
        getByName("main") {
            kotlin.directories.add("src/main/kotlin")
            kotlin.directories.add(sharedDspDir.get().asFile.absolutePath)
            assets.directories.add("src/main/assets")
            assets.directories.add(sharedAssetsDir.get().asFile.absolutePath)
        }
    }

    if (configuredSigningValues == releaseSigningValues.size) {
        signingConfigs {
            create("release") {
                storeFile = file(releaseSigningValues[0]!!)
                storePassword = releaseSigningValues[1]
                keyAlias = releaseSigningValues[2]
                keyPassword = releaseSigningValues[3]
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            signingConfig = if (configuredSigningValues == releaseSigningValues.size) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    packaging {
        resources {
            excludes += "/META-INF/{AL2.0,LGPL2.1}"
        }
    }
}

tasks.configureEach {
    if (name == "preBuild" ||
        name.startsWith("pre") && name.endsWith("Build") ||
        (name.startsWith("compile") && name.contains("Kotlin")) ||
        (name.startsWith("merge") && name.endsWith("Assets")) ||
        (name.startsWith("generate") && (name.endsWith("Assets") || name.contains("Lint"))) ||
        name.contains("lintVital")
    ) {
        dependsOn(syncSharedDsp, syncSharedAssets)
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.7")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-process:2.8.7")

    implementation(platform("androidx.compose:compose-bom:2025.02.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")

    implementation("androidx.media3:media3-exoplayer:1.9.2")
    implementation("androidx.media3:media3-session:1.9.2")
    implementation("androidx.media3:media3-common:1.9.2")

    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.1")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.10.1")
    testImplementation("org.json:json:20240303")
}
