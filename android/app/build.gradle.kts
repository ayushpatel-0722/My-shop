import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.megabaskethub"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    val keystorePropertiesFile = rootProject.file("key.properties")
    val keystoreProperties = Properties()
    if (keystorePropertiesFile.exists()) {
        keystoreProperties.load(FileInputStream(keystorePropertiesFile))
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.example.megabaskethub"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildFeatures {
        resValues = true
    }

    signingConfigs {
        create("uat") {
            val path = keystoreProperties.getProperty("uat.storeFile")
            if (!path.isNullOrBlank()) {
                storeFile = file(path)
                storePassword = keystoreProperties.getProperty("uat.storePassword")
                keyAlias = keystoreProperties.getProperty("uat.keyAlias")
                keyPassword = keystoreProperties.getProperty("uat.keyPassword")
            }
        }
        create("prod") {
            val path = keystoreProperties.getProperty("prod.storeFile")
            if (!path.isNullOrBlank()) {
                storeFile = file(path)
                storePassword = keystoreProperties.getProperty("prod.storePassword")
                keyAlias = keystoreProperties.getProperty("prod.keyAlias")
                keyPassword = keystoreProperties.getProperty("prod.keyPassword")
            }
        }
    }

    // ── Flavor configuration ───────────────────────────────────────────
    flavorDimensions += "environment"

    productFlavors {
        create("uat") {
            dimension = "environment"
            // The applicationId stays as "com.example.megabaskethub" to match
            // the existing Firebase project registration. When registering
            // "com.example.megabaskethub.uat" separately, uncomment:
            // applicationIdSuffix = ".uat"
            resValue("string", "app_name", "Mega Basket Hub UAT")
            signingConfig = if (signingConfigs.getByName("uat").storeFile != null) {
                signingConfigs.getByName("uat")
            } else {
                signingConfigs.getByName("debug")
            }
        }
        create("prod") {
            dimension = "environment"
            resValue("string", "app_name", "Mega Basket Hub")
            signingConfig = if (signingConfigs.getByName("prod").storeFile != null) {
                signingConfigs.getByName("prod")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    buildTypes {
        debug {
            if (keystorePropertiesFile.exists()) {
                signingConfig = null
            }
        }
        findByName("profile")?.apply {
            if (keystorePropertiesFile.exists()) {
                signingConfig = null
            }
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            if (!keystorePropertiesFile.exists()) {
                signingConfig = signingConfigs.getByName("debug")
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
