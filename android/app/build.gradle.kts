plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "br.netme.netme"
    compileSdk = flutter.compileSdkVersion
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
        applicationId = "br.netme.netme"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        externalNativeBuild.cmake.arguments += "-DANDROID_STL=c++_static"
    }

    // Tradutor de legendas.
    externalNativeBuild.cmake.path = file("../../native/translator/CMakeLists.txt")

    // O motor de vídeo vem para todos os processadores; leva só os da compilação.
    val abis = mapOf("android-arm" to "armeabi-v7a", "android-arm64" to "arm64-v8a", "android-x64" to "x86_64")
    val targets = (project.findProperty("target-platform") as String?)?.split(",")?.mapNotNull { abis[it] }
    if (!targets.isNullOrEmpty()) {
        packaging.jniLibs.excludes += (abis.values + "x86" - targets.toSet()).map { "lib/$it/**" }
    }

    // O Play Protect bloqueia, sem opção de continuar, o APK aberto no próprio aparelho que
    // declara acesso a notificações, e a detecção precisa dele. Por isso ela só entra com
    // `flutter build apk -P deteccao=true`, para instalar pelo cabo.
    if (project.findProperty("deteccao") == "true") {
        sourceSets.getByName("release").manifest.srcFile("src/deteccao/AndroidManifest.xml")
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
