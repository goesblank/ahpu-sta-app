import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/campus_transport.dart';
import '../../core/logging/app_log.dart';
import '../../core/schedule/ahpu_calendar.dart';
import 'calendar_models.dart';

/// 读取教务处官网校历栏目（`/593/list.htm`）中的历年官方校历链接。
class CalendarApi {
  CalendarApi({Dio? dio})
    : _transport = CampusTransport.stateless(
        dio: dio,
        options: BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 15),
          headers: const {'Accept-Language': 'zh-CN,zh;q=0.9'},
        ),
      );

  static final _log = AppLog.logger('mini_apps.calendar');
  static final _anchorPattern = RegExp(
    r'''<a\b[^>]*href=["']([^"']*?/c\d+a\d+/page\.htm)["'][^>]*>([\s\S]*?)</a>''',
    caseSensitive: false,
  );
  static final _tagPattern = RegExp(r'<[^>]*>');
  static final _whitespacePattern = RegExp(r'\s+');

  final CampusTransport _transport;

  /// 拉取教务处官网历年校历页面列表。
  Future<List<OfficialCalendarLink>> fetchOfficialLinks() =>
      _log.operation('official_links.fetch', () async {
        final uri = AhpuCalendar.officialCalendarListUri;
        final response = await _transport.dio.getUri<String>(
          uri,
          options: Options(responseType: ResponseType.plain),
        );
        return parseOfficialCalendarListHtml(
          response.data ?? '',
          baseUri: uri,
        );
      });

  /// 解析教务处 `/593/list.htm` 中的历年校历链接并按 URL 去重。
  @visibleForTesting
  static List<OfficialCalendarLink> parseOfficialCalendarListHtml(
    String html, {
    required Uri baseUri,
  }) {
    final result = <OfficialCalendarLink>[];
    final seenUrls = <String>{};
    for (final match in _anchorPattern.allMatches(html)) {
      final href = (match.group(1) ?? '').trim();
      final rawTitle = (match.group(2) ?? '')
          .replaceAll(_tagPattern, ' ')
          .replaceAll('&nbsp;', ' ')
          .replaceAll(_whitespacePattern, ' ')
          .trim();
      if (href.isEmpty || rawTitle.isEmpty) continue;
      if (!rawTitle.contains('校历')) continue;
      final resolved = baseUri.resolve(href).toString();
      if (!seenUrls.add(resolved)) continue;
      result.add(OfficialCalendarLink(title: rawTitle, url: resolved));
    }
    return List.unmodifiable(result);
  }
}
