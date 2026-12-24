pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

// `gradlew updateDaemonJvm` writes the daemon JVM criteria with a JDK download
// URL per platform; resolving them needs a toolchain download repository, which
// Gradle does not ship. The Foojay convention plugin is the one its manual shows.
plugins {
    id("org.gradle.toolchains.foojay-resolver-convention").version("1.0.0")
}

dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
    }
}

// The fold, from the spec repo's Kotlin package: a composite build
// substitutes the org.openworldformat:openworldformat dependency with
// the local sources until the package publishes to Maven Central —
// the same "path dep until it publishes" note worldprobe carries.
includeBuild("../../openworldformat/kotlin")

include(":app")
rootProject.name = "worldwalk"
