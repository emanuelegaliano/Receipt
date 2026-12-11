import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Chiave di firma release: percorso e password stanno in android/key.properties,
// escluso da git (vedi android/key.properties.example). Senza quel file la
// release viene firmata con la chiave di debug e non può aggiornare un'app
// installata con quella vera.
val keyProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}
val hasReleaseKey = keyProperties.getProperty("storeFile") != null

android {
    namespace = "it.manu.receipt_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "it.manu.receipt_app"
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

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            if (hasReleaseKey) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                logger.warn("ATTENZIONE: android/key.properties mancante, release firmata con la chiave di debug")
                signingConfig = signingConfigs.getByName("debug")
            }
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Solo i telefoni a 64 bit: --target-platform android-arm64 vale per
            // le librerie di Flutter, non per quelle dei plugin (ONNX Runtime
            // portava anche x86_64 e armeabi-v7a, 55 MB in più). La build di
            // debug resta per tutti, così gira su qualsiasi emulatore. Funziona
            // perché i filtri del plugin di Flutter sono spenti
            // (disable-abi-filtering in gradle.properties).
            ndk {
                abiFilters += listOf("arm64-v8a")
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
    // FileProvider e ActivityResult per l'installazione degli aggiornamenti (MainActivity).
    implementation("androidx.core:core:1.18.0")
    implementation("androidx.activity:activity:1.13.0")
    // Richiesta dell'impronta legata alla chiave del Keystore (MainActivity).
    implementation("androidx.biometric:biometric:1.1.0")
}
