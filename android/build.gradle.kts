allprojects {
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
