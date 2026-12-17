import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Internal test builds use a separate application id and an internal keystore
// injected from protected CI secrets. Production releases require the separate
// production keystore; neither signing key is stored in the repository.
// F-Droid builds remain unsigned so fdroidserver can sign them after its
// reproducible-build verification.
val internalBuild = System.getenv("LATCH_INTERNAL_BUILD") == "true"
val fDroidBuild = System.getenv("LATCH_FDROID_BUILD") == "true"
if (internalBuild && fDroidBuild) {
    throw GradleException("LATCH_INTERNAL_BUILD and LATCH_FDROID_BUILD cannot both be true")
}
val internalKeystorePath = System.getenv("LATCH_INTERNAL_KEYSTORE").orEmpty().trim()
val internalStorePassword = System.getenv("LATCH_INTERNAL_STORE_PASSWORD").orEmpty()
val internalKeyAlias = System.getenv("LATCH_INTERNAL_KEY_ALIAS").orEmpty()
val internalKeyPassword = System.getenv("LATCH_INTERNAL_KEY_PASSWORD").orEmpty()
val internalStoreType = System.getenv("LATCH_INTERNAL_STORE_TYPE").orEmpty().trim()
val internalKeystoreFile =
    if (internalKeystorePath.isNotEmpty()) file(internalKeystorePath) else null
val hasInternalSigning =
    internalKeystorePath.isNotEmpty() &&
        internalStorePassword.isNotEmpty() &&
        internalKeyAlias.isNotEmpty() &&
        internalKeyPassword.isNotEmpty()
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
        create("internal") {
            if (hasInternalSigning) {
                storeFile = file(internalKeystorePath)
                storePassword = internalStorePassword
                keyAlias = internalKeyAlias
                keyPassword = internalKeyPassword
                storeType = if (internalStoreType.isNotEmpty()) internalStoreType else "PKCS12"
            } else {
                storeFile = file("internal-release-signing-not-configured.keystore")
                storePassword = ""
                keyAlias = ""
                keyPassword = ""
            }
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
        ndk {
            abiFilters += "arm64-v8a"
        }
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            if (!fDroidBuild) {
                signingConfig = if (internalBuild) {
                    signingConfigs.getByName("internal")
                } else {
                    signingConfigs.getByName("production")
                }
            }
        }
    }

    packaging {
        jniLibs {
            excludes += listOf(
                "lib/armeabi/**",
                "lib/armeabi-v7a/**",
                "lib/x86/**",
                "lib/x86_64/**",
                "lib/mips/**",
                "lib/mips64/**",
                "lib/riscv64/**",
            )
        }
    }
}

tasks.matching { task ->
    task.name.contains("Release") &&
        (task.name.startsWith("assemble") ||
            task.name.startsWith("bundle") ||
            task.name.startsWith("package") ||
            task.name.startsWith("sign"))
}.configureEach {
    doFirst {
        if (!fDroidBuild) {
            if (internalBuild) {
                if (!hasInternalSigning || internalKeystoreFile?.exists() != true) {
                    throw GradleException(
                        "Internal release requires LATCH_INTERNAL_KEYSTORE, " +
                            "LATCH_INTERNAL_STORE_PASSWORD, LATCH_INTERNAL_KEY_ALIAS and " +
                            "LATCH_INTERNAL_KEY_PASSWORD; inject the keystore from protected CI secrets",
                    )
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
