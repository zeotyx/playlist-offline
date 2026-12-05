plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.playlistoffline.playlist_offline"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.playlistoffline.playlist_offline"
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

    val releaseStore = System.getenv("VELOCEAR_ANDROID_KEYSTORE")
    val allowDebugRelease = System.getenv("VELOCEAR_ALLOW_DEBUG_SIGNING") == "true"
    if (!releaseStore.isNullOrBlank()) {
        signingConfigs.create("velocearRelease") {
            storeFile = file(releaseStore)
            storeType = "JKS"
            storePassword = requireNotNull(System.getenv("VELOCEAR_ANDROID_STORE_PASSWORD"))
            keyAlias = requireNotNull(System.getenv("VELOCEAR_ANDROID_KEY_ALIAS"))
            keyPassword = requireNotNull(System.getenv("VELOCEAR_ANDROID_KEY_PASSWORD"))
        }
    }

    buildTypes {
        release {
            if (!releaseStore.isNullOrBlank()) {
                signingConfig = signingConfigs.getByName("velocearRelease")
            } else if (allowDebugRelease) {
                signingConfig = signingConfigs.getByName("debug")
            }
        }
    }

    // The Android plugin configures every build type even when Flutter only
    // requests a debug APK. Enforce release credentials when a release task is
    // actually in the task graph, while never assigning debug signing implicitly.
    gradle.taskGraph.whenReady {
        val releaseTasks = allTasks.filter { it.name.contains("Release") }
        if (releaseTasks.isNotEmpty() && releaseStore.isNullOrBlank() && !allowDebugRelease) {
            throw GradleException(
                "Release signing requires VELOCEAR_ANDROID_KEYSTORE. " +
                    "Debug signing is allowed only for explicitly marked preview builds."
            )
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
