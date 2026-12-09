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
class Edition(val flavor: String, val applicationId: String, val versionCode: Int, val versionName: String, val folder: String?)
val editions = listOf(
    Edition("geneva", "com.manugames.geneva", 1, "1.0", null),
    Edition("reinavalera", "com.manugames.reinavalera", 1, "1.0", "../Editions/reinavalera"),
    Edition("diodati", "com.manugames.diodati", 1, "1.0", "../Editions/diodati"),
    Edition("martin", "com.manugames.martin", 1, "1.0", "../Editions/martin"),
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
        into.set("data")
        outputDir.set(layout.buildDirectory.dir("generated/bibleData/${edition.flavor}"))
    }
}

// Debug builds are installed as a plain APK, which carries no asset pack, so they take a few
// chapters of narration into the app itself: enough to test listening, a chapter change, a
// book change and the end of the Bible. (An edition whose narration is not made yet has fewer.)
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
    }

    flavorDimensions += "edition"
    productFlavors {
        for (edition in editions) {
            create(edition.flavor) {
                dimension = "edition"
                applicationId = edition.applicationId
                versionCode = edition.versionCode
                versionName = edition.versionName
            }
        }
    }

    sourceSets {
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
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
    }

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
        if (variant.buildType == "debug") {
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
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.11.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.11.0")
}
