import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// A release build is signed with the release key, or it is not built at all.
//
// The debug key was used here before, on the reasoning that CI re-signs the APK
// afterwards. That is exactly how two APKs from one pipeline ended up with two
// different certificates, and an APK signed with the debug key cannot install
// over one signed with the release key. The key comes from android/key.properties,
// which CI writes from the repository secrets and which is never committed.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {
    namespace = "com.resusrota.app"
    // Not flutter.compileSdkVersion: the plugin graph needs a newer platform
    // than Flutter 3.50.3's default of 34 - flutter_plugin_android_lifecycle
    // (pulled in by file_picker) requires its consumers to compile against a
    // recent API, and the plugins that inherit flutter.compileSdkVersion -
    // file_picker 11, webview_flutter_android, image_picker_android,
    // shared_preferences_android and the lifecycle plugin itself - follow this
    // number, which is why setting it here is enough and no per-module
    // override is needed.
    //
    // 37, not 36: the AAR-metadata check (:app:checkReleaseAarMetadata, the
    // first thing that runs on a release graph) reads every dependency's
    // required compileSdk and refuses the graph when the app compiles against
    // an older API than a dependency was built for. It failed on 36 with the
    // dependency unnamed in the step's own log, so the number moves up one
    // level and the run answers: a passing step proves the mismatch was this
    // one, and a failing step names the dependency and the level it wants.
    //
    // compileSdk is what the compiler sees; minSdk and targetSdk below are
    // deliberately left on Flutter's values, because raising those changes
    // which phones can install the app and how it behaves at runtime.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.resusrota.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Signed with the release key when android/key.properties is present,
            // and left unsigned when it is not. It is never signed with the debug
            // key: an APK signed with the debug key cannot install over one signed
            // with the release key, and that is how two APKs from one pipeline
            // ended up carrying two different certificates. CI writes
            // android/key.properties from the repository secrets and fails the run
            // before this if the keystore is missing.
            signingConfig = if (hasReleaseKeystore) signingConfigs.getByName("release") else null
        }
    }
}

// A release variant with no signing config does not pass quietly. The check runs
// when the task graph is ready, so a debug build still works on a machine with no
// key while a release build fails here, by name, before anything is assembled.
gradle.taskGraph.whenReady {
    // An unqualified allTasks inside an Action<TaskExecutionGraph> resolves to the
    // Project's: it judged every task the project defines rather than the tasks this
    // invocation asked for, and the wider population made the gate fire on every
    // Gradle call. The graph's own list keeps the gate exact: a real release build
    // still fails here, by name, before anything is assembled, and a diagnostic
    // invocation that asks for nothing release-shaped runs without a keystore.
    // The tasks this check matched, named, so a refusal says what it read and not
    // only what it wants. A false positive then identifies itself: the line prints
    // the release tasks it saw beside the tasks that were actually requested.
    // The set searched is the graph's, not the Project's - that is the fix above,
    // and this message must not undo it.
    // A release BUILD is what this gate is for, and a diagnostic is not one.
    // The earlier filter matched any task whose name contains "Release", so
    // `:app:checkReleaseAarMetadata` - the task the CI check step runs to see
    // the graph before building - tripped the gate and failed the run with
    // "Release signing is not configured" before the check it was asked to
    // perform could run. Six runs died on that, and the AAR-metadata question
    // was never actually asked. Now only a task that assembles, bundles or
    // packages a release artifact can fire it: `flutter build apk --release`
    // still hits :app:assembleRelease and still fails here by name, while a
    // task-graph diagnostic runs without a keystore.
    val releaseTasks = gradle.taskGraph.allTasks
        .filter {
            it.project == project && it.name.contains("Release") &&
                (it.name.startsWith("assemble") ||
                    it.name.startsWith("bundle") ||
                    it.name.startsWith("package"))
        }
        .map { it.path }
    if (releaseTasks.isNotEmpty() && !hasReleaseKeystore) {
        throw GradleException(
            "Release signing is not configured: android/key.properties is missing. " +
                "A release APK is never left unsigned and never signed with the debug key. " +
                "Read as release tasks: ${releaseTasks.joinToString(", ")}. " +
                "Requested: ${gradle.startParameter.taskNames.joinToString(", ").ifEmpty { "(none named on the command line)" }}."
        )
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
