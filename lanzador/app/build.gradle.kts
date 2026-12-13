import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "dev.boox.lanzador"
    compileSdk = 35
    defaultConfig {
        applicationId = "dev.boox.lanzador"
        minSdk = 26
        targetSdk = 35
        ndk { abiFilters += "arm64-v8a" } // solo el procesador de la Boox
        versionCode = 11
        versionName = "1.10"
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin { compilerOptions { jvmTarget.set(JvmTarget.JVM_17) } }

dependencies {
    implementation("com.google.mlkit:translate:17.0.3") // traducción sin internet (el modelo ligero)
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.20.0") // motor del modelo grande (Opus-MT)
}
