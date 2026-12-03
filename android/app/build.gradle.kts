plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.uglyduckling.autocall"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.uglyduckling.autocall"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

// 安全修复（Aikido dependency-lockfiles）：开启 Gradle 依赖锁定，保证构建可复现。
// 传递依赖由 android/app/gradle.lockfile 固定。
//
// 为何用 LENIENT 而非默认的 STRICT：Flutter 会按 --target-platform 裁剪引擎 ABI，
// 锁文件里存在但构建未请求的条目（如 x86_64_release）在 STRICT 下会直接报
// "Did not resolve ... which is part of the dependency lock state" 并中断构建。
// LENIENT 仍优先使用锁定版本，只是解析结果不一致时不阻断构建。
// 需要刷新锁文件时：cd android && ./gradlew :app:dependencies --write-locks
dependencyLocking {
    lockAllConfigurations()
    lockMode.set(org.gradle.api.artifacts.dsl.LockMode.LENIENT)
}
