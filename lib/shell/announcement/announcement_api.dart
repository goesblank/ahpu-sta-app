import 'package:dio/dio.dart';

import '../../core/config/api_endpoints.dart';
import '../../core/logging/app_log.dart';
import '../../core/logging/http_diagnostics.dart';
import '../../core/network/owned_api_client.dart';
import 'announcement_models.dart';

/// 一次公告请求的结果。
class AnnouncementFetchResult {
  const AnnouncementFetchResult({
    required this.notModified,
    this.items,
    this.etag,
    this.lastModified,
  });

  /// 服务端返回 304，应沿用缓存。
  final bool notModified;

  /// 200 时的新列表；304 时为 null。
  final List<Announcement>? items;
  final String? etag;
  final String? lastModified;
}

/// 公告拉取客户端：优先使用自有服务后端；未配置后端时零服务器直连本仓库
/// GitHub 静态 `announcements.json`（不发送任何门户凭据或客户端隐私标识）。
/// 网络或格式错误直接抛出，由调用方静默处理。
class AnnouncementApi {
  static final _log = AppLog.logger('shell.announcement.api');

  AnnouncementApi({Dio? dio, Dio? githubDio})
    : _ownsDio = dio == null,
      _ownsGithubDio = githubDio == null,
      _dio =
          dio ??
          createOwnedApiDio(
            options: BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 10),
              responseType: ResponseType.json,
            ),
          ),
      _githubDio =
          githubDio ??
          _createGithubAnnouncementDio();

  static Dio _createGithubAnnouncementDio() {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 12),
        responseType: ResponseType.plain,
        headers: const {'Accept': 'application/json, text/plain'},
      ),
    );
    installHttpDiagnostics(dio);
    return dio;
  }

  final Dio _dio;
  final Dio _githubDio;
  final bool _ownsDio;
  final bool _ownsGithubDio;

  /// 带条件头请求；只有传入非 null 的校验值才会发对应请求头。
  Future<AnnouncementFetchResult> fetch({
    String? etag,
    String? lastModified,
  }) async {
    if (kHasOwnedApi) {
      return _fetchFrom(
        _dio,
        kAnnouncementEndpoint,
        etag: etag,
        lastModified: lastModified,
        treat404AsEmpty: false,
      );
    }
    if (kHasGithubRelease && kGithubAnnouncementEndpoint.isNotEmpty) {
      return _fetchFrom(
        _githubDio,
        kGithubAnnouncementEndpoint,
        etag: etag,
        lastModified: lastModified,
        treat404AsEmpty: true,
      );
    }
    return const AnnouncementFetchResult(notModified: false, items: []);
  }

  Future<AnnouncementFetchResult> _fetchFrom(
    Dio client,
    String url, {
    String? etag,
    String? lastModified,
    required bool treat404AsEmpty,
  }) async {
    final response = await client.get<Object?>(
      url,
      options: Options(
        headers: {'If-None-Match': ?etag, 'If-Modified-Since': ?lastModified},
        validateStatus: (s) =>
            s != null &&
            ((s >= 200 && s < 300) ||
                s == 304 ||
                (treat404AsEmpty && s == 404)),
      ),
    );
    _log.debug(
      'fetch.response',
      fields: {
        'status_code': response.statusCode,
        'not_modified': response.statusCode == 304,
      },
    );
    if (response.statusCode == 304) {
      return const AnnouncementFetchResult(notModified: true);
    }
    if (treat404AsEmpty && response.statusCode == 404) {
      return const AnnouncementFetchResult(notModified: false, items: []);
    }
    return AnnouncementFetchResult(
      notModified: false,
      items: parseAnnouncementResponse(response.data),
      etag: response.headers.value('etag'),
      lastModified: response.headers.value('last-modified'),
    );
  }

  /// 释放本类创建的客户端，外部注入的客户端由调用方管理。
  void close() {
    if (_ownsDio) _dio.close(force: true);
    if (_ownsGithubDio) _githubDio.close(force: true);
  }
}
