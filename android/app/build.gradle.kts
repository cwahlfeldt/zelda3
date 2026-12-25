plugins {
    id("com.android.application")
}

val repo: File = rootDir.parentFile
val sdl = repo.resolve("build/sdl2-android")
check(sdl.resolve("CMakeLists.txt").exists()) { "SDL2 is not here yet. Run tools/android/build.sh once: it gets it." }

android {
    namespace = "com.tenneytech.zelda3"
    compileSdk = 36
    ndkVersion = "30.0.16248370"

    defaultConfig {
        applicationId = "com.tenneytech.zelda3"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"
        // Every phone and tablet of the last years. An emulator on an Apple silicon Mac is arm64 too.
        ndk { abiFilters += "arm64-v8a" }
        externalNativeBuild {
            // The debug app has the optimized game too: without that it is too slow to play.
            cmake { arguments += listOf("-DSDL_DIR=$sdl", "-DCMAKE_BUILD_TYPE=RelWithDebInfo") }
        }
    }

    buildTypes {
        release {
            // The debug key, so that the app installs from a file. A store would need a key of its own.
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "4.1.2"
        }
    }

    // SDL2's own Android code: the activity that the game's activity extends.
    sourceSets["main"].java.directories.add(sdl.resolve("android-project/app/src/main/java").path)

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    lint {
        // SDL2's code is not ours to change.
        checkDependencies = false
        abortOnError = false
    }
}

/** Puts the settings template and the shaders of the repo in the app, and the ROM if there is one to include. */
abstract class GameFiles : DefaultTask() {
    @get:InputFile abstract val ini: RegularFileProperty
    @get:InputDirectory abstract val shaders: DirectoryProperty
    @get:Optional @get:InputFile abstract val rom: RegularFileProperty
    @get:OutputDirectory abstract val output: DirectoryProperty

    @TaskAction fun copy() {
        val out = output.get().asFile
        out.deleteRecursively()
        ini.get().asFile.copyTo(out.resolve("zelda3.ini"))
        shaders.get().asFile.copyRecursively(out.resolve("shaders"))
        rom.orNull?.asFile?.copyTo(out.resolve("zelda3.sfc"))
    }
}

val gameFiles = tasks.register<GameFiles>("gameFiles") {
    ini = repo.resolve("zelda3.ini")
    shaders = repo.resolve("shaders")
    // tools/android/build.sh --rom: an app for your own phone, which does not ask for the ROM.
    providers.gradleProperty("rom").orNull?.let { rom = File(it) }
}
androidComponents {
    onVariants { it.sources.assets?.addGeneratedSourceDirectory(gameFiles, GameFiles::output) }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    // Android has this one; a test on the computer does not.
    testImplementation("org.json:json:20240303")
}
