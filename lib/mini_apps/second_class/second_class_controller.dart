import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/auth/passkey_store.dart';
import '../../core/auth/portal_exceptions.dart';
import '../../core/logging/app_log.dart';
import '../../core/refresh/silent_refresh.dart';
import '../../core/schedule/pu_calendar.dart';
import 'second_class_api.dart';
import 'second_class_models.dart';
import 'second_class_store.dart';

/// 第二课堂全局状态控制器（学习页卡片与原生详情页共用单例）。
///
/// 吸收了串行写盘、静默冷却刷新与课表日程推送（[applyPuCalendarEntries]）模式。
class SecondClassController extends ChangeNotifier {
  SecondClassController._({
    Future<bool> Function()? bindingCheck,
    Future<SecondClassOverview?> Function()? readOverview,
    Future<void> Function(SecondClassOverview overview)? saveOverview,
    Future<List<SecondClassActivity>> Function()? readMyActivities,
    Future<void> Function(List<SecondClassActivity> list)? saveMyActivities,
    Future<void> Function()? clearStore,
    Future<SecondClassOverview> Function()? fetchOverview,
    Future<List<SecondClassActivity>> Function({int pageIndex, String type})?
    fetchSquare,
    Future<List<SecondClassActivity>> Function(String keyword)? searchActivities,
    Future<List<SecondClassActivity>> Function({int pageIndex})?
    fetchMyActivities,
    Future<SecondClassActivity> Function(
      String acid, {
      SecondClassActivity? fallback,
    })?
    fetchDetail,
    Future<String> Function(String acid)? enrol,
    Future<String> Function(String acid)? cancelEnrol,
    Future<void> Function(String acid)? toggleCollect,
    Future<void> Function()? recountCredits,
    DateTime Function()? now,
  }) : _bindingCheck = bindingCheck ?? _readPortalBound,
       _readOverview = readOverview ?? SecondClassStore.readOverview,
       _saveOverview = saveOverview ?? SecondClassStore.saveOverview,
       _readMyActivities = readMyActivities ?? SecondClassStore.readMyActivities,
       _saveMyActivities = saveMyActivities ?? SecondClassStore.saveMyActivities,
       _clearStore = clearStore ?? SecondClassStore.clear,
       _fetchOverview = fetchOverview ?? SecondClassApi.fetchOverview,
       _fetchSquare = fetchSquare ?? _defaultFetchSquare,
       _searchActivities = searchActivities ?? SecondClassApi.searchActivities,
       _fetchMyActivities = fetchMyActivities ?? _defaultFetchMyActivities,
       _fetchDetail = fetchDetail ?? SecondClassApi.fetchActivityDetail,
       _enrol = enrol ?? SecondClassApi.enrolActivity,
       _cancelEnrol = cancelEnrol ?? SecondClassApi.cancelEnrol,
       _toggleCollect = toggleCollect ?? SecondClassApi.toggleCollect,
       _recountCredits = recountCredits ?? SecondClassApi.triggerScoreRecount,
       _now = now ?? DateTime.now;

  /// 测试用构造，支持完整注入数据层与本地缓存。
  @visibleForTesting
  factory SecondClassController.forTesting({
    required Future<bool> Function() bindingCheck,
    Future<SecondClassOverview?> Function()? readOverview,
    Future<void> Function(SecondClassOverview overview)? saveOverview,
    Future<List<SecondClassActivity>> Function()? readMyActivities,
    Future<void> Function(List<SecondClassActivity> list)? saveMyActivities,
    Future<void> Function()? clearStore,
    Future<SecondClassOverview> Function()? fetchOverview,
    Future<List<SecondClassActivity>> Function({int pageIndex, String type})?
    fetchSquare,
    Future<List<SecondClassActivity>> Function(String keyword)? searchActivities,
    Future<List<SecondClassActivity>> Function({int pageIndex})?
    fetchMyActivities,
    Future<SecondClassActivity> Function(
      String acid, {
      SecondClassActivity? fallback,
    })?
    fetchDetail,
    Future<String> Function(String acid)? enrol,
    Future<String> Function(String acid)? cancelEnrol,
    Future<void> Function(String acid)? toggleCollect,
    Future<void> Function()? recountCredits,
    DateTime Function()? now,
  }) => SecondClassController._(
    bindingCheck: bindingCheck,
    readOverview: readOverview ?? () async => null,
    saveOverview: saveOverview ?? (_) async {},
    readMyActivities: readMyActivities ?? () async => const [],
    saveMyActivities: saveMyActivities ?? (_) async {},
    clearStore: clearStore ?? () async {},
    fetchOverview: fetchOverview,
    fetchSquare: fetchSquare,
    searchActivities: searchActivities,
    fetchMyActivities: fetchMyActivities,
    fetchDetail: fetchDetail,
    enrol: enrol,
    cancelEnrol: cancelEnrol,
    toggleCollect: toggleCollect,
    recountCredits: recountCredits,
    now: now,
  );

  static final SecondClassController instance = SecondClassController._();
  static final _log = AppLog.logger('second_class.controller');

  static const Duration autoSyncCooldown = Duration(minutes: 90);

  static Future<bool> _readPortalBound() async =>
      await PasskeyStore.read() != null;

  static Future<List<SecondClassActivity>> _defaultFetchSquare({
    int pageIndex = 1,
    String type = '',
  }) => SecondClassApi.fetchSquareActivities(pageIndex: pageIndex, type: type);

  static Future<List<SecondClassActivity>> _defaultFetchMyActivities({
    int pageIndex = 1,
  }) => SecondClassApi.fetchMyActivities(pageIndex: pageIndex);

  final Future<bool> Function() _bindingCheck;
  final Future<SecondClassOverview?> Function() _readOverview;
  final Future<void> Function(SecondClassOverview overview) _saveOverview;
  final Future<List<SecondClassActivity>> Function() _readMyActivities;
  final Future<void> Function(List<SecondClassActivity> list) _saveMyActivities;
  final Future<void> Function() _clearStore;
  final Future<SecondClassOverview> Function() _fetchOverview;
  final Future<List<SecondClassActivity>> Function({int pageIndex, String type})
  _fetchSquare;
  final Future<List<SecondClassActivity>> Function(String keyword)
  _searchActivities;
  final Future<List<SecondClassActivity>> Function({int pageIndex})
  _fetchMyActivities;
  final Future<SecondClassActivity> Function(
    String acid, {
    SecondClassActivity? fallback,
  })
  _fetchDetail;
  final Future<String> Function(String acid) _enrol;
  final Future<String> Function(String acid) _cancelEnrol;
  final Future<void> Function(String acid) _toggleCollect;
  final Future<void> Function() _recountCredits;
  final DateTime Function() _now;

  SecondClassOverview? _overview;
  List<SecondClassActivity> _squareActivities = const [];
  List<SecondClassActivity> _myActivities = const [];
  List<SecondClassActivity>? _searchResults;
  String _searchKeyword = '';
  int _squarePage = 1;
  bool _squareHasMore = true;
  bool _loadingSquareMore = false;
  bool _loading = false;
  bool _searching = false;
  bool _recounting = false;
  bool _portalBound = true;
  String? _error;
  DateTime? _lastSyncedAt;
  int _bindingRevision = 0;
  Future<void>? _starting;
  Future<void>? _localLoading;
  Future<void>? _refreshing;
  Future<void> _writeQueue = Future<void>.value();

  SecondClassOverview? get overview => _overview;
  SecondClassCreditSummary? get credits => _overview?.credits;
  SecondClassProfile? get profile => _overview?.profile;
  List<SecondClassNotice> get notices => _overview?.notices ?? const [];
  List<SecondClassActivity> get squareActivities =>
      _searchResults ??
      (_squareActivities.isNotEmpty
          ? _squareActivities
          : (_overview?.weekActivities ?? const []));
  List<SecondClassActivity> get myActivities => _myActivities;
  String get searchKeyword => _searchKeyword;
  bool get isSearching => _searching;
  bool get hasActiveSearch => _searchKeyword.trim().isNotEmpty;
  bool get squareHasMore => _squareHasMore && !hasActiveSearch;
  bool get loadingSquareMore => _loadingSquareMore;
  bool get loading => _loading;
  bool get recounting => _recounting;
  bool get portalBound => _portalBound;
  String? get error => _error;

  /// 将已报名且尚未结束的第二课堂活动转换成课表日程条目。
  List<PuCalendarEntry> get upcomingCalendarEntries {
    final clock = _now();
    final entries = <PuCalendarEntry>[];
    for (final item in _myActivities) {
      final start = parseSecondClassDateTime(item.startTime);
      final end = parseSecondClassDateTime(item.endTime);
      if (start == null || end == null || !end.isAfter(start)) continue;
      if (!end.isAfter(clock)) continue;
      entries.add((
        id: item.stableCalendarId,
        title: item.name,
        address: item.location,
        start: start,
        end: end,
      ));
    }
    return List.unmodifiable(entries);
  }

  /// 幂等初始化：先加载本地缓存并核对门户绑定状态。
  Future<void> ensureStarted() => _starting ??= _start();

  Future<void> _start() async {
    await _ensureLocalLoaded();
    final revision = _bindingRevision;
    final bound = await _bindingCheck();
    if (revision != _bindingRevision) return;
    _portalBound = bound;
    notifyListeners();
    if (bound && _myActivities.isNotEmpty) {
      unawaited(applyPuCalendarEntries?.call(upcomingCalendarEntries));
    }
  }

  Future<void> _ensureLocalLoaded() => _localLoading ??= _loadLocal();

  Future<void> _loadLocal() async {
    final overview = await _readOverview();
    final mine = await _readMyActivities();
    _overview = overview;
    _myActivities = List.unmodifiable(mine);
    _lastSyncedAt = overview?.fetchedAt;
    notifyListeners();
  }

  /// 门户绑定或解绑时的统一通知回调。
  Future<void> onPortalBindingChanged(bool bound) async {
    final revision = ++_bindingRevision;
    _portalBound = bound;
    _error = null;
    if (!bound) {
      _overview = null;
      _squareActivities = const [];
      _myActivities = const [];
      _searchResults = null;
      _searchKeyword = '';
      _lastSyncedAt = null;
      notifyListeners();
      await _enqueueWrite(_clearStore);
      await applyPuCalendarEntries?.call(const []);
      return;
    }
    notifyListeners();
    await _ensureLocalLoaded();
    if (revision != _bindingRevision) return;
    await refresh(userInitiated: false, trigger: 'binding_changed');
  }

  /// 供课表页面主动拉取已报名未开始的第二课堂日程（带冷却控制）。
  Future<List<PuCalendarEntry>?> fetchUpcomingCalendarEntries({
    bool automatic = false,
  }) async {
    await ensureStarted();
    if (!_portalBound) {
      SilentRefresh.skipCurrent(reason: 'unbound');
      return null;
    }
    final last = _lastSyncedAt;
    if (automatic &&
        last != null &&
        _now().difference(last) < autoSyncCooldown &&
        _myActivities.isNotEmpty) {
      SilentRefresh.skipCurrent(reason: 'fresh_cache');
      return null;
    }
    await refresh(userInitiated: !automatic, trigger: 'timetable_sync');
    return _portalBound ? upcomingCalendarEntries : null;
  }

  /// 刷新总览、活动广场首页与我的活动；并发调用共享同一次刷新。
  Future<void> refresh({
    bool userInitiated = true,
    String? trigger,
  }) {
    if (_refreshing case final pending?) {
      return SilentRefresh.join(pending);
    }
    late final Future<void> future;
    future = SilentRefresh.track(
      () => _refreshCurrent(
        userInitiated: userInitiated,
        trigger: trigger,
      ).whenComplete(() {
        if (identical(_refreshing, future)) _refreshing = null;
      }),
    );
    _refreshing = future;
    return SilentRefresh.join(future);
  }

  Future<void> _refreshCurrent({
    required bool userInitiated,
    String? trigger,
  }) async {
    final revision = _bindingRevision;
    await _ensureLocalLoaded();
    if (revision != _bindingRevision) {
      SilentRefresh.skipCurrent(reason: 'binding_changed');
      return;
    }
    final bound = await _bindingCheck();
    if (revision != _bindingRevision) {
      SilentRefresh.skipCurrent(reason: 'binding_changed');
      return;
    }
    _portalBound = bound;
    if (!bound) {
      SilentRefresh.skipCurrent(reason: 'not_bound');
      notifyListeners();
      return;
    }
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final ok = await SilentRefresh.run(
        'second_class.controller',
        action: () async {
          final overview = await _fetchOverview();
          if (revision != _bindingRevision) return;
          List<SecondClassActivity> square = overview.weekActivities;
          try {
            final fetchedSquare = await _fetchSquare(pageIndex: 1, type: '');
            if (fetchedSquare.isNotEmpty) square = fetchedSquare;
          } catch (error, stackTrace) {
            _log.warning(
              'square.fallback_to_week',
              error: error,
              stackTrace: stackTrace,
            );
          }
          List<SecondClassActivity> mine = _myActivities;
          try {
            mine = await _fetchMyActivities(pageIndex: 1);
          } catch (error, stackTrace) {
            _log.warning(
              'my_activities.fallback',
              error: error,
              stackTrace: stackTrace,
            );
          }
          if (revision != _bindingRevision) return;
          _overview = overview;
          _squareActivities = List.unmodifiable(square);
          _squarePage = 1;
          _squareHasMore = square.length >= 10;
          _myActivities = List.unmodifiable(mine);
          _lastSyncedAt = _now();
          await _enqueueWrite(() async {
            await _saveOverview(overview);
            await _saveMyActivities(mine);
          });
          await applyPuCalendarEntries?.call(upcomingCalendarEntries);
        },
        userInitiated: userInitiated,
        trigger: trigger,
        fields: {'has_cache': _overview != null},
      );
      if (!ok && userInitiated && revision == _bindingRevision) {
        _error = '加载第二课堂数据失败，请稍后重试';
      }
    } on PortalCredentialError catch (e) {
      SilentRefresh.failCurrent();
      if (revision == _bindingRevision) _error = e.message;
    } on PortalLoginError catch (e) {
      SilentRefresh.failCurrent();
      if (userInitiated && revision == _bindingRevision) _error = e.message;
    } catch (_) {
      SilentRefresh.failCurrent();
      if (userInitiated && revision == _bindingRevision) {
        _error = '加载第二课堂数据失败，请稍后重试';
      }
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// 活动广场加载下一页。
  Future<void> loadMoreSquare() async {
    if (_loadingSquareMore || !_squareHasMore || hasActiveSearch || !_portalBound) {
      return;
    }
    _loadingSquareMore = true;
    notifyListeners();
    try {
      final nextPage = _squarePage + 1;
      final more = await _fetchSquare(pageIndex: nextPage, type: '');
      if (more.isEmpty) {
        _squareHasMore = false;
      } else {
        final seen = {for (final a in _squareActivities) a.id};
        final merged = [
          ..._squareActivities,
          for (final item in more)
            if (item.id.isEmpty || seen.add(item.id)) item,
        ];
        _squareActivities = List.unmodifiable(merged);
        _squarePage = nextPage;
        _squareHasMore = more.length >= 10;
      }
    } catch (error, stackTrace) {
      _log.warning('square.load_more_failed', error: error, stackTrace: stackTrace);
    } finally {
      _loadingSquareMore = false;
      notifyListeners();
    }
  }

  /// 搜索全校活动；空关键字时还原广场列表。
  Future<void> search(String keyword) async {
    final trimmed = keyword.trim();
    _searchKeyword = trimmed;
    if (trimmed.isEmpty) {
      _searchResults = null;
      _searching = false;
      notifyListeners();
      return;
    }
    _searching = true;
    _error = null;
    notifyListeners();
    try {
      final list = await _searchActivities(trimmed);
      if (_searchKeyword == trimmed) {
        _searchResults = List.unmodifiable(list);
      }
    } catch (error, stackTrace) {
      _log.warning('activities.search_failed', error: error, stackTrace: stackTrace);
      if (_searchKeyword == trimmed) {
        _error = '搜索活动失败，请稍后重试';
      }
    } finally {
      if (_searchKeyword == trimmed) {
        _searching = false;
        notifyListeners();
      }
    }
  }

  /// 触发服务端重算最新学分并重新拉取总览。
  Future<String?> recountCredits() async {
    if (_recounting || !_portalBound) return null;
    _recounting = true;
    notifyListeners();
    try {
      await _recountCredits();
      await refresh(userInitiated: true, trigger: 'recount_credits');
      return null;
    } on PortalException catch (e) {
      return e.message;
    } catch (error, stackTrace) {
      _log.warning('credits.recount_failed', error: error, stackTrace: stackTrace);
      return '重算学分失败，请稍后再试';
    } finally {
      _recounting = false;
      notifyListeners();
    }
  }

  /// 拉取单个活动完整详情。
  Future<SecondClassActivity> fetchDetail(SecondClassActivity activity) =>
      _fetchDetail(activity.id, fallback: activity);

  /// 报名参加活动并同步局部列表与课表日程。
  Future<String> enrolActivity(SecondClassActivity activity) async {
    final statusText = await _enrol(activity.id);
    final updated = activity.copyWith(
      enrolled: true,
      enrolStatusText: statusText,
      enrolledCount: activity.enrolledCount == null
          ? null
          : activity.enrolledCount! + 1,
    );
    _patchActivityLocally(updated, addToMine: true);
    await _enqueueWrite(() => _saveMyActivities(_myActivities));
    await applyPuCalendarEntries?.call(upcomingCalendarEntries);
    return statusText;
  }

  /// 取消报名并同步局部列表与课表日程。
  Future<String> cancelEnrolActivity(SecondClassActivity activity) async {
    final msg = await _cancelEnrol(activity.id);
    final updated = activity.copyWith(
      enrolled: false,
      enrolStatusText: '',
      enrolledCount: activity.enrolledCount == null
          ? null
          : (activity.enrolledCount! > 0 ? activity.enrolledCount! - 1 : 0),
    );
    _patchActivityLocally(updated, removeFromMine: true);
    await _enqueueWrite(() => _saveMyActivities(_myActivities));
    await applyPuCalendarEntries?.call(upcomingCalendarEntries);
    return msg;
  }

  /// 切换活动收藏状态。
  Future<void> toggleCollectActivity(SecondClassActivity activity) async {
    await _toggleCollect(activity.id);
    _patchActivityLocally(activity.copyWith(collected: !activity.collected));
  }

  void _patchActivityLocally(
    SecondClassActivity updated, {
    bool addToMine = false,
    bool removeFromMine = false,
  }) {
    List<SecondClassActivity> replaceIn(List<SecondClassActivity> source) =>
        List.unmodifiable([
          for (final item in source) item.id == updated.id ? updated : item,
        ]);

    if (_squareActivities.isNotEmpty) {
      _squareActivities = replaceIn(_squareActivities);
    }
    if (_searchResults != null) {
      _searchResults = replaceIn(_searchResults!);
    }
    if (removeFromMine) {
      _myActivities = List.unmodifiable(
        _myActivities.where((item) => item.id != updated.id),
      );
    } else if (addToMine) {
      final exists = _myActivities.any((item) => item.id == updated.id);
      _myActivities = exists
          ? replaceIn(_myActivities)
          : List.unmodifiable([updated, ..._myActivities]);
    } else {
      _myActivities = replaceIn(_myActivities);
    }
    notifyListeners();
  }

  Future<void> _enqueueWrite(Future<void> Function() task) {
    final next = _writeQueue.then((_) => task());
    _writeQueue = next.catchError((Object _) {});
    return next;
  }
}
