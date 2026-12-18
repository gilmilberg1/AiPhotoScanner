@file:Suppress("DEPRECATION")

import java.util.Properties
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use(keystoreProperties::load)
}
val isReleaseBuild = gradle.startParameter.taskNames.any {
    it.contains("release", ignoreCase = true)
}

android {
    namespace = "me.grey.picquery"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    defaultConfig {
        applicationId = "local.photos.hebrew.search"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 28
        targetSdk = 36
        versionCode = 3
        versionName = "0.2.0"
        ndk {
            // Release supports both ARM variants. Debug integration tests also run
            // on accelerated x86_64 CI emulators.
            abiFilters += if (isReleaseBuild) {
                listOf("arm64-v8a", "armeabi-v7a")
            } else {
                listOf("arm64-v8a", "x86_64")
            }
        }
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Signed with the app key from key.properties when present; otherwise the
            // APK is left unsigned and signed afterwards with the same key.
            signingConfig = if (keystorePropertiesFile.exists()) signingConfigs.getByName("release") else null
            isMinifyEnabled = false
            isShrinkResources = false
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }

    packaging {
        jniLibs {
            pickFirsts += listOf("lib/**/libc++_shared.so")
        }
    }

    sourceSets {
        getByName("main") {
            jniLibs.srcDir(layout.buildDirectory.dir("cxx_shared").get().asFile)
        }
    }
}

// Resolve the NDK when the task runs, after AGP has finalized ndkVersion.
// Reading android.ndkDirectory inside the DSL can resolve the default NDK too early.
val copyNdkCxxShared by tasks.registering(Sync::class) {
    val hostTag = when {
        System.getProperty("os.name").lowercase().contains("mac") -> "darwin-x86_64"
        System.getProperty("os.name").lowercase().contains("linux") -> "linux-x86_64"
        System.getProperty("os.name").lowercase().contains("win") -> "windows-x86_64"
        else -> error("Unsupported host OS")
    }
    val ndkDirectory = androidComponents.sdkComponents.ndkDirectory
    val abiToTriple = mapOf(
        "arm64-v8a" to "aarch64-linux-android",
        "armeabi-v7a" to "arm-linux-androideabi",
        "x86_64" to "x86_64-linux-android",
        "x86" to "i686-linux-android"
    )
    abiToTriple.forEach { (abi, triple) ->
        from(ndkDirectory.map {
            it.file("toolchains/llvm/prebuilt/$hostTag/sysroot/usr/lib/$triple/libc++_shared.so")
        }) {
            into(abi)
        }
    }
    into(layout.buildDirectory.dir("cxx_shared"))
}

tasks.named("preBuild") {
    dependsOn(copyNdkCxxShared)
}

kotlin {
    compilerOptions {
        jvmTarget = JvmTarget.JVM_11
    }
}

dependencies { implementation("com.google.mlkit:translate:17.0.3") }
