import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Firma di release. Le credenziali stanno in android/key.properties
// (gitignored) e il keystore vive fuori dal repo: vedi
// scripts/android_release_keystore.sh e docs/notes/android-release-signing.md.
// Se il file manca, la build di release si ferma con un messaggio esplicito
// invece di ricadere sulla debug keystore — un artefatto firmato in debug
// viene rifiutato da Play Console e, per il sideload, è sovrascrivibile da
// chiunque ricompili con la debug keystore standard.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}
val hasReleaseKeystore = keystoreProperties.getProperty("storeFile") != null

if (!hasReleaseKeystore) {
    gradle.taskGraph.whenReady {
        val wantsRelease = allTasks.any { task ->
            task.name.contains("Release") &&
                (task.name.startsWith("assemble") ||
                    task.name.startsWith("bundle") ||
                    task.name.startsWith("package"))
        }
        if (wantsRelease) {
            throw GradleException(
                "Build di release senza firma: manca android/key.properties.\n" +
                    "  Genera il keystore di upload con:\n" +
                    "    ./scripts/android_release_keystore.sh\n" +
                    "  Istruzioni: docs/notes/android-release-signing.md"
            )
        }
    }
}

android {
    namespace = "com.enzocorsiero.kite"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.enzocorsiero.kite"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (hasReleaseKeystore) {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

flutter {
    source = "../.."
}
