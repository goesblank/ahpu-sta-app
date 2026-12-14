import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../app_directories.dart';
import '../auth/portal_exceptions.dart';
import '../auth/portal_session.dart';
import '../auth/service_auth_spec.dart';
import '../auth/session_executor.dart';
import '../config/campus_config.dart';
import '../logging/app_log.dart';

/// 微校园服务大厅中的单个微应用条目。
class WxsmartAppItem {
  const WxsmartAppItem({
    required this.category,
    required this.functionCode,
    required this.functionName,
    required this.webUrl,
    this.iconUrl = '',
    this.cardType,
  });

  /// 所属分类名称（如「教学服务」「图书服务」等）。
  final String category;

  /// 服务大厅后台功能编码。
  final String functionCode;

  /// 服务展示名称。
  final String functionName;

  /// 服务端返回的原始跳转地址（可能为绝对或相对路径，或 `#`/`null`）。
  final String webUrl;

  /// 服务端返回的图标地址。
  final String iconUrl;

  /// 一卡通类业务的流程编号；普通 Web 跳转通常为空或 0。
  final int? cardType;

  /// 将 [webUrl] 解析为可直接加载的 `http`/`https` 绝对地址；无效占位返回 null。
  Uri? get resolvedWebUri {
    final trimmed = webUrl.trim();
    if (trimmed.isEmpty ||
        trimmed == '#' ||
        trimmed.toLowerCase() == 'null' ||
        trimmed.toLowerCase().startsWith('javascript:')) {
      return null;
    }
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null) return null;
    final absolute = parsed.hasScheme
        ? parsed
        : WxsmartServiceHall.hallIndexUri.resolveUri(parsed);
    final scheme = absolute.scheme.toLowerCase();
    if ((scheme != 'http' && scheme != 'https') || absolute.host.isEmpty) {
      return null;
    }
    return absolute;
  }

  /// 该条目是否具备可直接打开的网页入口。
  bool get hasUsableWebUrl => resolvedWebUri != null;
}

/// 从微校园服务大厅拉取到的微应用目录快照。
class WxsmartCatalog {
  const WxsmartCatalog({
    required this.items,
    required this.fetchedAt,
    this.identity,
  });

  /// 服务端返回的用户身份标识（如学生 `"1"`）。
  final String? identity;

  /// 全部微应用条目（保留服务端分组与顺序）。
  final List<WxsmartAppItem> items;

  /// 本次拉取时间戳。
  final DateTime fetchedAt;

  /// 具备有效网页链接的微应用条目。
  List<WxsmartAppItem> get usableItems => [
    for (final item in items)
      if (item.hasUsableWebUrl) item,
  ];

  /// 按分类归组的可访问微应用列表，保留分类原始顺序。
  Map<String, List<WxsmartAppItem>> get usableByCategory {
    final grouped = <String, List<WxsmartAppItem>>{};
    for (final item in items) {
      if (!item.hasUsableWebUrl) continue;
      final key = item.category.trim().isEmpty ? '校园服务' : item.category.trim();
      (grouped[key] ??= <WxsmartAppItem>[]).add(item);
    }
    return grouped;
  }
}

/// 面向具体独立小程序的微校园服务大厅入口匹配策略。
class WxsmartAppPreset {
  const WxsmartAppPreset({
    required this.slotId,
    required this.displayName,
    this.exactNames = const [],
    this.nameKeywords = const [],
    this.excludeNameKeywords = const [],
    this.urlKeywords = const [],
    this.excludeUrlKeywords = const [],
  });

  /// 独立模块槽位标识，用于本地持久化用户的自定义选择。
  final String slotId;

  /// 面向用户的目标服务名称。
  final String displayName;

  /// 精确名称匹配列表（优先级最高）。
  final List<String> exactNames;

  /// 按优先级排序的名称关键词。
  final List<String> nameKeywords;

  /// 名称排除关键词（命中时跳过，精确匹配除外）。
  final List<String> excludeNameKeywords;

  /// 按优先级排序的目标 URL 主机/路径特征关键词。
  final List<String> urlKeywords;

  /// URL 排除特征关键词。
  final List<String> excludeUrlKeywords;

  /// 移动教务预设（含空教室查询、移动课表与移动成绩等）。
  static const mobileJwxt = WxsmartAppPreset(
    slotId: 'mobile-jwxt',
    displayName: '移动教务',
    exactNames: ['移动教务', '掌上教务', '微教务'],
    nameKeywords: ['移动教务', '掌上教务', '微教务', '空教室', '教务'],
    excludeNameKeywords: ['教务处', '通知', '公告', '新闻', '指南'],
    urlKeywords: ['yd.xjwxt', '/app-web', '/app-ws'],
  );

  /// 图书馆座位预约预设（与 OPAC 馆藏查询独立）。
  static const librarySeat = WxsmartAppPreset(
    slotId: 'library-seat',
    displayName: '图书馆座位预约',
    exactNames: ['座位预约', '图书馆座位预约', '图书座位预约', '图书馆选座', '空间预约'],
    nameKeywords: ['座位预约', '图书馆座位', '选座', '研习间', '研修间', '空间预约', '座位'],
    excludeNameKeywords: ['馆藏', '书目', '借阅', '电子资源', '期刊', '检索'],
    urlKeywords: ['seat', 'ic.', 'reserve', 'studyroom', 'kjyy', 'zwyy'],
    excludeUrlKeywords: ['opac.'],
  );

  /// 从 [items] 中挑选最佳匹配条目；优先尊重用户已记住的 [preferredFunctionCode]。
  WxsmartAppItem? match(
    Iterable<WxsmartAppItem> items, {
    String? preferredFunctionCode,
  }) {
    final usable = [
      for (final item in items)
        if (item.hasUsableWebUrl) item,
    ];
    if (preferredFunctionCode != null && preferredFunctionCode.isNotEmpty) {
      for (final item in usable) {
        if (item.functionCode == preferredFunctionCode) {
          return item;
        }
      }
    }

    WxsmartAppItem? best;
    var bestScore = 0;
    for (final item in usable) {
      final score = _score(item);
      if (score > bestScore) {
        bestScore = score;
        best = item;
      }
    }
    return bestScore >= 30 ? best : null;
  }

  int _score(WxsmartAppItem item) {
    final name = item.functionName.trim().toLowerCase();
    final url = (item.resolvedWebUri?.toString() ?? '').toLowerCase();
    for (final exact in exactNames) {
      if (name == exact.toLowerCase()) {
        return 120;
      }
    }
    for (final excluded in excludeNameKeywords) {
      if (name.contains(excluded.toLowerCase())) return 0;
    }
    for (final excluded in excludeUrlKeywords) {
      if (url.contains(excluded.toLowerCase())) return 0;
    }

    var score = 0;
    for (var i = 0; i < nameKeywords.length; i++) {
      if (name.contains(nameKeywords[i].toLowerCase())) {
        score += (60 - i * 6).clamp(20, 60);
        break;
      }
    }
    for (var i = 0; i < urlKeywords.length; i++) {
      if (url.contains(urlKeywords[i].toLowerCase())) {
        score += (55 - i * 5).clamp(20, 55);
        break;
      }
    }
    return score;
  }
}

/// 安徽工程大学微校园服务大厅目录客户端。
///
/// 通过统一门户 CAS 会话登录 `wxsmart` 后调用 `api/getUserInfo` 与
/// `api/functionList`，免去网页端微信绑定弹窗，直接取得各微应用的真实跳转入口。
class WxsmartServiceHall {
  WxsmartServiceHall({
    SessionExecutor? executor,
    DateTime Function()? now,
  }) : _suppliedExecutor = executor,
       _now = now ?? DateTime.now;

  static final instance = WxsmartServiceHall();
  static final _log = AppLog.logger('core.network.wxsmart');
  static const _spec = AhpuWxsmartSpec();

  /// 目录内存缓存有效期，避免频繁切换模块重复拉取目录。
  static const cacheTtl = Duration(minutes: 10);

  /// 服务大厅网页原始入口（用于相对地址解析与兜底打开）。
  static Uri get hallIndexUri =>
      Uri.parse('http://${CampusHosts.wxsmart}/newpage/html/index.html');

  /// 获取微校园用户身份接口。
  static Uri get userInfoUri =>
      Uri.parse('http://${CampusHosts.wxsmart}/microcampus/api/getUserInfo');

  /// 获取微校园全量微应用目录接口。
  static Uri get functionListUri =>
      Uri.parse('http://${CampusHosts.wxsmart}/microcampus/api/functionList');

  final SessionExecutor? _suppliedExecutor;
  final DateTime Function() _now;

  WxsmartCatalog? _cached;
  Future<WxsmartCatalog>? _inflight;

  SessionExecutor get _executor =>
      _suppliedExecutor ?? PortalSession.instance.executor;

  /// 拉取微校园服务大厅目录；并发调用自动合流，命中有效缓存直接返回。
  Future<WxsmartCatalog> loadCatalog({bool forceRefresh = false}) {
    final cached = _cached;
    if (!forceRefresh &&
        cached != null &&
        _now().difference(cached.fetchedAt) < cacheTtl) {
      return Future<WxsmartCatalog>.value(cached);
    }
    final pending = _inflight;
    if (!forceRefresh && pending != null) {
      return pending;
    }
    late final Future<WxsmartCatalog> future;
    future = _fetchCatalog().whenComplete(() {
      if (identical(_inflight, future)) {
        _inflight = null;
      }
    });
    _inflight = future;
    return future;
  }

  /// 清空内存目录缓存（如门户解绑或重新绑定时调用）。
  void clearCache() {
    _cached = null;
    _inflight = null;
  }

  Future<WxsmartCatalog> _fetchCatalog() =>
      _log.operation('wxsmart.catalog.load', () async {
        final identity = await _fetchIdentity();
        final payload = <String, Object?>{
          if (identity != null && identity.isNotEmpty) 'identity': identity,
        };
        final response = await _executor.execute(
          _spec,
          () => RequestOptions(
            path: functionListUri.toString(),
            method: 'POST',
            data: jsonEncode(payload),
            contentType: Headers.jsonContentType,
            responseType: ResponseType.plain,
            headers: {
              'Accept': 'application/json, text/plain, */*',
              'Referer': hallIndexUri.toString(),
              'Origin': 'http://${CampusHosts.wxsmart}',
            },
          ),
        );
        requireServiceSuccess(
          response,
          endpoint: '/microcampus/api/functionList',
          service: _spec.id,
        );
        final catalog = parseFunctionListResponse(
          response.data,
          identity: identity,
          fetchedAt: _now(),
        );
        _cached = catalog;
        _log.info(
          'wxsmart.catalog.loaded',
          fields: {
            'total_count': catalog.items.length,
            'usable_count': catalog.usableItems.length,
            'category_count': catalog.usableByCategory.length,
            'entries': [
              for (final item in catalog.usableItems)
                {
                  'code': item.functionCode,
                  'name': item.functionName,
                  'category': item.category,
                  'path': item.resolvedWebUri?.path ?? '',
                },
            ],
          },
        );
        return catalog;
      });

  Future<String?> _fetchIdentity() async {
    try {
      final response = await _executor.execute(
        _spec,
        () => RequestOptions(
          path: userInfoUri.toString(),
          method: 'POST',
          data: jsonEncode(const {'type': 1}),
          contentType: Headers.jsonContentType,
          responseType: ResponseType.plain,
          headers: {
            'Accept': 'application/json, text/plain, */*',
            'Referer': hallIndexUri.toString(),
            'Origin': 'http://${CampusHosts.wxsmart}',
          },
        ),
      );
      requireServiceSuccess(
        response,
        endpoint: '/microcampus/api/getUserInfo',
        service: _spec.id,
      );
      return parseUserIdentity(response.data);
    } on PortalCredentialError {
      rethrow;
    } on PortalNetworkError {
      rethrow;
    } catch (error, stackTrace) {
      // 个别账号或接口抖动时降级为不带 identity 直接尝试拉取目录，不阻断主流程。
      _log.warning(
        'wxsmart.userinfo.fallback',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// 从 `api/getUserInfo` 响应提取用户身份编码（如学生 `"1"`）。
  static String? parseUserIdentity(Object? raw) {
    final map = _decodeJsonMap(raw);
    if (map == null) return null;
    final data = map['data'];
    if (data is Map) {
      final id = data['identity']?.toString().trim();
      if (id != null && id.isNotEmpty) return id;
    }
    return null;
  }

  /// 解析 `api/functionList` 返回的分组（或平铺）JSON 目录。
  static WxsmartCatalog parseFunctionListResponse(
    Object? raw, {
    String? identity,
    DateTime? fetchedAt,
  }) {
    final map = _decodeJsonMap(raw);
    if (map == null) {
      throw const PortalLoginError(
        '服务大厅目录响应格式异常，请稍后重试',
        code: 'wxsmart_catalog_invalid_json',
        stage: 'wxsmart.catalog.parse',
      );
    }
    final code = '${map['code'] ?? ''}'.trim();
    if (code.isNotEmpty && code != '0000' && code != '0' && code != '200') {
      throw PortalLoginError(
        '服务大厅返回异常状态（$code），请稍后重试',
        code: 'wxsmart_catalog_rejected',
        stage: 'wxsmart.catalog.parse',
        context: {'server_code': code},
      );
    }

    final data = map['data'];
    final items = <WxsmartAppItem>[];
    if (data is Map) {
      for (final entry in data.entries) {
        final category = '${entry.key}'.trim();
        final list = entry.value;
        if (list is! List) continue;
        for (final element in list) {
          final parsed = _parseAppItem(element, category: category);
          if (parsed != null) items.add(parsed);
        }
      }
    } else if (data is List) {
      for (final element in data) {
        final parsed = _parseAppItem(element, category: '校园服务');
        if (parsed != null) items.add(parsed);
      }
    } else {
      throw const PortalLoginError(
        '服务大厅未返回可用微应用列表',
        code: 'wxsmart_catalog_empty_data',
        stage: 'wxsmart.catalog.parse',
      );
    }

    return WxsmartCatalog(
      identity: identity,
      items: List.unmodifiable(items),
      fetchedAt: fetchedAt ?? DateTime.now(),
    );
  }

  static WxsmartAppItem? _parseAppItem(
    Object? raw, {
    required String category,
  }) {
    if (raw is! Map) return null;
    final name = (raw['functionName'] ?? raw['name'] ?? '').toString().trim();
    if (name.isEmpty) return null;
    final code = (raw['functionCode'] ?? raw['code'] ?? name).toString().trim();
    final webUrl = (raw['webUrl'] ?? raw['url'] ?? '').toString().trim();
    final iconUrl = (raw['iconUrl'] ?? '').toString().trim();
    final rawCardType = raw['cardType'];
    final cardType = rawCardType is int
        ? rawCardType
        : int.tryParse('${rawCardType ?? ''}');
    return WxsmartAppItem(
      category: category,
      functionCode: code,
      functionName: name,
      webUrl: webUrl,
      iconUrl: iconUrl,
      cardType: cardType,
    );
  }

  static Map<String, dynamic>? _decodeJsonMap(Object? raw) {
    Object? value = raw;
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return null;
      try {
        value = jsonDecode(trimmed);
      } on FormatException {
        return null;
      }
    }
    return value is Map ? Map<String, dynamic>.from(value) : null;
  }
}

/// 持久化各独立模块在微校园服务大厅中选定的 `functionCode`。
///
/// 全部读写均以 `try/catch` 兜底，在无平台通道的 widget 测试环境下安全退化为无缓存。
abstract final class WxsmartSelectionStore {
  static final _log = AppLog.logger('core.network.wxsmart_store');

  static Future<File> _file() async {
    final dir = await AppDirectories.applicationDocuments();
    return File(
      '${dir.path}${Platform.pathSeparator}wxsmart'
      '${Platform.pathSeparator}selections.json',
    );
  }

  /// 读取 [slotId] 记住的服务大厅功能编码；未设置或读取失败返回 null。
  static Future<String?> read(String slotId) async {
    try {
      final file = await _file();
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      final value = decoded[slotId]?.toString().trim();
      return (value == null || value.isEmpty) ? null : value;
    } catch (error, stackTrace) {
      _log.warning(
        'wxsmart.selection.read_failed',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// 保存 [slotId] 对应的服务大厅功能编码。
  static Future<void> write(String slotId, String functionCode) async {
    try {
      final file = await _file();
      final map = <String, String>{};
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final v = entry.value?.toString();
            if (v != null && v.isNotEmpty) {
              map[entry.key.toString()] = v;
            }
          }
        }
      }
      map[slotId] = functionCode;
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(map));
    } catch (error, stackTrace) {
      _log.warning(
        'wxsmart.selection.write_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// 清除所有已记住的服务大厅入口映射。
  static Future<void> clearAll() async {
    try {
      final file = await _file();
      if (await file.exists()) {
        await file.delete();
      }
    } on PathNotFoundException {
      return;
    } catch (error, stackTrace) {
      _log.warning(
        'wxsmart.selection.clear_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}
