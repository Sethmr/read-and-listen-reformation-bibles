import java.util.Properties
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
}

// The Bible text and the word timings are the files the iOS app bundles, read from
// ../Geneva/Resources at build time. Nothing is copied into git twice. The Geneva marginal
// notes (notes-*.json) are never taken: they stay out of every store build (legal ledger
// item 171).
val bibleResources = rootProject.layout.projectDirectory.dir("../Geneva/Resources")

// One app per Bible (docs/SIBLINGS.md). Each is a product flavor of the dimension "edition":
// its own application id, its own data folder, and, for a sibling, its own resources (strings in
// its language, launcher icon) and credits laid over src/main. "geneva" is the English app and
// reads exactly what it read before there were flavors.
// `language` is the edition's interface language (Editions/<id>/edition.json), for what the app
// formats itself rather than reads from its string table: the names of the weekdays.
// Version: every edition is 1.2 (versionCode 2), the release that brings the widget, the study
// reminder and Android TV to all four. A versionCode only ever goes up.
class Edition(val flavor: String, val applicationId: String, val versionCode: Int, val versionName: String, val folder: String?, val language: String)
val editions = listOf(
    Edition("geneva", "com.manugames.geneva", 2, "1.2", null, "en"),
    Edition("reinavalera", "com.manugames.reinavalera", 2, "1.2", "../Editions/reinavalera", "es"),
    Edition("diodati", "com.manugames.diodati", 2, "1.2", "../Editions/diodati", "it"),
    Edition("martin", "com.manugames.martin", 2, "1.2", "../Editions/martin", "fr"),
)
fun Edition.data() = folder?.let { rootProject.layout.projectDirectory.dir("$it/Bundle") } ?: bibleResources

abstract class SyncAssets : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val files: ConfigurableFileCollection

    @get:Input
    abstract val into: Property<String>

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @get:Inject
    abstract val fs: FileSystemOperations

    @TaskAction
    fun run() {
        val target = into.get()
        fs.sync {
            from(files)
            into(outputDir.dir(target))
        }
    }
}

fun String.capitalized() = replaceFirstChar { it.uppercase() }

val syncBibleData = editions.associate { edition ->
    edition.flavor to tasks.register<SyncAssets>("syncBibleData${edition.flavor.capitalized()}") {
        files.from(edition.data().asFileTree.matching { include("bible-index.json", "bible-*.json", "timing-*.json", "reading-plans.json", "glossary.json") })
        // The scripture notifications' curated verses: one list for every edition (references only).
        files.from(rootProject.file("../Editions/scripture-verses.json"))
        into.set("data")
        outputDir.set(layout.buildDirectory.dir("generated/bibleData/${edition.flavor}"))
    }
}

// The launcher's static app shortcuts (shortcuts.xml beside this file). A shortcut's intent must
// name its package in plain text, so each edition gets its own copy with its application id.
abstract class ShortcutsTask : DefaultTask() {
    @get:InputFile
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val template: RegularFileProperty

    @get:Input
    abstract val applicationId: Property<String>

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @TaskAction
    fun run() {
        val text = template.get().asFile.readText().replace("\"APPLICATION_ID", "\"" + applicationId.get())
        check("APPLICATION_ID\"" !in text && "APPLICATION_ID:" !in text) { "shortcuts.xml: a package name was left unreplaced" }
        val out = outputDir.file("xml/shortcuts.xml").get().asFile
        out.parentFile.mkdirs()
        out.writeText(text)
    }
}

val shortcutsXml = editions.associate { edition ->
    edition.flavor to tasks.register<ShortcutsTask>("shortcutsXml${edition.flavor.capitalized()}") {
        template.set(layout.projectDirectory.file("shortcuts.xml"))
        applicationId.set(edition.applicationId)
        outputDir.set(layout.buildDirectory.dir("generated/shortcuts/${edition.flavor}"))
    }
}

// The size of the narration, so the download card can state it before anything is downloaded
// (docs/NARRATION_DOWNLOAD.md): `data/narration-sizes.json`, the same shape tools/build_asset_packs.py
// writes for iOS. Worked out from the edition's audio files and word timings when the audio is on
// this Mac (it is not in git); otherwise the edition's committed narration-sizes.json is taken, if
// it has one.
abstract class NarrationSizesTask : DefaultTask() {
    /** Audio file name to its bytes. A listing, not the files, so 1.2 GB is not hashed on every build. */
    @get:Input
    abstract val audio: MapProperty<String, Long>

    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val timings: ConfigurableFileCollection

    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val fallback: ConfigurableFileCollection

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @TaskAction
    fun run() {
        val out = outputDir.file("data/narration-sizes.json").get().asFile
        out.parentFile.mkdirs()
        val audio = audio.get()
        if (audio.isEmpty()) {
            val committed = fallback.files.firstOrNull { it.isFile }
            if (committed != null) committed.copyTo(out, overwrite = true) else out.delete()
            return
        }
        val books = sortedMapOf<String, Long>()
        for ((name, bytes) in audio) {
            val book = name.substringBefore('-')
            books[book] = (books[book] ?: 0L) + bytes
        }
        var ms = 0L
        var voice = ""
        for (file in timings.files.sortedBy { it.name }) {
            @Suppress("UNCHECKED_CAST")
            val timing = groovy.json.JsonSlurper().parse(file) as Map<String, Any?>
            if (voice.isEmpty()) voice = timing["voice"] as? String ?: ""
            for (track in timing["tracks"] as? List<Map<String, Any?>> ?: emptyList()) ms += (track["ms"] as Number).toLong()
        }
        val json = groovy.json.JsonOutput.toJson(sortedMapOf("books" to books, "seconds" to ms / 1000, "voice" to voice))
        out.writeText(json + "\n")
        logger.lifecycle("narration-sizes.json: ${books.size} books, ${"%.2f".format(books.values.sum() / 1e9)} GB, ${ms / 3_600_000} hours")
    }
}

val narrationSizes = editions.associate { edition ->
    edition.flavor to tasks.register<NarrationSizesTask>("narrationSizes${edition.flavor.capitalized()}") {
        val dir = edition.data().dir("Audio").asFile
        audio.set(provider {
            (dir.listFiles() ?: emptyArray()).filter { it.name.endsWith(".m4a") }.associate { it.name to it.length() }
        })
        timings.from(edition.data().asFileTree.matching { include("timing-*.json") })
        fallback.from(edition.data().file("narration-sizes.json"))
        outputDir.set(layout.buildDirectory.dir("generated/narrationSizes/${edition.flavor}"))
    }
}

// Debug builds are installed as a plain APK, which carries no asset pack, so they take a few
// chapters of narration into the app itself: enough to test listening, a chapter change, a
// book change and the end of the Bible. (An edition whose narration is not made yet has fewer.)
// With audio inside it the app never offers the download. `-Pgeneva.debugAudio=false` leaves it
// out, for a debug bundle tried with bundletool's local testing (docs/NARRATION_DOWNLOAD.md).
val debugAudio = providers.gradleProperty("geneva.debugAudio").orNull != "false"
val syncDebugAudio = editions.associate { edition ->
    edition.flavor to tasks.register<SyncAssets>("syncDebugAudio${edition.flavor.capitalized()}") {
        files.from(edition.data().dir("Audio").asFileTree.matching {
            include("GEN-001.m4a", "GEN-002.m4a", "GEN-050.m4a", "EXO-001.m4a", "PSA-023.m4a", "PSA-117.m4a",
                    "JHN-001.m4a", "JHN-003.m4a", "ROM-008.m4a", "3JN-001.m4a", "JUD-001.m4a", "REV-021.m4a", "REV-022.m4a")
        })
        into.set("audio")
        outputDir.set(layout.buildDirectory.dir("generated/debugAudio/${edition.flavor}"))
    }
}

// The upload key (Play App Signing). The path and alias come from the gitignored
// keystore.properties beside settings.gradle.kts; the password only from the environment, so
// no secret is ever in a file here. Without them a release build is left unsigned.
val uploadProps = Properties().apply {
    providers.fileContents(rootProject.layout.projectDirectory.file("keystore.properties")).asText.orNull?.let { load(it.reader()) }
}
// Google Play's In-App Review card (the rating prompt). Off until the legal gate and Seth say
// yes: without `-Pgeneva.inAppReview=true` the Play library is not in the build at all and the
// prompt's rule runs with nothing to ask (src/noreview/). docs/ANDROID_PARITY.md.
val inAppReview: Boolean = providers.gradleProperty("geneva.inAppReview").orNull == "true"
// A Google Cast prototype (docs/CASTING.md): the narration sent to a Cast TV or speaker. Off: the
// published policy says the apps contain no third-party SDKs, and the Cast SDK is one, so it
// waits for a policy change, the legal gate and Seth's yes. Without `-Pgeneva.cast=true` the
// Cast SDK is not in the build and the app keeps no INTERNET permission (src/nocast/).
val cast: Boolean = providers.gradleProperty("geneva.cast").orNull == "true"

val uploadPassword: String? = providers.environmentVariable("GENEVA_UPLOAD_STORE_PASSWORD").orNull?.takeIf { it.isNotEmpty() }
val uploadStore: String? = uploadProps.getProperty("storeFile")?.takeIf { it.isNotEmpty() }

android {
    namespace = "com.manugames.geneva"
    compileSdk = 37

    defaultConfig {
        applicationId = "com.manugames.geneva"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"
        // The accessibility UI tests (src/androidTest/, docs/ACCESSIBILITY-ANDROID.md), on an emulator.
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    flavorDimensions += "edition"
    productFlavors {
        for (edition in editions) {
            create(edition.flavor) {
                dimension = "edition"
                applicationId = edition.applicationId
                versionCode = edition.versionCode
                versionName = edition.versionName
                resValue("string", "edition_language", edition.language)
            }
        }
    }

    sourceSets {
        getByName("main").kotlin.srcDir(if (inAppReview) "src/review/kotlin" else "src/noreview/kotlin")
        getByName("main").kotlin.srcDir(if (cast) "src/cast/kotlin" else "src/nocast/kotlin")
        for (edition in editions) {
            val folder = edition.folder ?: continue
            getByName(edition.flavor) {
                res.srcDir(rootProject.file("$folder/android/res"))
                assets.srcDir(rootProject.file("$folder/android/assets"))
            }
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
        resValues = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
    }

    // The narration: two on-demand packs, downloaded through Google Play only when the reader
    // says yes (docs/NARRATION_DOWNLOAD.md).
    assetPacks += listOf(":narration_ot", ":narration_nt")

    signingConfigs {
        if (uploadStore != null && uploadPassword != null) {
            create("upload") {
                storeFile = file(uploadStore)
                storePassword = uploadPassword
                keyAlias = uploadProps.getProperty("keyAlias") ?: "upload"
                keyPassword = uploadPassword
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.findByName("upload")
        }
    }

    packaging {
        resources.excludes += setOf("META-INF/{AL2.0,LGPL2.1}", "META-INF/*.kotlin_module")
    }

    testOptions {
        unitTests.isReturnDefaultValues = true
    }
}

androidComponents {
    onVariants { variant ->
        val flavor = variant.flavorName ?: "geneva"
        variant.sources.assets?.addGeneratedSourceDirectory(syncBibleData.getValue(flavor), SyncAssets::outputDir)
        variant.sources.assets?.addGeneratedSourceDirectory(narrationSizes.getValue(flavor), NarrationSizesTask::outputDir)
        variant.sources.res?.addGeneratedSourceDirectory(shortcutsXml.getValue(flavor), ShortcutsTask::outputDir)
        // The Cast prototype's manifest: the INTERNET permission it needs to serve the audio to
        // the TV on the home network, and the Cast SDK's options provider.
        if (cast) variant.sources.manifests.addStaticManifestFile("src/cast/AndroidManifest.xml")
        if (variant.buildType == "debug" && debugAudio) {
            variant.sources.assets?.addGeneratedSourceDirectory(syncDebugAudio.getValue(flavor), SyncAssets::outputDir)
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_21)
    }
}

// Unit tests read the real Bible data straight from the iOS resources.
tasks.withType<Test>().configureEach {
    systemProperty("geneva.resources", bibleResources.asFile.absolutePath)
    // The sibling editions' data, for the tests of what an edition's data can change.
    systemProperty("geneva.editions", rootProject.file("../Editions").absolutePath)
    // The tests read those files at run time; named as inputs, a change to them (the curated verses,
    // a Bible's text) runs the tests again instead of reusing cached results.
    inputs.files(
        fileTree(bibleResources) { include("**/*.json"); exclude("**/Audio/**") },
        fileTree(rootProject.file("../Editions")) { include("*.json", "*/Bundle/**/*.json"); exclude("**/Audio/**") },
    ).withPathSensitivity(PathSensitivity.RELATIVE).withPropertyName("bibleData")
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2026.09.00")
    implementation(composeBom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.13.0")
    implementation("androidx.core:core-ktx:1.19.1")
    implementation("androidx.media3:media3-exoplayer:1.11.1")
    implementation("androidx.media3:media3-session:1.11.1")
    // Where a foldable's hinge is, so a spread's gutter sits on it (ui/reader/ReaderScreen.kt).
    implementation("androidx.window:window:1.5.1")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.11.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    if (inAppReview) implementation("com.google.android.play:review:2.0.2")
    if (cast) {
        implementation("com.google.android.gms:play-services-cast-framework:22.1.0")
        implementation("androidx.mediarouter:mediarouter:1.8.1")
    }
    // The "Today's reading" widget, in every edition (widget/TodayWidget.kt).
    implementation("androidx.glance:glance-appwidget:1.2.0")
    // Play Asset Delivery: asks Google Play for the narration packs. No network code of ours; it
    // adds a foreground "dataSync" service of its own to unpack a pack into the app's storage.
    implementation("com.google.android.play:asset-delivery-ktx:2.3.0")

    testImplementation("junit:junit:4.13.2")
    // Each screen's semantics, with Google's Accessibility Test Framework through Compose's own
    // integration; test code only, nothing of it in the app.
    androidTestImplementation(composeBom)
    androidTestImplementation("androidx.compose.ui:ui-test-junit4")
    androidTestImplementation("androidx.compose.ui:ui-test-junit4-accessibility")
    // Espresso 3.8 and runner 1.8 (alpha): the 3.7 that Compose's test library brings stops at
    // a method Android 17 removed (InputManager.getInstance).
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("androidx.test:runner:1.8.0-alpha04")
    androidTestImplementation("androidx.test:core-ktx:1.8.0-alpha04")
    androidTestImplementation("androidx.test.espresso:espresso-core:3.8.0-alpha04")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.11.0")
}
