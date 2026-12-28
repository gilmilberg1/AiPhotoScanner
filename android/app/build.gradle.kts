import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Signing key: CI writes android/key.properties (never committed). Without it the
// release build falls back to the debug key, so local builds still work.
val keyProps = Properties()
val keyFile = rootProject.file("key.properties")
if (keyFile.exists()) keyFile.inputStream().use(keyProps::load)

android {
    namespace = "local.photosearch.app"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "local.photosearch.app"
        minSdk = 29
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        ndk { abiFilters += listOf("arm64-v8a") }
    }

    // Unit tests run against the release build in CI.
    testBuildType = "release"

    signingConfigs {
        if (keyFile.exists()) {
            create("release") {
                storeFile = rootProject.file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
                storeType = keyProps.getProperty("storeType", "pkcs12")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keyFile.exists()) signingConfigs.getByName("release")
                else signingConfigs.getByName("debug")
            // Code shrinking (R8) made 1.8.40 crash on start on a real phone, so
            // it stays off (as in 1.8.38 and before).
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    // The models are read straight from the APK, so they must not be compressed.
    androidResources {
        noCompress += listOf("onnx", "ogg")
    }

    packaging {
        jniLibs {
            useLegacyPackaging = false
            // Only 64-bit ARM phones: libraries for other processors would only add size.
            excludes += listOf("lib/armeabi-v7a/**", "lib/x86/**", "lib/x86_64/**")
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
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.22.0")
    implementation("androidx.work:work-runtime:2.10.1")
    implementation("com.google.mlkit:face-detection:16.1.7")
    testImplementation("junit:junit:4.13.2")
    // Android's own org.json is only a stub in local tests; the backup tests need the real one.
    testImplementation("org.json:json:20240303")
}
