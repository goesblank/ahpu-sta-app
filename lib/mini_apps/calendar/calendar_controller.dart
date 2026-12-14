import 'package:flutter/foundation.dart';

import '../../core/logging/app_log.dart';
import 'calendar_api.dart';
import 'calendar_models.dart';

/// 校历页状态控制器：内置校历即刻可用，按需异步拉取教务处官方校历原件列表。
class CalendarController extends ChangeNotifier {
  CalendarController({CalendarApi? api}) : _api = api ?? CalendarApi();

  static final _log = AppLog.logger('mini_apps.calendar');

  final CalendarApi _api;

  List<OfficialCalendarLink> _officialLinks = const [];
  bool _loading = false;
  bool _loaded = false;
  bool _disposed = false;
  String? _error;

  List<OfficialCalendarLink> get officialLinks => _officialLinks;
  bool get loading => _loading;
  String? get error => _error;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// 首次进入页面时拉取官方校历链接列表。
  Future<void> ensureLoaded() async {
    if (_loaded || _loading || _disposed) return;
    await refreshOfficialLinks();
  }

  /// 主动刷新教务处官网校历链接列表。
  Future<void> refreshOfficialLinks() async {
    if (_loading || _disposed) return;
    _loading = true;
    _error = null;
    _notify();
    try {
      final links = await _api.fetchOfficialLinks();
      if (_disposed) return;
      _officialLinks = links;
      _loaded = true;
    } catch (error, stackTrace) {
      if (_disposed) return;
      _log.warning(
        'official_links.load_failed',
        error: error,
        stackTrace: stackTrace,
      );
      _error = '暂时无法获取教务处校历原件列表，请稍后重试';
    } finally {
      _loading = false;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
