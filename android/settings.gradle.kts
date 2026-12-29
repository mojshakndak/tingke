pluginManagement {
    // Tingke: the installed Flutter SDK lives outside the writable project
    // sandbox. Gradle needs to create its own ".gradle" cache inside the
    // included build, so use a verbatim local copy of Flutter's small Gradle
    // plugin (tooling/flutter_gradle, BSD-3-Clause, Flutter authors).
    includeBuild("../tooling/flutter_gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "8.11.1" apply false
    id("org.jetbrains.kotlin.android") version "2.2.20" apply false
}

include(":app")
