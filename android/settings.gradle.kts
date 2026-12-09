pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "Geneva"

// The app, and the narration as two install-time asset packs (Old and New Testament). Play
// delivers install-time packs with the app itself, so the app needs no download code and no
// network permission. One pack may be 1.5 GB; the Old Testament is about 0.9 GB.
include(":app", ":narration_ot", ":narration_nt")
