import com.android.build.api.artifact.SingleArtifact
import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import org.jetbrains.kotlin.gradle.dsl.KotlinVersion

plugins {
    // AGP 9 compiles Kotlin itself ("built-in Kotlin"), so no separate Kotlin plugin is applied.
    id("com.android.library")
}

val pluginName = "cubie_webview"
val godotVersion = "4.7.2.stable"

android {
    namespace = "com.ngstudio.cubiegates.webview"
    compileSdk {
        version = release(36)
    }

    defaultConfig {
        minSdk = 24
        consumerProguardFiles("consumer-rules.pro")
        aarMetadata {
            // Keep the AAR consumable by the Godot 4.7 Android build template (compileSdk 36).
            minCompileSdk = 24
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
        }
    }

    compileOptions {
        // Same Java level as the Godot 4.7 build template.
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
        // Godot's build template ships kotlin-stdlib 2.1.21; don't emit calls to newer stdlib APIs.
        apiVersion.set(KotlinVersion.KOTLIN_2_1)
        languageVersion.set(KotlinVersion.KOTLIN_2_1)
    }
}

dependencies {
    // Provided by the Godot app at runtime; never bundled into the AAR.
    compileOnly("org.godotengine:godot:$godotVersion")
}

// Copy the built AARs into the Godot project's addon folder whenever a variant is assembled:
//   game/addons/cubie_webview/bin/cubie_webview-debug.aar
//   game/addons/cubie_webview/bin/cubie_webview-release.aar
val addonBinDir = rootProject.layout.projectDirectory.dir("../../game/addons/cubie_webview/bin")

androidComponents {
    onVariants { variant ->
        val variantName = variant.name
        val capitalized = variantName.replaceFirstChar { it.uppercase() }
        val copyTask = tasks.register<Copy>("copy${capitalized}AarToAddon") {
            description = "Copies the $variantName AAR into game/addons/cubie_webview/bin."
            from(variant.artifacts.get(SingleArtifact.AAR))
            into(addonBinDir)
            rename { "$pluginName-$variantName.aar" }
        }
        tasks.matching { it.name == "assemble$capitalized" }.configureEach { finalizedBy(copyTask) }
    }
}
