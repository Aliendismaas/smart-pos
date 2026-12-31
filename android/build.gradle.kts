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
// Old plugins (flutter_vibrate) still build against Android SDK 30 or
// older, and release builds then fail their resource check (android:attr/
// lStar). Only those are raised; the others keep their own SDK.
subprojects {
    afterEvaluate {
        val android =
            extensions.findByType(com.android.build.gradle.LibraryExtension::class.java)
        val sdk = android?.compileSdk
        if (android != null && sdk != null && sdk < 31) android.compileSdk = 34
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
