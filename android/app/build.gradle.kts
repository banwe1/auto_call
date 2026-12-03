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

    // 安全修复（Aikido #30697825）：传递依赖把 kotlin-stdlib-jdk7 压到 1.8.0（advisory patched 版本 2.1.0）。
    // 该模块自 Kotlin 1.8.0 起已是空壳，这里对齐 KGP 的 2.2.20。
    constraints {
        implementation("org.jetbrains.kotlin:kotlin-stdlib-jdk7:2.2.20")
    }
}

// 安全修复（Aikido #30697752 / #30697700 / #30697611 / #30697825 / #30697751 等 open_source）：
// 锁定范围限定为真正参与 APK 装配的 variant classpath。
// 原先的 lockAllConfigurations() 会把 AGP / Kotlin 插件的**构建期工具配置**一起写进
// gradle.lockfile（_internal-unified-test-platform-*、kotlinBouncyCastleConfiguration、
// swiftExportClasspathResolvable、kotlinCompilerClasspath / kotlinInternalAbiValidation 等）。
// 这些依赖只在 host 侧运行、不进入 APK，却会被 SCA 当成运行时依赖，扫出
// netty / bouncycastle / protobuf / opentelemetry 的存量漏洞；其版本由
// AGP 8.11.1 / KGP 2.2.20 内部固定，无法通过升级消除。
//
// 仍需 LENIENT 而非默认的 STRICT：Flutter 会按 --target-platform 裁剪引擎 ABI，
// 锁文件里存在但构建未请求的条目（如 x86_64_release）在 STRICT 下会直接报
// "Did not resolve ... which is part of the dependency lock state" 并中断构建。
// LENIENT 仍优先使用锁定版本，只是解析结果不一致时不阻断构建。
// 需要刷新锁文件时：cd android && ./gradlew :app:dependencies --write-locks
dependencyLocking {
    lockMode.set(org.gradle.api.artifacts.dsl.LockMode.LENIENT)
}

// DependencyLockingHandler 没有 lockConfiguration(String)，选择性锁定只能用
// ResolutionStrategy.activateDependencyLocking()；configureEach 可安全覆盖 AGP 延迟创建的配置。
val lockedVariantClasspaths =
    setOf(
        "debugCompileClasspath",
        "debugRuntimeClasspath",
        "profileCompileClasspath",
        "profileRuntimeClasspath",
        "releaseCompileClasspath",
        "releaseRuntimeClasspath",
    )

configurations.configureEach {
    if (name in lockedVariantClasspaths) {
        resolutionStrategy.activateDependencyLocking()
    }
}
