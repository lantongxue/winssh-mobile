import java.io.File
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "net.winssh.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "net.winssh.app"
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

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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

// ---- Rust 引擎自动交叉编译（与 iOS "Build Rust Engine" script phase 对等）----
// preBuild 前经 cargo-ndk 产出 src/main/jniLibs/<abi>/libwinssh_engine.so；
// cargo 增量编译，无变更时秒级空转。依赖环境：rustup + cargo-ndk + NDK
// （版本 = flutter.ndkVersion），见 scripts/build-rust.sh 与 docs/m0-device-walkthrough.md §0。
val rustRepoRoot = rootProject.projectDir.parentFile
val rustNdkHome: String? = run {
    val props = Properties()
    val localProps = rootProject.file("local.properties")
    if (localProps.exists()) localProps.inputStream().use { props.load(it) }
    val sdkDir = props.getProperty("sdk.dir")
        ?: System.getenv("ANDROID_HOME")
        ?: System.getenv("ANDROID_SDK_ROOT")
    val ndkVer = extensions.getByType<com.android.build.api.dsl.ApplicationExtension>().ndkVersion
    if (sdkDir != null) File(sdkDir, "ndk/$ndkVer").absolutePath else null
}

val buildRustEngine by tasks.registering(Exec::class) {
    group = "winssh"
    description = "cargo-ndk 交叉编译 Rust 引擎到 jniLibs（arm64-v8a / armeabi-v7a）"
    workingDir = rustRepoRoot
    rustNdkHome?.let { environment("ANDROID_NDK_HOME", it) }
    commandLine("sh", "scripts/build-rust.sh", "android")
}

// preBuild 的创建时机随 AGP 版本变化，configureEach 保证依赖一定挂得上。
tasks.configureEach {
    if (name == "preBuild") {
        dependsOn(buildRustEngine)
    }
}
