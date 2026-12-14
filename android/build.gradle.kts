allprojects {
    repositories {
        // 与 settings.gradle.kts 保持一致：优先走 Google 的 Maven Central 镜像以规避 CI 429 限流，
        // 并排除 io.flutter 组，让其直接走 Flutter 插件注册的官方源，不再误查 Maven Central。
        google {
            content {
                excludeGroup("io.flutter")
            }
        }
        maven {
            url = uri("https://maven-central.storage-download.googleapis.com/maven2/")
            content {
                excludeGroup("io.flutter")
            }
        }
        mavenCentral {
            content {
                excludeGroup("io.flutter")
            }
        }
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
    // 统一约束 Android library 子模块的原生 ABI，避免插件自带 CMake 为已排除的架构白编译。
    plugins.withId("com.android.library") {
        extensions.configure<com.android.build.api.dsl.LibraryExtension> {
            defaultConfig {
                ndk {
                    abiFilters.clear()
                    abiFilters.add("arm64-v8a")
                }
            }
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
