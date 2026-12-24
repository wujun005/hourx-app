import java.util.Properties
import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val uploadPropertiesFile = rootProject.file("key.properties")
val uploadProperties = Properties().apply {
    if (uploadPropertiesFile.exists()) uploadPropertiesFile.inputStream().use { load(it) }
}
val hasUploadKey = listOf("storeFile", "storePassword", "keyAlias", "keyPassword").all {
    !uploadProperties.getProperty(it).isNullOrBlank()
}
if (gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) } && !hasUploadKey) {
    throw GradleException("Release signing is not configured. Create android/key.properties from key.properties.example using the HourX upload key. A debug-signed release cannot be uploaded to Google Play.")
}

val dartDefines = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(',')
    .filter(String::isNotEmpty)
    .map { String(Base64.getDecoder().decode(it), Charsets.UTF_8) }
    .associate { it.substringBefore('=') to it.substringAfter('=') }

val firebaseResources = mapOf(
    "google_app_id" to dartDefines["HOURX_FCM_ANDROID_APP_ID"],
    "google_api_key" to dartDefines["HOURX_FCM_ANDROID_API_KEY"],
    "project_id" to dartDefines["HOURX_FCM_PROJECT_ID"],
    "gcm_defaultSenderId" to dartDefines["HOURX_FCM_SENDER_ID"],
)

android {
    namespace = "com.hourxportal.home"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.hourxportal.home"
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
        manifestPlaceholders["hourxMapsApiKey"] = dartDefines["GOOGLE_MAPS_ANDROID_API_KEY"].orEmpty()
        if (firebaseResources.values.all { !it.isNullOrBlank() }) {
            firebaseResources.forEach { (name, value) -> resValue("string", name, requireNotNull(value)) }
        }
    }

    buildFeatures {
        resValues = true
    }

    signingConfigs {
        if (hasUploadKey) {
            create("release") {
                storeFile = file(uploadProperties.getProperty("storeFile"))
                storePassword = uploadProperties.getProperty("storePassword")
                keyAlias = uploadProperties.getProperty("keyAlias")
                keyPassword = uploadProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            if (hasUploadKey) signingConfig = signingConfigs.getByName("release")
        }
    }

}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("com.google.android.libraries.places:places:4.2.0")
}

flutter {
    source = "../.."
}
