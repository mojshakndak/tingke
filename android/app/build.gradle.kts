plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.tingke.music"
    compileSdk = flutter.compileSdkVersion
    // Reuse this machine's installed NDK. Flutter 3.47's Gradle default is
    // 28.2.13676358, which is not present in the workspace Android SDK; without
    // a resolvable NDK the debug packaging step keeps native debug symbols.
    ndkVersion = "27.0.12077973"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    defaultConfig {
        // Personal Tingke build: installs alongside the upstream Tingke app.
        applicationId = "com.tingke.music"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Redmi K80 is arm64-only for this personal build. Keeping 32-bit
        // plugin libraries out also avoids shipping a 4 KB-aligned sqlite3.so
        // that trips Android 17's 16 KB page-size compatibility warning.
        ndk {
            abiFilters += listOf("arm64-v8a")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }

    packaging {
        jniLibs {
            // Some transitive AARs ship 32-bit / x86 sqlite3 libraries even in
            // an arm64 Flutter build. They are not loaded on the Redmi target
            // and two of them are only 4 KB aligned; remove them so every .so
            // left in the APK passes Android's 16 KB page-size check.
            excludes += setOf("lib/armeabi-v7a/**", "lib/x86_64/**")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.documentfile:documentfile:1.0.1")
}
