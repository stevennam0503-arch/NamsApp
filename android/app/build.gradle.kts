plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val isOceanEyeDemo = System.getenv("OCEAN_EYE_DEMO") == "true"
val isMedia3Lab = !isOceanEyeDemo && System.getenv("NAMS_MEDIA3_LAB") == "true"

val releaseSigningValues = listOf(
    System.getenv("ANDROID_KEYSTORE_PATH"),
    System.getenv("ANDROID_KEYSTORE_PASSWORD"),
    System.getenv("ANDROID_KEY_ALIAS"),
    System.getenv("ANDROID_KEY_PASSWORD"),
)
val configuredSigningValues = releaseSigningValues.count { !it.isNullOrBlank() }
require(configuredSigningValues == 0 || configuredSigningValues == releaseSigningValues.size) {
    "Set all signing environment variables or leave them unset for a debug-signed test release."
}

android {
    namespace = "com.example.eight_d_pulse_player"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = when {
            isOceanEyeDemo -> "com.example.eight_d_pulse_player.eyedemo"
            isMedia3Lab -> "com.example.eight_d_pulse_player.lab"
            else -> "com.example.eight_d_pulse_player"
        }
        manifestPlaceholders["appLabel"] = when {
            isOceanEyeDemo -> "Ocean Eye Demo"
            isMedia3Lab -> "NamsApp Lab"
            else -> "NamsApp"
        }
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    if (configuredSigningValues == releaseSigningValues.size) {
        signingConfigs.create("release") {
            storeFile = file(releaseSigningValues[0]!!)
            storePassword = releaseSigningValues[1]
            keyAlias = releaseSigningValues[2]
            keyPassword = releaseSigningValues[3]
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
            if (configuredSigningValues == releaseSigningValues.size) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                signingConfig = signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Keep pinned to video_player_android's Media3 version to avoid Gradle/R8 mismatch.
    implementation("androidx.media3:media3-exoplayer:1.9.2")
    testImplementation("junit:junit:4.13.2")
}
