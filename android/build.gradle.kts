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
}
subprojects {
    // Plugins such as `jni` (pulled in by `path_provider_android`) set
    // `ndkVersion = flutter.ndkVersion`, which pins whatever NDK the Flutter tool
    // currently prefers. Only one NDK is installed here (27.0.12077973), so apply
    // that version to every Android module instead of downloading a second NDK.
    // Registered before the module is evaluated, so it runs after each module's
    // own `android {}` block but before AGP finalises variants.
    afterEvaluate {
        val android = extensions.findByType(com.android.build.gradle.BaseExtension::class.java)
        if (android != null && android.ndkVersion != "27.0.12077973") {
            android.ndkVersion = "27.0.12077973"
        }
    }
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
