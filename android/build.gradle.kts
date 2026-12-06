allprojects {
    // 关键（一劳永逸）：Flutter 插件（charset_converter / fluwx / flutter_foreground_task 等）
    // 各自在 android/build.gradle 里带 `buildscript { classpath(AGP) }`，会重新解析一整套
    // Maven Central 传递依赖（含 kotlin-stdlib-jdk8:1.8.20-RC2、grpc、guava、asm 等），
    // 走 repo.maven.apache.org 时被共享 runner IP 限流（429）。这里给所有项目的
    // buildscript 仓库也前置 Google 托管的 Maven Central 镜像，从源头规避该限流。
    buildscript {
        repositories {
            google()
            maven { url = uri("https://maven-central.storage-download.googleapis.com/maven2/") }
            mavenCentral()
        }
    }
    repositories {
        google()
        // 镜像：GitHub Actions 走 Google 托管的 Maven Central 镜像更稳，
        // 可避开 repo.maven.apache.org 对共享 IP 的 429 限流
        // （charset_converter 自带的 AGP 8.1.0 classpath 依赖曾因此解析失败）
        maven { url = uri("https://maven-central.storage-download.googleapis.com/maven2/") }
        mavenCentral()
        maven { url = uri("https://storage.flutter-io.cn/download.flutter.io") }
        maven { url = uri("https://maven.aliyun.com/repository/google") }
        maven { url = uri("https://maven.aliyun.com/repository/public") }
        maven { url = uri("https://jitpack.io") }
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)

    afterEvaluate {
        if (project.plugins.hasPlugin("com.android.library")) {
            val android = project.extensions.getByName("android") as com.android.build.gradle.LibraryExtension
            if (android.namespace == null) {
                android.namespace = project.group.toString().ifBlank { "dev.isar.isar_flutter_libs" }
            }
            android.compileSdk = 36
            android.defaultConfig.minSdk = 24
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
