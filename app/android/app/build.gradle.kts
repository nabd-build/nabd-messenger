plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.nabd.nabd"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications needs java.time on API 24-25, which the
        // Android Gradle Plugin provides through core library desugaring.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.nabd.messenger"
        // The brief asks for Android 7.0 (API 24) and up: SQLCipher, WebRTC and
        // the foreground service all work from there.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        // A real keystore is optional. When key.properties is present (CI writes
        // it from repository secrets, or a maintainer keeps one locally) the
        // release build is signed with it; otherwise it falls back to the debug
        // key so the build never fails. See docs/BUILD.md.
        create("release") {
            val keystore = System.getenv("NABD_KEYSTORE_PATH")
                ?: project.findProperty("nabd.keystore") as String?
            if (keystore != null && file(keystore).exists()) {
                storeFile = file(keystore)
                storePassword = System.getenv("NABD_KEYSTORE_PASSWORD") ?: ""
                keyAlias = System.getenv("NABD_KEY_ALIAS") ?: "nabd"
                keyPassword = System.getenv("NABD_KEY_PASSWORD") ?: ""
            } else {
                storeFile = signingConfigs.getByName("debug").storeFile
                storePassword = signingConfigs.getByName("debug").storePassword
                keyAlias = signingConfigs.getByName("debug").keyAlias
                keyPassword = signingConfigs.getByName("debug").keyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            // R8 and resource shrinking need more memory than a 2 GB machine
            // has. CI keeps them on; a build on a small machine can pass
            // NABD_MINIFY=false and get the same code without the shrinking.
            val minify = System.getenv("NABD_MINIFY") != "false"
            isMinifyEnabled = minify
            isShrinkResources = minify
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
