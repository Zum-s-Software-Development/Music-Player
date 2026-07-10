allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

subprojects {
    val overrideAction: (Project) -> Unit = { proj ->
        if (proj.plugins.hasPlugin("com.android.library")) {
            proj.extensions.configure<com.android.build.api.dsl.LibraryExtension>("android") {
                // Aumentamos a 36 para soportar 'BAKLAVA' y superar el mínimo de AndroidX
                compileSdk = 36
                
                if (namespace == null) {
                    namespace = proj.group.toString()
                }
            }
        }
    }

    if (this.state.executed) {
        overrideAction(this)
    } else {
        this.afterEvaluate { overrideAction(this) }
    }
}