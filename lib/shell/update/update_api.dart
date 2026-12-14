import 'dart:io' show HttpHeaders;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/config/api_endpoints.dart';
import '../../core/logging/app_log.dart';
import '../../core/logging/http_diagnostics.dart';
import '../../core/network/client_metadata.dart';
import '../../core/network/owned_api_client.dart';
import 'update_models.dart';

/// 修订已撤包或不再允许分发。
class UpdateRevoked implements Exception {
  const UpdateRevoked();
}

/// 应用更新接口契约，便于测试注入。
abstract interface class UpdateClient {
  Future<UpdateRelease?> check();
  Future<void> validate(UpdateRelease release);
}

/// 支持「自有更新服务」与「零服务器直连 GitHub Releases」两种更新源。
///
/// 当未配置 `AHPU_API_BASE` 且配置了 `kGithubReleaseOwner` / `kGithubReleaseRepo` 时，
/// 优先请求 GitHub Releases Latest API（获取完整 Markdown 更新日志与精确大小/SHA-256），
/// 若在校内共享 NAT IP 下遇到 403/429 限流，则自动降级为 `github.com/releases/latest`
/// + `expanded_assets` + 资产 `HEAD` 探测；所有发往 GitHub 的请求均不携带门户凭据或设备标识。
class UpdateApi implements UpdateClient {
  UpdateApi({
    Dio? dio,
    Dio? githubDio,
    Future<ClientMetadata> Function()? metadataProvider,
    String? githubOwner,
    String? githubRepo,
  }) : _dio = dio ?? createOwnedApiDio(),
       _ownsDio = dio == null,
       _githubDio = githubDio ?? _createGithubDio(),
       _ownsGithubDio = githubDio == null,
       _metadataProvider = metadataProvider ?? ClientMetadataProvider.instance.get,
       _githubOwner = (githubOwner ?? kGithubReleaseOwner).trim(),
       _githubRepo = (githubRepo ?? kGithubReleaseRepo).trim();

  static const _officialPackageName = 'cn.ahpu.campus_app';
  static const _officialMinSdk = 26;
  static const _githubAllowedHosts = {
    'github.com',
    'api.github.com',
    'release-assets.githubusercontent.com',
    'objects.githubusercontent.com',
  };
  static final _log = AppLog.logger('shell.update.api');
  static final _semverPattern = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)');
  static final _sha256Pattern = RegExp(r'sha256:([0-9a-fA-F]{64})');
  static final _datetimePattern = RegExp(r'datetime="([^"]+)"');

  final Dio _dio;
  final bool _ownsDio;
  final Dio _githubDio;
  final bool _ownsGithubDio;
  final Future<ClientMetadata> Function() _metadataProvider;
  final String _githubOwner;
  final String _githubRepo;

  bool get _hasGithubRepo =>
      _githubOwner.isNotEmpty && _githubRepo.isNotEmpty;

  static Dio _createGithubDio() {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 15),
        headers: const {'User-Agent': 'AHPU++/AppUpdate'},
      ),
    );
    installHttpDiagnostics(dio);
    return dio;
  }

  Future<UpdateRelease?> _getOwned(Uri uri) async {
    if (!isOwnedApiUri(uri)) throw const FormatException('更新地址无效');
    final response = await _dio.getUri<Object?>(
      uri,
      options: Options(
        followRedirects: false,
        responseType: ResponseType.json,
        receiveTimeout: const Duration(seconds: 15),
        headers: {'Cache-Control': 'no-cache'},
        validateStatus: (s) => s == 200 || s == 410,
      ),
    );
    _log.debug('fetch.response', fields: {'status_code': response.statusCode});
    if (response.statusCode == 410) throw const UpdateRevoked();
    final data = response.data;
    if (data is! Map || data['available'] is! bool) {
      throw const FormatException('更新响应无效');
    }
    if (data['available'] == false) return null;
    return UpdateRelease.fromJson(data['release']);
  }

  @override
  Future<UpdateRelease?> check() async {
    if (kHasOwnedApi) {
      return _getOwned(Uri.parse('$kUpdateEndpoint/check?abi=arm64-v8a'));
    }
    if (_hasGithubRepo) {
      return _checkGithub();
    }
    return null;
  }

  @override
  Future<void> validate(UpdateRelease release) async {
    if (kHasOwnedApi && isOwnedApiUri(release.statusUrl)) {
      final current = await _getOwned(release.statusUrl);
      if (current == null || !current.sameArtifact(release)) {
        throw const UpdateRevoked();
      }
      return;
    }
    if (_hasGithubRepo && isAllowedUpdateUri(release.statusUrl)) {
      await _validateGithub(release);
    }
  }

  Future<UpdateRelease?> _checkGithub() async {
    final current = await _metadataProvider();
    if (current.androidSdk != null && current.androidSdk! < _officialMinSdk) {
      return null;
    }
    final apiUri = Uri.https(
      'api.github.com',
      '/repos/$_githubOwner/$_githubRepo/releases/latest',
    );
    try {
      final response = await _githubDio.getUri<Object?>(
        apiUri,
        options: Options(
          followRedirects: false,
          responseType: ResponseType.json,
          headers: const {
            'Accept': 'application/vnd.github+json',
            'X-GitHub-Api-Version': '2022-11-28',
            'Cache-Control': 'no-cache',
          },
          validateStatus: (s) =>
              s == 200 || s == 403 || s == 404 || s == 429,
        ),
      );
      _log.debug(
        'github.api_response',
        fields: {'status_code': response.statusCode},
      );
      if (response.statusCode == 404) return null;
      if (response.statusCode == 200) {
        return parseGithubReleaseJson(
          response.data,
          current: current,
          owner: _githubOwner,
          repo: _githubRepo,
        );
      }
      // 校园网共享出口 IP 遇 403/429 限流时自动降级到无 API 限流的网页路径。
    } on DioException catch (error) {
      final code = error.response?.statusCode;
      if (code != 403 && code != 429) rethrow;
    }
    return _checkGithubWebFallback(current);
  }

  Future<UpdateRelease?> _checkGithubWebFallback(ClientMetadata current) async {
    final latestWebUri = Uri.https(
      'github.com',
      '/$_githubOwner/$_githubRepo/releases/latest',
    );
    final redirect = await _githubDio.getUri<String>(
      latestWebUri,
      options: Options(
        followRedirects: false,
        responseType: ResponseType.plain,
        headers: const {'Accept': 'text/html', 'Cache-Control': 'no-cache'},
        validateStatus: (s) => s != null && s >= 200 && s < 400,
      ),
    );
    final location = redirect.headers.value(HttpHeaders.locationHeader) ?? '';
    final tagName = extractTagFromLocation(
      location,
      owner: _githubOwner,
      repo: _githubRepo,
    );
    if (tagName == null || tagName.isEmpty) return null;
    final currentVersion = current.appVersion ?? '';
    final currentVersionCode = current.appVersionCode ?? 0;
    if (!isRemoteNewer(
      tagName,
      currentVersion: currentVersion,
      currentVersionCode: currentVersionCode,
    )) {
      return null;
    }

    final encodedTag = Uri.encodeComponent(tagName);
    final statusUri = Uri.https(
      'github.com',
      '/$_githubOwner/$_githubRepo/releases/expanded_assets/$encodedTag',
    );
    final assetsRes = await _githubDio.getUri<String>(
      statusUri,
      options: Options(
        followRedirects: false,
        responseType: ResponseType.plain,
        headers: const {'Accept': 'text/html', 'Cache-Control': 'no-cache'},
        validateStatus: (s) => s == 200 || s == 404,
      ),
    );
    if (assetsRes.statusCode == 404 || assetsRes.data == null) return null;

    final parsed = parseGithubExpandedAssets(
      assetsRes.data!,
      tagName: tagName,
      owner: _githubOwner,
      repo: _githubRepo,
    );
    if (parsed == null) return null;

    final size = await _headGithubAssetSize(parsed.downloadUri);
    if (size == null || size <= 0) {
      throw const FormatException('无法获取更新包大小');
    }
    final semver = parseSemver(tagName);
    final versionName = semver == null
        ? tagName.replaceFirst(RegExp(r'^[vV]'), '')
        : '${semver.$1}.${semver.$2}.${semver.$3}';
    final versionCode = semver == null
        ? currentVersionCode + 1
        : versionCodeFromSemver(semver);

    return UpdateRelease(
      revision: buildGithubRevision(tagName, parsed.sha256),
      versionName: versionName,
      versionCode: versionCode,
      packageName: _officialPackageName,
      channel: 'release',
      abi: 'arm64-v8a',
      minSdk: _officialMinSdk,
      title: 'v$versionName',
      changelog: '新版本 v$versionName 已发布，包含功能更新与稳定性修复。',
      publishedAt: parsed.publishedAt ?? DateTime.now().toUtc(),
      size: size,
      sha256: parsed.sha256,
      downloadUrl: parsed.downloadUri,
      statusUrl: statusUri,
      popupEnabled: false,
    );
  }

  Future<int?> _headGithubAssetSize(Uri initialUri) async {
    var current = initialUri;
    for (var hop = 0; hop < 5; hop++) {
      if (current.scheme != 'https' ||
          !_githubAllowedHosts.contains(current.host.toLowerCase())) {
        throw const FormatException('更新下载地址不在白名单内');
      }
      final res = await _githubDio.headUri<void>(
        current,
        options: Options(
          followRedirects: false,
          headers: const {'Accept-Encoding': 'identity'},
          validateStatus: (s) => s != null && s >= 200 && s < 400,
        ),
      );
      final status = res.statusCode ?? 0;
      if (status == 301 ||
          status == 302 ||
          status == 303 ||
          status == 307 ||
          status == 308) {
        final loc = res.headers.value(HttpHeaders.locationHeader);
        if (loc == null || loc.isEmpty) return null;
        current = current.resolve(loc);
        continue;
      }
      if (status == 200) {
        final rawLen = res.headers.value(HttpHeaders.contentLengthHeader);
        return int.tryParse(rawLen ?? '');
      }
      return null;
    }
    return null;
  }

  Future<void> _validateGithub(UpdateRelease release) async {
    final statusUri = release.statusUrl;
    final host = statusUri.host.toLowerCase();
    if (host == 'github.com' &&
        statusUri.path.contains('/releases/expanded_assets/')) {
      final response = await _githubDio.getUri<String>(
        statusUri,
        options: Options(
          followRedirects: false,
          responseType: ResponseType.plain,
          headers: const {'Accept': 'text/html', 'Cache-Control': 'no-cache'},
          validateStatus: (s) => s == 200 || s == 404 || s == 410,
        ),
      );
      if (response.statusCode == 404 || response.statusCode == 410) {
        throw const UpdateRevoked();
      }
      final html = response.data ?? '';
      if (!html.toLowerCase().contains('sha256:${release.sha256}')) {
        throw const UpdateRevoked();
      }
      return;
    }
    if (host == 'api.github.com') {
      final response = await _githubDio.getUri<Object?>(
        statusUri,
        options: Options(
          followRedirects: false,
          responseType: ResponseType.json,
          headers: const {
            'Accept': 'application/vnd.github+json',
            'X-GitHub-Api-Version': '2022-11-28',
            'Cache-Control': 'no-cache',
          },
          validateStatus: (s) => s == 200 || s == 404 || s == 410,
        ),
      );
      if (response.statusCode == 404 || response.statusCode == 410) {
        throw const UpdateRevoked();
      }
      final data = response.data;
      if (data is! Map || data['draft'] == true) throw const UpdateRevoked();
      final assets = data['assets'];
      if (assets is! List) throw const UpdateRevoked();
      final matched = assets.any((item) {
        if (item is! Map) return false;
        final size = item['size'];
        final digest = '${item['digest'] ?? ''}'.toLowerCase();
        return size == release.size && digest == 'sha256:${release.sha256}';
      });
      if (!matched) throw const UpdateRevoked();
    }
  }

  /// 解析语义化版本 `v?major.minor.patch`（自动忽略 `+build` 与 `-pre` 后缀）。
  @visibleForTesting
  static (int, int, int)? parseSemver(String raw) {
    final m = _semverPattern.firstMatch(raw.trim());
    if (m == null) return null;
    final major = int.tryParse(m.group(1)!);
    final minor = int.tryParse(m.group(2)!);
    final patch = int.tryParse(m.group(3)!);
    if (major == null || minor == null || patch == null) return null;
    return (major, minor, patch);
  }

  /// 按仓库版本号约定 `M * 100000 + m * 1000 + p * 10` 计算标准 `versionCode`。
  @visibleForTesting
  static int versionCodeFromSemver((int, int, int) version) =>
      version.$1 * 100000 + version.$2 * 1000 + version.$3 * 10;

  /// 判断远端 tag 是否新于当前安装版本。
  @visibleForTesting
  static bool isRemoteNewer(
    String remoteTag, {
    required String currentVersion,
    required int currentVersionCode,
  }) {
    final remote = parseSemver(remoteTag);
    final current = parseSemver(currentVersion);
    if (remote != null && current != null) {
      if (remote.$1 != current.$1) return remote.$1 > current.$1;
      if (remote.$2 != current.$2) return remote.$2 > current.$2;
      if (remote.$3 != current.$3) return remote.$3 > current.$3;
      return false;
    }
    if (remote != null && currentVersionCode > 0) {
      return versionCodeFromSemver(remote) > currentVersionCode;
    }
    return false;
  }

  /// 生成符合 `^[A-Za-z0-9_-]{1,128}$` 约束的 GitHub 修订标识。
  @visibleForTesting
  static String buildGithubRevision(String tagName, String sha256) {
    final safeTag = tagName.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final prefix = sha256.length >= 12 ? sha256.substring(0, 12) : sha256;
    return 'gh_${safeTag}_$prefix';
  }

  /// 从 `github.com/<owner>/<repo>/releases/latest` 的 302 Location 提取 tag 名。
  @visibleForTesting
  static String? extractTagFromLocation(
    String location, {
    required String owner,
    required String repo,
  }) {
    final uri = Uri.tryParse(location);
    if (uri == null) return null;
    final prefix = '/$owner/$repo/releases/tag/';
    if (!uri.path.startsWith(prefix)) return null;
    final raw = uri.path.substring(prefix.length).split('/').first.trim();
    if (raw.isEmpty) return null;
    return Uri.decodeComponent(raw);
  }

  /// 解析 GitHub Releases Latest API JSON 为 [UpdateRelease]；无更新或非正式版返回 null。
  @visibleForTesting
  static UpdateRelease? parseGithubReleaseJson(
    Object? raw, {
    required ClientMetadata current,
    required String owner,
    required String repo,
  }) {
    if (raw is! Map) throw const FormatException('更新响应无效');
    if (raw['draft'] == true || raw['prerelease'] == true) return null;
    final tagName = '${raw['tag_name'] ?? ''}'.trim();
    if (tagName.isEmpty) throw const FormatException('更新版本号缺失');
    final currentVersion = current.appVersion ?? '';
    final currentVersionCode = current.appVersionCode ?? 0;
    if (!isRemoteNewer(
      tagName,
      currentVersion: currentVersion,
      currentVersionCode: currentVersionCode,
    )) {
      return null;
    }

    final assets = raw['assets'];
    if (assets is! List || assets.isEmpty) return null;
    Map<dynamic, dynamic>? selected;
    for (final item in assets) {
      if (item is! Map) continue;
      final name = '${item['name'] ?? ''}'.toLowerCase();
      if (!name.endsWith('.apk')) continue;
      if (selected == null || name.contains('arm64')) {
        selected = item;
        if (name.contains('arm64')) break;
      }
    }
    if (selected == null) return null;

    final size = selected['size'];
    if (size is! int || size <= 0) return null;
    final digestMatch = _sha256Pattern.firstMatch('${selected['digest'] ?? ''}');
    if (digestMatch == null) return null;
    final sha256 = digestMatch.group(1)!.toLowerCase();

    final downloadUri = Uri.tryParse(
      '${selected['browser_download_url'] ?? ''}'.trim(),
    );
    if (downloadUri == null || !isAllowedUpdateUri(downloadUri)) {
      throw const FormatException('更新下载地址无效');
    }

    final semver = parseSemver(tagName);
    final versionName = semver == null
        ? tagName.replaceFirst(RegExp(r'^[vV]'), '')
        : '${semver.$1}.${semver.$2}.${semver.$3}';
    final versionCode = semver == null
        ? currentVersionCode + 1
        : versionCodeFromSemver(semver);
    final publishedAt =
        DateTime.tryParse('${raw['published_at'] ?? raw['created_at'] ?? ''}') ??
        DateTime.now().toUtc();
    final encodedTag = Uri.encodeComponent(tagName);
    // statusUrl 指向无 API 限流的 expanded_assets 页面，供下载期与安装前复核撤包状态。
    final statusUri = Uri.https(
      'github.com',
      '/$owner/$repo/releases/expanded_assets/$encodedTag',
    );

    return UpdateRelease(
      revision: buildGithubRevision(tagName, sha256),
      versionName: versionName,
      versionCode: versionCode,
      packageName: _officialPackageName,
      channel: 'release',
      abi: 'arm64-v8a',
      minSdk: _officialMinSdk,
      title: '${raw['name'] ?? tagName}'.trim(),
      changelog: '${raw['body'] ?? ''}'.trim(),
      publishedAt: publishedAt,
      size: size,
      sha256: sha256,
      downloadUrl: downloadUri,
      statusUrl: statusUri,
      popupEnabled: false,
    );
  }

  /// 从 `github.com/<owner>/<repo>/releases/expanded_assets/<tag>` HTML 提取 APK 链接与 SHA-256。
  @visibleForTesting
  static ({Uri downloadUri, String sha256, DateTime? publishedAt})?
  parseGithubExpandedAssets(
    String html, {
    required String tagName,
    required String owner,
    required String repo,
  }) {
    final escapedPrefix = RegExp.escape('/$owner/$repo/releases/download/');
    final linkPattern = RegExp(
      'href="($escapedPrefix[^"]+\\.apk)"',
      caseSensitive: false,
    );
    final matches = linkPattern.allMatches(html).toList();
    if (matches.isEmpty) return null;

    RegExpMatch chosen = matches.first;
    for (final m in matches) {
      if (m.group(1)!.toLowerCase().contains('arm64')) {
        chosen = m;
        break;
      }
    }
    final rawPath = chosen.group(1)!;
    final tail = html.substring(
      chosen.end,
      (chosen.end + 3000).clamp(chosen.end, html.length),
    );
    final shaMatch = _sha256Pattern.firstMatch(tail);
    if (shaMatch == null) return null;
    final sha256 = shaMatch.group(1)!.toLowerCase();
    final dtMatch = _datetimePattern.firstMatch(tail);
    final publishedAt = dtMatch == null
        ? null
        : DateTime.tryParse(dtMatch.group(1)!);

    // 保留合法 HTTPS 下载路径，并把可能包含的裸 `+` 编码为 `%2B` 与 GitHub API 一致。
    final encodedPath = rawPath.replaceAll('+', '%2B');
    final downloadUri = Uri.parse('https://github.com$encodedPath');
    if (!isAllowedUpdateUri(downloadUri)) return null;
    return (
      downloadUri: downloadUri,
      sha256: sha256,
      publishedAt: publishedAt,
    );
  }

  /// 仅关闭本对象创建的网络客户端。
  void close() {
    if (_ownsDio) _dio.close(force: true);
    if (_ownsGithubDio) _githubDio.close(force: true);
  }
}
