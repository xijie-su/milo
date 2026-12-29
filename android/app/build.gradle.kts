import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.aboutlibraries)
}

android {
    namespace = "com.phoneuse"
    compileSdk = 37
    androidResources {
        noCompress += listOf("bin", "head")
        // The flat portraits beside the heads are for the Mac (the app has them as drawables), the .py beside speaker.onnx for its brain.
        ignoreAssetsPattern = "!.DS_Store:!*.webp:!*.py:!__pycache__"
    }

    defaultConfig {
        // Forks: use an id of your own, here or with -Pmilo.id=…
        applicationId = (findProperty("milo.id") as String?) ?: "io.github.milo.assistant"
        testInstrumentationRunner = "com.phoneuse.bench.OfflineNavigationBench"
        minSdk = 30
        targetSdk = 36
        versionCode = 16
        versionName = "1.1.0"
    }

    sourceSets["main"].assets {
        // The secretaries' heads, one copy for the phone and the computer.
        srcDir("../../shared")
        // speaker.onnx: whose voice it is, the same file the computer uses.
        srcDir("../../mac/src/freefall/audio")
        // Your own app guides (assets/guides/<package>.txt) that stay out of the repository.
        System.getenv("MILO_PRIVATE")?.let { srcDir("$it/android/assets") }
    }

    // The release key stays outside the repository: in ~/.milo/keystore.properties on the maintainer's
    // machine, or in RELEASE_* environment variables in the release workflow. A build without either stays unsigned.
    val releaseKeys = Properties().apply {
        val file = File(System.getProperty("user.home"), ".milo/keystore.properties")
        if (file.isFile) file.inputStream().use { load(it) }
        mapOf(
            "storeFile" to "RELEASE_STORE_FILE",
            "storePassword" to "RELEASE_STORE_PASSWORD",
            "keyAlias" to "RELEASE_KEY_ALIAS",
            "keyPassword" to "RELEASE_KEY_PASSWORD",
        ).forEach { (key, env) -> System.getenv(env)?.takeIf { it.isNotEmpty() }?.let { setProperty(key, it) } }
    }
    signingConfigs {
        if (releaseKeys.isNotEmpty()) create("release") {
            storeFile = file(releaseKeys.getProperty("storeFile"))
            storePassword = releaseKeys.getProperty("storePassword")
            keyAlias = releaseKeys.getProperty("keyAlias")
            keyPassword = releaseKeys.getProperty("keyPassword")
        }
    }
    buildTypes {
        debug {
            // Installs beside the released app.
            applicationIdSuffix = ".debug"
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.findByName("release")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    testOptions {
        // User-facing text follows the device language (i18n/Lang); tests pin it to Korean.
        unitTests.all {
            it.systemProperty("user.language", "ko")
            it.systemProperty("user.country", "KR")
        }
    }
    // Compressed dex keeps the download small enough to attach to an email (about 75MB uncompressed).
    packaging {
        dex { useLegacyPackaging = true }
        jniLibs {
            useLegacyPackaging = true
            // 16 MB for each kind of chip: only phones get it. Elsewhere every voice counts as the same (voice/Speaker.kt).
            excludes += listOf("armeabi-v7a", "x86", "x86_64").map { "lib/$it/libonnxruntime*.so" }
        }
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
}

dependencies {
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.foundation)
    implementation(libs.compose.material3)
    implementation(libs.activity.compose)
    implementation(libs.browser)
    implementation(libs.fragment) // A library brings 1.1.0, too old for registerForActivityResult (release lint).
    implementation(libs.coroutines.android)
    implementation(libs.serialization.json)
    implementation(libs.okhttp)
    implementation(libs.datastore.preferences)
    implementation(libs.lifecycle.runtime)
    implementation(libs.lifecycle.service)
    implementation(libs.savedstate)
    implementation(libs.exifinterface)
    implementation(libs.osmdroid)
    // Whose voice it is (voice/Speaker.kt).
    implementation(libs.onnxruntime)
    // Place routines: geofences (Galaxy phones have Play services; without them place routines are off).
    implementation(libs.play.services.location)
    // Claude (Anthropic API key). Its Jackson Kotlin module needs kotlin-reflect at the compiler's version.
    implementation(libs.anthropic.java)
    implementation(libs.kotlin.reflect)

    testImplementation(libs.junit)
    testImplementation(libs.coroutines.test)
    testImplementation(libs.okhttp.mockwebserver)
    // Runs the chat.db schema and its FTS queries on real SQLite in JVM tests.
    testImplementation(libs.sqlite.jdbc)
}
