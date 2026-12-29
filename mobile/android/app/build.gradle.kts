import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Push notifications need android/app/google-services.json from the Firebase console.
// Without it the app still builds and falls back to in-app notifications only.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
} else {
    logger.warn("android/app/google-services.json missing: Firebase push notifications are disabled in this build.")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.pindofuture.pindo_future_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Required by flutter_local_notifications (java.time on older Android versions).
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.pindofuture.pindo_future_mobile"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Signing secrets live only in android/key.properties (git-ignored). No fallback values here:
    // a password committed to the repository would let anyone holding the keystore sign updates.
    val hasReleaseKeystore = keystorePropertiesFile.exists() &&
        listOf("keyAlias", "keyPassword", "storeFile", "storePassword")
            .all { !keystoreProperties.getProperty(it).isNullOrBlank() }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    // The APK of the website: compressed libraries, and none for emulators (x86_64). It makes the
    // download less than half as big, which matters on slow phones with little free space.
    // The Google Play bundle is left alone: Play already sends each phone only its own part.
    if (gradle.startParameter.taskNames.any { it.contains("assembleRelease") }) {
        packaging {
            jniLibs {
                useLegacyPackaging = true
                excludes += "lib/x86_64/**"
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                logger.warn("android/key.properties missing or incomplete: release build is signed with the DEBUG key and cannot be published.")
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = false
            isShrinkResources = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Only to compile ClassRecorder against the WebRTC classes flutter_webrtc already ships in the app:
    // nothing is added to the APK. Keep the version of flutter_webrtc's own android/build.gradle.
    compileOnly("io.github.webrtc-sdk:android:150.7871.01")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
