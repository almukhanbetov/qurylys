import java.io.FileInputStream
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Upload key for Google Play (Play App Signing keeps the app signing key).
// android/key.properties and the keystore stay out of git; see flutter/docs/google-play.md.
val keyProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) FileInputStream(f).use { load(it) }
}
val hasUploadKey = listOf("storeFile", "storePassword", "keyAlias", "keyPassword").all { !keyProperties.getProperty(it).isNullOrBlank() }
val standBuild = project.findProperty("qurylysStand") == "true"
// Preview app: the production build installed next to the regular app to
// check a new version against production without touching its data or session.
val previewBuild = project.findProperty("qurylysPreview") == "true"

android {
    namespace = "kz.qurylys.qurylys_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "kz.qurylys.qurylys_mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appLabel"] = "QURYLYS"
    }

    // A separate test app for a local stand: `-PqurylysStand=true` (see README).
    // Another applicationId keeps the regular app, its data and its session.
    if (standBuild && previewBuild) {
        throw GradleException("qurylysStand and qurylysPreview cannot be combined.")
    }
    if (previewBuild) {
        defaultConfig.applicationIdSuffix = ".preview"
        defaultConfig.manifestPlaceholders["appLabel"] = "QURYLYS Тест"
    }
    if (standBuild) {
        defaultConfig.applicationIdSuffix = ".stand"
        defaultConfig.manifestPlaceholders["appLabel"] = "QURYLYS Стенд"
    }

    signingConfigs {
        if (hasUploadKey) {
            create("upload") {
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // The stand app is signed with the debug key and never goes to Play.
            // Every other release build needs the upload key (checked below).
            signingConfig = if (hasUploadKey && !standBuild) signingConfigs.getByName("upload") else signingConfigs.getByName("debug")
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

// Release guard: a Play build is signed with the upload key, is not the stand
// app, talks to an https API and carries no sign-in diagnostics. Flutter
// passes --dart-define values as base64 in the "dart-defines" property.
gradle.taskGraph.whenReady {
    val release = allTasks.any { it.project == project && it.name.contains("Release") }
    if (!release) return@whenReady
    val bundle = allTasks.any { it.project == project && it.name.startsWith("bundle") }
    if (previewBuild && bundle) throw GradleException("The preview app (qurylysPreview) must not be built as an App Bundle for Play.")
    if (standBuild) {
        if (bundle) throw GradleException("The stand app (qurylysStand) must not be built as an App Bundle for Play.")
        return@whenReady
    }
    if (!hasUploadKey) {
        throw GradleException("Release builds need the upload key: create android/key.properties (see flutter/docs/google-play.md).")
    }
    val defines = (project.findProperty("dart-defines") as String? ?: "").split(",").filter { it.isNotBlank() }
        .map { String(Base64.getDecoder().decode(it)) }
    val api = defines.firstOrNull { it.startsWith("API_BASE_URL=") }?.substringAfter("=") ?: ""
    if (!api.startsWith("https://")) throw GradleException("Release API_BASE_URL must be https:// (got '$api'): use config/prod.json.")
    if (defines.any { it.startsWith("AUTH_TRACE=") }) {
        throw GradleException("Release builds must not define AUTH_TRACE (sign-in diagnostics).")
    }
}
