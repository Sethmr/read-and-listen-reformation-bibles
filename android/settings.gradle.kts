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

// The app, and the narration as two on-demand asset packs (Old and New Testament), which Google
// Play downloads only when the reader says yes in the app (docs/NARRATION_DOWNLOAD.md). The app
// asks through Play's asset-delivery library and has no network code or permission of its own.
// One pack may be 1.5 GB; the Old Testament is about 0.9 GB.
include(":app", ":narration_ot", ":narration_nt")
