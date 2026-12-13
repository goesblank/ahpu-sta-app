import groovy.json.JsonSlurper
import java.net.URI
import java.util.zip.ZipFile
import java.util.zip.ZipInputStream
import javax.xml.parsers.DocumentBuilderFactory
import org.gradle.api.artifacts.component.ModuleComponentIdentifier
import org.gradle.maven.MavenModule
import org.gradle.maven.MavenPomArtifact
import org.w3c.dom.Element

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "cn.ahpu.campus_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    buildFeatures {
        compose = true
    }

    lint {
        // 默认开启 release lint；仅在 CI 已由前置门禁覆盖并通过环境变量显式跳过时关闭，
        // 避免发布打包阶段与 R8 争抢 CPU。
        checkReleaseBuilds = System.getenv("SKIP_RELEASE_LINT") != "true"
    }

    val signingKeyPath = System.getenv("SIGNING_KEY_PATH")
    val signingStorePassword = System.getenv("KEYSTORE_PASSWORD")
    val signingKeyAlias = System.getenv("KEY_ALIAS")
    val signingKeyPassword = System.getenv("KEY_PASSWORD")
    val configuredApplicationIdSuffix = System.getenv("APP_ID_SUFFIX") ?: ".debug"
    val teamDebugSigningConfig = signingConfigs.create("teamDebug") {
        storeFile = file("debug-team.keystore")
        storePassword = "android"
        keyAlias = "androiddebugkey"
        keyPassword = "android"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "cn.ahpu.campus_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // Apache POI 使用 MethodHandle，需要 Android 8.0 及以上。
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        ndk {
            // 清空 Flutter Gradle Plugin 默认注入的三个架构
            abiFilters.clear()
            // 仅保留 arm64-v8a，剥离 armeabi-v7a 和 x86_64 库
            abiFilters.add("arm64-v8a")
        }
    }

    // 强行排除非 arm64-v8a 的所有 .so 库
    packaging {
        jniLibs {
            excludes += listOf(
                "lib/armeabi-v7a/**",
                "lib/x86/**",
                "lib/x86_64/**",
                "**/armeabi-v7a/**",
                "**/x86/**",
                "**/x86_64/**"
            )
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = configuredApplicationIdSuffix
            signingConfig = teamDebugSigningConfig
        }

        release {
            applicationIdSuffix = configuredApplicationIdSuffix
            signingConfig = if (listOf(
                    signingKeyPath,
                    signingStorePassword,
                    signingKeyAlias,
                    signingKeyPassword,
                ).all { !it.isNullOrBlank() }
            ) {
                signingConfigs.create("release") {
                    storeFile = file(signingKeyPath!!)
                    storePassword = signingStorePassword
                    keyAlias = signingKeyAlias
                    keyPassword = signingKeyPassword
                }
            } else {
                signingConfigs.getByName("debug")
            }
        }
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

dependencies {
    implementation("app.opendocument:odr-core-android:7.10.0")
    implementation("com.tom-roush:pdfbox-android:2.0.27.0")
    // 旧版 Word（.doc）由 HWPF 转成静态 HTML 预览。
    implementation("org.apache.poi:poi:5.5.1")
    implementation("org.apache.poi:poi-scratchpad:6.0.0")
    implementation("net.sourceforge.jexcelapi:jxl:2.6.12") {
        // JExcelAPI 在没有 Log4j 时使用自带日志后端。
        exclude(group = "log4j", module = "log4j")
    }
    implementation("androidx.webkit:webkit:1.15.0")
    implementation("androidx.glance:glance-appwidget:1.2.0")
    implementation("androidx.glance:glance-material3:1.2.0")
}

// 项目按 AGPL-3.0 发布，不能打包闭源的 Google Play 服务。定位走系统 LocationManager
// （DeviceLocationPlugin），扫码用 zxing-cpp；maplibre_gl 自带的 GMS 定位引擎只在设置了
// 高精度定位请求时才会用到，本项目不使用，这里整体排除。
configurations.all {
    exclude(group = "com.google.android.gms")
    exclude(group = "com.google.mlkit")
}

// ===== 校内服务地址：与 Dart 侧共用 lib/core/config/campus_config.dart =====
// 该文件里是 hex 编码；Android 资源 XML 不能执行 Dart，所以这里把 hex 解出来
// 生成 network_security_config.xml（生成物在 build/ 里，不入库）。
val campusConfigFile = rootProject.file("../lib/core/config/campus_config.dart")
if (!campusConfigFile.isFile) {
    throw GradleException("Missing campus config file: ${campusConfigFile.absolutePath}")
}
val campusConfigText = campusConfigFile.readText()

fun parseCampusConfigHex(key: String): String {
    val match = Regex("${Regex.escape(key)}\\s*=\\s*'([^']*)'").find(campusConfigText)
        ?: throw GradleException("Missing constant $key in ${campusConfigFile.name}")
    val hex = match.groupValues[1]
    if (hex.length % 2 != 0 || !hex.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }) {
        throw GradleException("Invalid hex string for $key in ${campusConfigFile.name}")
    }
    return hex.chunked(2).map { it.toInt(16).toChar() }.joinToString("")
}

val campusMapBaseUrl: String = parseCampusConfigHex("_mapBaseUrlHex")
val campusMapHost: String = if (campusMapBaseUrl.isEmpty()) {
    ""
} else {
    Regex("^[a-zA-Z][a-zA-Z0-9+.-]*://([^/:]+)")
        .find(campusMapBaseUrl)
        ?.groupValues
        ?.get(1)
        ?.takeIf { it.isNotEmpty() }
        ?: throw GradleException("Failed to extract host from _mapBaseUrlHex in ${campusConfigFile.name}")
}

// 仅提供 HTTP、需要放行明文的校内主机列表（从 _cleartextHostsHex 解码，逗号分隔，允许为空）。
val campusCleartextHosts: List<String> = parseCampusConfigHex("_cleartextHostsHex")
    .split(",")
    .map { it.trim() }
    .filter { it.isNotEmpty() }
    .map { value ->
        val host = if (value.contains("://")) {
            runCatching { URI(value).host }.getOrNull()
        } else {
            value
        }
        host?.takeIf { it.isNotBlank() }
            ?: throw GradleException("Failed to extract host from _cleartextHostsHex in ${campusConfigFile.name}")
    }

abstract class GenerateNetworkSecurityConfig : DefaultTask() {
    @get:Input
    abstract val mapHost: Property<String>

    @get:Input
    abstract val cleartextHosts: ListProperty<String>

    @get:Input
    abstract val debugConfig: Property<Boolean>

    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty

    @TaskAction
    fun generate() {
        val host = mapHost.get()
        val debug = debugConfig.get()
        val cleartextDomains = cleartextHosts.get().joinToString("\n                    ") {
            "<domain includeSubdomains=\"false\">$it</domain>"
        }
        val mapDomain = when {
            host.isEmpty() -> ""
            debug -> "        <domain>$host</domain>"
            else -> "        <domain includeSubdomains=\"false\">$host</domain>"
        }
        val text = if (debug) {
            """
            <?xml version="1.0" encoding="utf-8"?>
            <!-- 由 build.gradle.kts 生成，不要手改。仅 debug 源集：信任用户安装的
                 CA 证书，让 mitmproxy / Charles 能解开 App（含 WebView）的流量。 -->
            <network-security-config>
                <base-config>
                    <trust-anchors>
                        <certificates src="system" />
                        <certificates src="user" />
                    </trust-anchors>
                </base-config>
                <domain-config cleartextTrafficPermitted="true">
            $mapDomain
                    $cleartextDomains
                    <domain>127.0.0.1</domain>
                    <domain>localhost</domain>
                    <domain>10.0.2.2</domain>
                </domain-config>
            </network-security-config>
            """.trimIndent()
        } else {
            """
            <?xml version="1.0" encoding="utf-8"?>
            <!-- 由 build.gradle.kts 生成，不要手改。includeSubdomains 必须显式声明
                 （lint 的 NetworkSecurityConfig 检查会因缺失而判为致命错误）。 -->
            <network-security-config>
                <base-config cleartextTrafficPermitted="false">
                    <trust-anchors>
                        <certificates src="system" />
                    </trust-anchors>
                </base-config>
                <domain-config cleartextTrafficPermitted="true">
            $mapDomain
                    $cleartextDomains
                    <domain includeSubdomains="false">127.0.0.1</domain>
                </domain-config>
            </network-security-config>
            """.trimIndent()
        }
        val dir = outputDirectory.get().asFile.resolve("xml")
        dir.mkdirs()
        dir.resolve("network_security_config.xml").writeText(text)
    }
}

androidComponents.onVariants { variant ->
    val debug = variant.buildType == "debug"
    val task = tasks.register<GenerateNetworkSecurityConfig>(
        "generate${variant.name.replaceFirstChar { it.uppercase() }}NetworkSecurityConfig",
    ) {
        inputs.file(campusConfigFile)
        mapHost.set(campusMapHost)
        cleartextHosts.set(campusCleartextHosts)
        debugConfig.set(debug)
        outputDirectory.set(layout.buildDirectory.dir("generated/nsc/${variant.name}"))
    }
    variant.sources.res?.addGeneratedSourceDirectory(
        task,
        GenerateNetworkSecurityConfig::outputDirectory,
    )
}

// 安徽工程大学版校外访问采用纯 Dart WebVPN 方案，已移除原 Rust Enlink SSL VPN 构建任务。

// ===== 构建期自动生成原生组件许可证清单（不入库） =====
// 聚合两类 Flutter 不会自动收集的原生依赖许可证：
// 1. Android RuntimeClasspath 的 Maven/Gradle 依赖（POM 许可证 + JAR/AAR 内置 LICENSE/NOTICE）
// 2. Flutter 插件内嵌的原生子库（如 flutter_zxing 内置的 Zint）及 assets 下的 NOTICE.txt
abstract class GenerateNativeLicenses : DefaultTask() {
    @get:InputFile
    @get:Optional
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val packageConfigFile: RegularFileProperty

    @get:InputDirectory
    @get:Optional
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val extraNoticeDir: DirectoryProperty

    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val dependencyLockFiles: ConfigurableFileCollection

    @get:Input
    abstract val variantName: Property<String>

    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty

    @TaskAction
    fun generate() {
        val sections = mutableListOf<Pair<String, String>>()
        sections += collectGradleLicenses()
        sections += collectExtraNotices()
        sections += collectFlutterPluginNativeLicenses()

        require(sections.isNotEmpty()) { "未能收集到任何原生组件许可证" }

        val content = sections.joinToString("\n\n-----8<-----\n\n") { (title, body) ->
            "$title\n\n$body"
        }
        val outDir = outputDirectory.get().asFile
        outDir.mkdirs()
        outDir.resolve("native_licenses.txt").writeText(content + "\n", Charsets.UTF_8)
    }

    private fun normalizeText(raw: String): String =
        raw.replace("\r\n", "\n").replace("\r", "\n").trim()

    private fun isLicenseFileName(name: String): Boolean {
        val upper = name.uppercase()
        val skipExts = listOf(
            ".DART", ".KT", ".JAVA", ".SWIFT", ".C", ".CPP", ".CC", ".H", ".HPP",
            ".RS", ".PY", ".SH", ".JSON", ".YAML", ".YML", ".XML", ".CLASS",
            ".PRO", ".PROPERTIES", ".PNG", ".JPG", ".JPEG", ".WEBP", ".SO", ".JAR", ".AAR"
        )
        if (skipExts.any { upper.endsWith(it) }) return false
        return upper.startsWith("LICENSE") || upper.startsWith("LICENCE") ||
            upper.startsWith("COPYING") || upper.startsWith("NOTICE")
    }

    private fun parsePomInfo(pomFile: File): Pair<List<Pair<String, String>>, Triple<String, String, String>?> {
        return try {
            val dbf = DocumentBuilderFactory.newInstance()
            dbf.isNamespaceAware = false
            val doc = dbf.newDocumentBuilder().parse(pomFile)
            val root = doc.documentElement

            fun directChild(parent: Element, tag: String): Element? {
                val children = parent.childNodes
                for (i in 0 until children.length) {
                    val node = children.item(i)
                    if (node is Element && node.tagName == tag) return node
                }
                return null
            }

            fun childText(parent: Element, tag: String): String? =
                directChild(parent, tag)?.textContent?.trim()?.takeIf { it.isNotEmpty() }

            val licenses = mutableListOf<Pair<String, String>>()
            val licensesEl = directChild(root, "licenses")
            if (licensesEl != null) {
                val nodes = licensesEl.childNodes
                for (i in 0 until nodes.length) {
                    val node = nodes.item(i)
                    if (node is Element && node.tagName == "license") {
                        val name = childText(node, "name") ?: ""
                        val url = childText(node, "url") ?: ""
                        if (name.isNotEmpty() || url.isNotEmpty()) {
                            licenses += (name to url)
                        }
                    }
                }
            }

            val parentEl = directChild(root, "parent")
            val parentCoords = if (parentEl != null) {
                val g = childText(parentEl, "groupId")
                val a = childText(parentEl, "artifactId")
                val v = childText(parentEl, "version")
                if (g != null && a != null && v != null) Triple(g, a, v) else null
            } else {
                null
            }

            licenses to parentCoords
        } catch (_: Exception) {
            emptyList<Pair<String, String>>() to null
        }
    }

    private fun extractEmbeddedLicensesFromArchive(archive: File): List<String> {
        if (!archive.isFile) return emptyList()
        val ext = archive.extension.lowercase()
        if (ext != "jar" && ext != "aar") return emptyList()
        val found = mutableListOf<String>()

        fun isEmbeddedNoticePath(entryName: String): Boolean {
            val normalized = entryName.replace('\\', '/').trimStart('/')
            val parts = normalized.split('/')
            val fileName = parts.lastOrNull() ?: return false
            if (!isLicenseFileName(fileName)) return false
            return parts.size == 1 || (parts.size == 2 && parts[0].equals("META-INF", ignoreCase = true))
        }

        try {
            ZipFile(archive).use { zip ->
                val entries = zip.entries()
                while (entries.hasMoreElements()) {
                    val entry = entries.nextElement()
                    if (entry.isDirectory) continue
                    val name = entry.name
                    if (isEmbeddedNoticePath(name) && entry.size in 1..262_144) {
                        val text = normalizeText(zip.getInputStream(entry).bufferedReader(Charsets.UTF_8).readText())
                        if (text.isNotEmpty()) found += text
                    } else if (ext == "aar" && name == "classes.jar") {
                        ZipInputStream(zip.getInputStream(entry)).use { zis ->
                            while (true) {
                                val inner = zis.nextEntry ?: break
                                if (!inner.isDirectory && isEmbeddedNoticePath(inner.name)) {
                                    val bytes = zis.readBytes()
                                    if (bytes.size in 1..262_144) {
                                        val text = normalizeText(bytes.toString(Charsets.UTF_8))
                                        if (text.isNotEmpty()) found += text
                                    }
                                }
                            }
                        }
                    }
                }
            }
        } catch (_: Exception) {
            // 忽略无法作为 zip 打开的产物，回退到 POM 许可证元数据。
        }
        return found.distinct()
    }

    private fun collectGradleLicenses(): List<Pair<String, String>> {
        val config = project.configurations.getByName("${variantName.get()}RuntimeClasspath")
        val components = config.incoming.resolutionResult.allComponents
            .mapNotNull { it.id as? ModuleComponentIdentifier }
            .distinctBy { "${it.group}:${it.module}:${it.version}" }
            .sortedBy { "${it.group}:${it.module}:${it.version}" }

        if (components.isEmpty()) return emptyList()

        val filesByCoord = mutableMapOf<String, MutableList<File>>()
        val artifactTypeAttr = org.gradle.api.attributes.Attribute.of("artifactType", String::class.java)
        val jarView = config.incoming.artifactView {
            lenient(true)
            componentFilter { it is ModuleComponentIdentifier }
            attributes {
                attribute(artifactTypeAttr, "android-classes-jar")
            }
        }
        for (artifact in jarView.artifacts.artifacts) {
            val id = artifact.id.componentIdentifier as? ModuleComponentIdentifier ?: continue
            val coord = "${id.group}:${id.module}:${id.version}"
            filesByCoord.getOrPut(coord) { mutableListOf() }.add(artifact.file)
        }

        val pomFiles = mutableMapOf<String, File>()
        val queryResult = project.dependencies.createArtifactResolutionQuery()
            .forComponents(components)
            .withArtifacts(MavenModule::class.java, MavenPomArtifact::class.java)
            .execute()
        for (comp in queryResult.resolvedComponents) {
            val id = comp.id as? ModuleComponentIdentifier ?: continue
            val pom = comp.getArtifacts(MavenPomArtifact::class.java)
                .filterIsInstance<org.gradle.api.artifacts.result.ResolvedArtifactResult>()
                .firstOrNull()?.file ?: continue
            pomFiles["${id.group}:${id.module}:${id.version}"] = pom
        }

        val parentCache = mutableMapOf<String, Pair<List<Pair<String, String>>, Triple<String, String, String>?>>()
        fun resolvePomLicenses(pom: File, depth: Int = 0): List<Pair<String, String>> {
            val (lics, parent) = parsePomInfo(pom)
            if (lics.isNotEmpty() || parent == null || depth >= 3) return lics
            val key = "${parent.first}:${parent.second}:${parent.third}"
            val cached = parentCache[key]
            if (cached != null) return cached.first
            val parentQuery = project.dependencies.createArtifactResolutionQuery()
                .forModule(parent.first, parent.second, parent.third)
                .withArtifacts(MavenModule::class.java, MavenPomArtifact::class.java)
                .execute()
            val parentPom = parentQuery.resolvedComponents.firstOrNull()
                ?.getArtifacts(MavenPomArtifact::class.java)
                ?.filterIsInstance<org.gradle.api.artifacts.result.ResolvedArtifactResult>()
                ?.firstOrNull()?.file ?: return emptyList()
            val resolved = resolvePomLicenses(parentPom, depth + 1)
            parentCache[key] = (resolved to null)
            return resolved
        }

        val groupedByBody = linkedMapOf<String, MutableList<String>>()
        for (id in components) {
            val coord = "${id.group}:${id.module}:${id.version}"
            val embeddedTexts = filesByCoord[coord]
                ?.flatMap { extractEmbeddedLicensesFromArchive(it) }
                ?.distinct()
                ?: emptyList()

            if (embeddedTexts.isNotEmpty()) {
                for (body in embeddedTexts) {
                    groupedByBody.getOrPut(body) { mutableListOf() }.add(coord)
                }
            } else {
                val pomLics = pomFiles[coord]?.let { resolvePomLicenses(it) } ?: emptyList()
                val body = if (pomLics.isNotEmpty()) {
                    pomLics.joinToString("\n") { (name, url) ->
                        listOfNotNull(
                            name.takeIf { it.isNotEmpty() }?.let { "License: $it" },
                            url.takeIf { it.isNotEmpty() }?.let { "URL: $it" },
                        ).joinToString("\n")
                    }
                } else {
                    "License metadata not declared in POM ($coord)"
                }
                groupedByBody.getOrPut(body) { mutableListOf() }.add(coord)
            }
        }

        return groupedByBody.map { (body, coords) ->
            "Android 依赖：${coords.distinct().joinToString("、")}" to body
        }
    }

    private fun collectExtraNotices(): List<Pair<String, String>> {
        val dir = extraNoticeDir.orNull?.asFile ?: return emptyList()
        if (!dir.isDirectory) return emptyList()
        return dir.walkTopDown()
            .filter { it.isFile && it.name.equals("NOTICE.txt", ignoreCase = true) }
            .sortedBy { it.relativeTo(dir).path }
            .mapNotNull { file ->
                val body = normalizeText(file.readText(Charsets.UTF_8))
                if (body.isEmpty()) return@mapNotNull null
                val rel = file.relativeTo(dir).path.replace('\\', '/')
                "原生组件声明：$rel" to body
            }
            .toList()
    }

    private fun collectFlutterPluginNativeLicenses(): List<Pair<String, String>> {
        val cfgFile = packageConfigFile.orNull?.asFile ?: return emptyList()
        if (!cfgFile.isFile) return emptyList()
        @Suppress("UNCHECKED_CAST")
        val cfg = JsonSlurper().parseText(cfgFile.readText(Charsets.UTF_8)) as? Map<String, Any?> ?: return emptyList()
        @Suppress("UNCHECKED_CAST")
        val pkgs = cfg["packages"] as? List<Map<String, Any?>> ?: return emptyList()

        val skipDirs = setOf("test", "tests", "example", "examples", ".git", "build", "doc", "docs", ".dart_tool")
        val sections = mutableListOf<Pair<String, String>>()

        for (pkg in pkgs.sortedBy { it["name"] as? String ?: "" }) {
            val pkgName = pkg["name"] as? String ?: continue
            val rootUri = pkg["rootUri"] as? String ?: continue
            val pkgDir = try {
                val uri = URI(rootUri)
                if (uri.scheme == "file") File(uri) else cfgFile.parentFile.resolve(rootUri).normalize()
            } catch (_: Exception) {
                continue
            }
            if (!pkgDir.isDirectory) continue

            // 只扫描子目录中的内嵌原生库 LICENSE（包根目录 LICENSE 已由 Flutter 自动收集）。
            pkgDir.walkTopDown()
                .onEnter { d -> d == pkgDir || d.name.lowercase() !in skipDirs }
                .filter { f -> f.isFile && f.parentFile != pkgDir && isLicenseFileName(f.name) }
                .sortedBy { it.relativeTo(pkgDir).path }
                .forEach { file ->
                    val body = normalizeText(file.readText(Charsets.UTF_8))
                    if (body.isNotEmpty()) {
                        val rel = file.relativeTo(pkgDir).path.replace('\\', '/')
                        sections += ("Flutter 插件内置原生库：$pkgName（$rel）" to body)
                    }
                }
        }
        return sections
    }
}

androidComponents.onVariants { variant ->
    val task = tasks.register<GenerateNativeLicenses>(
        "generate${variant.name.replaceFirstChar { it.uppercase() }}NativeLicenses",
    ) {
        val pkgCfg = rootProject.file("../.dart_tool/package_config.json")
        if (pkgCfg.isFile) {
            packageConfigFile.set(pkgCfg)
        }
        val assetsDir = project.file("src/main/assets")
        if (assetsDir.isDirectory) {
            extraNoticeDir.set(assetsDir)
        }
        dependencyLockFiles.from(
            project.file("build.gradle.kts"),
            rootProject.file("settings.gradle.kts"),
            rootProject.file("../pubspec.lock"),
        )
        variantName.set(variant.name)
        outputDirectory.set(layout.buildDirectory.dir("generated/nativeLicenses/${variant.name}"))
    }
    variant.sources.assets?.addGeneratedSourceDirectory(
        task,
        GenerateNativeLicenses::outputDirectory,
    )
}
