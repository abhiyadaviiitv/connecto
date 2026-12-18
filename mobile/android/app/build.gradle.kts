import java.net.URI
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val hasMainGoogleServices = file("google-services.json").isFile
val brandGoogleServices = listOf("brandA", "brandB", "brandC").associateWith {
    file("src/$it/google-services.json").isFile
}
if (hasMainGoogleServices || brandGoogleServices.values.any { it }) {
    apply(plugin = "com.google.gms.google-services")
    tasks.configureEach {
        val brand = brandGoogleServices.keys.firstOrNull {
            name.startsWith("process" + it.replaceFirstChar(Char::uppercase))
                && name.endsWith("GoogleServices")
        }
        if (brand != null) {
            onlyIf { brandGoogleServices.getValue(brand) || (brand == "brandA" && hasMainGoogleServices) }
        }
    }
}


abstract class PrepareMaskModel : DefaultTask() {
    @get:Input
    abstract val modelUrl: Property<String>

    @get:Input
    abstract val sha256: Property<String>

    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty

    @TaskAction
    fun downloadModel() {
        val folder = outputDirectory.get().asFile.toPath()
        Files.createDirectories(folder)
        val download = Files.createTempFile(folder, "mask-model-", ".part")
        try {
            val connection = URI(modelUrl.get()).toURL().openConnection().apply {
                connectTimeout = 15_000
                readTimeout = 60_000
            }
            connection.getInputStream().use { input ->
                Files.copy(input, download, StandardCopyOption.REPLACE_EXISTING)
            }
            val checksum = MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(download))
                .joinToString("") { "%02x".format(it.toInt() and 0xff) }
            check(checksum == sha256.get()) { "The downloaded MediaPipe model has an unexpected checksum." }
            Files.move(download, folder.resolve("selfie_multiclass.tflite"), StandardCopyOption.REPLACE_EXISTING)
        } finally {
            Files.deleteIfExists(download)
        }
    }
}

val prepareMaskModel by tasks.registering(PrepareMaskModel::class) {
    modelUrl.set("https://storage.googleapis.com/mediapipe-models/image_segmenter/selfie_multiclass_256x256/float32/1/selfie_multiclass_256x256.tflite")
    sha256.set("c6748b1253a99067ef71f7e26ca71096cd449baefa8f101900ea23016507e0e0")
    outputDirectory.set(layout.buildDirectory.dir("generated/maskAssets"))
}

androidComponents {
    onVariants { variant ->
        variant.sources.assets?.addGeneratedSourceDirectory(prepareMaskModel, PrepareMaskModel::outputDirectory)
    }
}

val releaseSigningFile = rootProject.file("key.properties")
val releaseSigning = if (releaseSigningFile.isFile) {
    Properties().apply { releaseSigningFile.inputStream().use { load(it) } }
} else {
    null
}

android {
    namespace = "com.example.connecto_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion


    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.connecto_mobile"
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

    flavorDimensions += "brand"
    productFlavors {
        create("brandA") {
            dimension = "brand"
            manifestPlaceholders["connectoAppName"] = "Connecto"
        }
        create("brandB") {
            dimension = "brand"
            applicationIdSuffix = ".brandb"
            manifestPlaceholders["connectoAppName"] = "Connecto B"
        }
        create("brandC") {
            dimension = "brand"
            applicationIdSuffix = ".brandc"
            manifestPlaceholders["connectoAppName"] = "Connecto C"
        }
    }

    val releaseKey = releaseSigning?.let { properties ->
        signingConfigs.create("release") {
            fun requiredProperty(name: String): String =
                properties.getProperty(name)?.takeIf { it.isNotBlank() }
                    ?: error("Missing $name in android/key.properties.")
            storeFile = rootProject.file(requiredProperty("storeFile"))
            storePassword = requiredProperty("storePassword")
            keyAlias = requiredProperty("keyAlias")
            keyPassword = requiredProperty("keyPassword")
        }
    }

    buildTypes {
        release {
            signingConfig = releaseKey
            proguardFiles("proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation(project(":firebase_messaging"))
    implementation(platform("com.google.firebase:firebase-bom:35.2.0"))
    implementation("com.google.firebase:firebase-messaging")
    implementation("com.google.mediapipe:tasks-vision:0.10.32")
}

flutter {
    source = "../.."
}
