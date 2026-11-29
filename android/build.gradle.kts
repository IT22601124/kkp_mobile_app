@file:Suppress("UnstableApiUsage", "DEPRECATION")

plugins {
    id("com.google.gms.google-services") version "4.4.2" apply false
}

System.setProperty("com.android.build.gradle.overridePathCheck", "true")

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

    plugins.withId("com.android.library") {
        val androidComponents = project.extensions.findByType(com.android.build.api.variant.LibraryAndroidComponentsExtension::class.java)
        androidComponents?.beforeVariants { variantBuilder ->
            (variantBuilder as? com.android.build.api.variant.HasHostTestsBuilder)
                ?.hostTests
                ?.get(com.android.build.api.variant.HostTestBuilder.UNIT_TEST_TYPE)
                ?.enable = false
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
