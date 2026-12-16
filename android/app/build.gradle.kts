plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Internal test builds use a separate application id and the fixed CI debug
// keystore. Production releases require a private keystore injected from the
// protected release environment and fail closed when it is missing.
val internalBuild = System.getenv("LATCH_INTERNAL_BUILD") == "true"
val ciDebugKeystore = file("ci-debug.p12")
val releaseKeystorePath = System.getenv("LATCH_RELEASE_KEYSTORE").orEmpty().trim()
val releaseStorePassword = System.getenv("LATCH_RELEASE_STORE_PASSWORD").orEmpty()
val releaseKeyAlias = System.getenv("LATCH_RELEASE_KEY_ALIAS").orEmpty()
val releaseKeyPassword = System.getenv("LATCH_RELEASE_KEY_PASSWORD").orEmpty()
val releaseStoreType = System.getenv("LATCH_RELEASE_STORE_TYPE").orEmpty().trim()
val releaseKeystoreFile =
    if (releaseKeystorePath.isNotEmpty()) file(releaseKeystorePath) else null
val hasReleaseSigning =
    releaseKeystorePath.isNotEmpty() &&
        releaseStorePassword.isNotEmpty() &&
        releaseKeyAlias.isNotEmpty() &&
        releaseKeyPassword.isNotEmpty()

android {
    namespace = "com.latch.latch"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    signingConfigs {
        create("ciDebug") {
            storeFile = ciDebugKeystore
            storePassword = "android"
            keyAlias = "latch-ci"
            keyPassword = "android"
            storeType = "PKCS12"
        }
        create("production") {
            if (hasReleaseSigning) {
                storeFile = file(releaseKeystorePath)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
                if (releaseStoreType.isNotEmpty()) {
                    storeType = releaseStoreType
                }
            } else {
                // Placeholder keeps configuration valid for debug builds; release
                // validation rejects the build before packaging.
                storeFile = file("production-release-signing-not-configured.keystore")
                storePassword = ""
                keyAlias = ""
                keyPassword = ""
            }
        }
    }

    defaultConfig {
        applicationId = if (internalBuild) "com.latch.latch.internal" else "com.latch.latch"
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
            signingConfig = if (internalBuild) {
                signingConfigs.getByName("ciDebug")
            } else {
                signingConfigs.getByName("production")
            }
        }
    }
}

gradle.taskGraph.whenReady { taskGraph ->
    val buildsRelease = taskGraph.allTasks.any { task ->
        task.name.contains("Release") &&
            (task.name.startsWith("assemble") ||
                task.name.startsWith("bundle") ||
                task.name.startsWith("package") ||
                task.name.startsWith("sign"))
    }
    if (buildsRelease) {
        if (internalBuild) {
            if (!ciDebugKeystore.exists()) {
                throw GradleException("Internal release requires android/app/ci-debug.p12")
            }
        } else if (!hasReleaseSigning || releaseKeystoreFile?.exists() != true) {
            throw GradleException(
                "Production release requires LATCH_RELEASE_KEYSTORE, " +
                    "LATCH_RELEASE_STORE_PASSWORD, LATCH_RELEASE_KEY_ALIAS and " +
                    "LATCH_RELEASE_KEY_PASSWORD; internal builds must set LATCH_INTERNAL_BUILD=true",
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

dependencies {
    implementation("androidx.appcompat:appcompat:1.7.0")
}
