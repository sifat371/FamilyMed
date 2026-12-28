import java.io.FileInputStream
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing is read from android/key.properties (private, git-ignored).
// Debug builds never need it.
val releaseKeyProperties = Properties()
val releaseKeyPropertiesFile = rootProject.file("key.properties")
val releaseKeyReady = releaseKeyPropertiesFile.exists()
if (releaseKeyReady) {
    FileInputStream(releaseKeyPropertiesFile).use(releaseKeyProperties::load)
}

// `flutter build` passes --dart-define values to Gradle as base64 "KEY=VALUE"
// entries in the `dart-defines` property.
val dartDefines: Map<String, String> =
    (project.findProperty("dart-defines") as String?)
        ?.split(",")
        ?.mapNotNull { encoded ->
            runCatching { String(Base64.getDecoder().decode(encoded)) }.getOrNull()
        }
        ?.filter { it.contains('=') }
        ?.associate { it.substringBefore('=') to it.substringAfter('=') }
        ?: emptyMap()

android {
    namespace = "com.familymed.familymed"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // Permanent once published to Play. Do not change.
        applicationId = "com.familymed.familymed"
        minSdk = flutter.minSdkVersion
        // Play requires API 36 for new apps (Aug 2026 deadline for updates is
        // API 35). Flutter 3.47 defaults to 36; pinned explicitly here.
        targetSdk = 36
        // Version name and code come from pubspec.yaml (1.0.0+1 -> 1.0.0, 1).
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // --dart-define=FAMILYMED_PREVIEW=true builds a second app for testing against
        // another server. It stands beside the real one and leaves its data alone.
        val preview = dartDefines["FAMILYMED_PREVIEW"] == "true"
        if (preview) applicationIdSuffix = ".preview"
        manifestPlaceholders["appLabel"] = if (preview) "FamilyMed test" else "FamilyMed"
    }

    signingConfigs {
        if (releaseKeyReady) {
            create("release") {
                keyAlias = releaseKeyProperties.getProperty("keyAlias")
                keyPassword = releaseKeyProperties.getProperty("keyPassword")
                storeFile = releaseKeyProperties.getProperty("storeFile")?.let { file(it) }
                storePassword = releaseKeyProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            // Only a private upload key may sign a release. Without key.properties
            // the release tasks fail early (see taskGraph check below).
            if (releaseKeyReady) {
                signingConfig = signingConfigs.getByName("release")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

// Fail release packaging with a clear message instead of an obscure signing or
// network error. Debug builds are unaffected.
gradle.taskGraph.whenReady {
    val releaseTasks = allTasks.filter { task ->
        task.name == "assembleRelease" || task.name == "bundleRelease"
    }
    if (releaseTasks.isEmpty()) return@whenReady
    if (!releaseKeyReady) {
        throw GradleException(
            "Release build needs android/key.properties with storeFile, storePassword, " +
                "keyAlias and keyPassword. It is git-ignored; create it on the owner's " +
                "machine. See docs/RELEASE_RUNBOOK.md. Debug builds do not need it.",
        )
    }
    val apiBase = dartDefines["FAMILYMED_API_BASE_URL"].orEmpty()
    if (apiBase.isBlank()) {
        throw GradleException(
            "Release build needs --dart-define=FAMILYMED_API_BASE_URL=https://<host>/api/v1. " +
                "Without it the app would point at the emulator address.",
        )
    }
    if (!apiBase.startsWith("https://")) {
        throw GradleException(
            "FAMILYMED_API_BASE_URL must be an https:// URL for a release build, got: $apiBase",
        )
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

flutter {
    source = "../.."
}
