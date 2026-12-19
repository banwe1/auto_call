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

    // 固定签名（2026-12-04）：CI 会把 keystore 还原到 android/app/debug.keystore
    // （内容来自仓库 Secret ANDROID_DEBUG_KEYSTORE_B64，不入库），这里把默认 debug 签名
    // 配置的 storeFile 指过去，alias/密码沿用 AGP 的 debug 默认值
    // （androiddebugkey / android），仓库中不出现任何密钥文件或密码。
    // 文件不存在时（本地开发）保持 AGP 原有行为：自动生成 ~/.android/debug.keystore。
    // 背景：原先用 actions/cache 缓存 ~/.android/debug.keystore 从未命中，实测 b58/b60/b61
    // 三次构建的 v2 签名证书各不相同，覆盖安装会 INSTALL_FAILED_UPDATE_INCOMPATIBLE。
    signingConfigs {
        findByName("debug")?.let { debugConfig ->
            val stableKeystore = file("debug.keystore")
            if (stableKeystore.exists()) {
                debugConfig.storeFile = stableKeystore
            }
        }
    }
}

// 与 Flutter 3.50 官方模板一致：KGP 2.x 用顶层 kotlin.compilerOptions 设置 JVM target；
// android{} 内的 kotlinOptions 在 KGP 2.4 已移除
kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")

    // 安全修复（Aikido #30697825）：传递依赖把 kotlin-stdlib-jdk7 压到 1.8.0（advisory patched 版本 2.1.0）。
    // 该模块自 Kotlin 1.8.0 起已是空壳，这里对齐 KGP 的 2.4.20。
    constraints {
        implementation("org.jetbrains.kotlin:kotlin-stdlib-jdk7:2.4.20")
    }
}

// 安全修复（Aikido #30697752 / #30697700 / #30697611 / #30697825 / #30697751 等 open_source）：
// 锁定范围限定为真正参与 APK 装配的 variant classpath。
// 原先的 lockAllConfigurations() 会把 AGP / Kotlin 插件的**构建期工具配置**一起写进
// gradle.lockfile（_internal-unified-test-platform-*、kotlinBouncyCastleConfiguration、
// swiftExportClasspathResolvable、kotlinCompilerClasspath / kotlinInternalAbiValidation 等）。
// 这些依赖只在 host 侧运行、不进入 APK，却会被 SCA 当成运行时依赖，扫出
// netty / bouncycastle / protobuf / opentelemetry 的存量漏洞；其版本由
// AGP 9.3.1 / KGP 2.4.20 内部固定，无法通过升级消除。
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
