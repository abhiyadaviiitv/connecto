import com.android.build.api.variant.LibraryAndroidComponentsExtension

plugins {
    id("com.android.application") apply false
}

allprojects {
    repositories {
        google()
        mavenCentral()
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

    // Agora and its Iris dependency declare API 31, but their AndroidX dependencies require API 34 or newer.
    if (name == "agora_rtc_engine" || name == "iris_method_channel") {
        val checkoutId = Integer.toHexString(rootProject.projectDir.canonicalPath.hashCode())
        val nativeRoot = File(System.getProperty("java.io.tmpdir"), "connecto-native/$checkoutId/$name")
        // OneDrive can lock the CMake outputs while Gradle replaces them.
        if (rootProject.projectDir.absolutePath.contains("OneDrive", ignoreCase = true)) {
            project.layout.buildDirectory.set(nativeRoot.resolve("build"))
        }
        pluginManager.withPlugin("com.android.library") {
            extensions.getByType<LibraryAndroidComponentsExtension>().finalizeDsl {
                it.compileSdk = 36
                // Pub shares each plugin checkout across Flutter projects.
                // Keep CMake's working files with this checkout's build output.
                it.externalNativeBuild.cmake.buildStagingDirectory(
                    nativeRoot.resolve("cmake-staging")
                )
            }
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
