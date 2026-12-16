import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

import '../logging/app_log.dart';
import 'weather_api.dart';
import 'weather_models.dart';
import 'weather_store.dart';

/// 校园天气更新后的可选联动回调（供主宿主注册触发明日课表提醒刷新，保持 `core/` 零业务反向依赖）。
VoidCallback? onCampusWeatherUpdated;

/// 双校区校园天气控制器：本地 30 分钟缓存优先、单飞静默刷新、离线无感降级。
class WeatherController extends ChangeNotifier {
  WeatherController._({
    Future<WeatherPrefs> Function()? readPrefs,
    Future<void> Function(WeatherPrefs prefs)? savePrefs,
    Future<CampusWeatherSnapshot?> Function(CampusZone campus)? readCache,
    Future<void> Function(CampusWeatherSnapshot snapshot)? saveCache,
    Future<CampusWeatherSnapshot> Function(CampusZone campus)? fetchForecast,
    DateTime Function()? now,
    this._allowNetworkInTests = false,
  }) : _readPrefs = readPrefs ?? WeatherStore.readPrefs,
       _savePrefs = savePrefs ?? WeatherStore.savePrefs,
       _readCache = readCache ?? WeatherStore.readCache,
       _saveCache = saveCache ?? WeatherStore.saveCache,
       _fetchForecast = fetchForecast ?? WeatherApi.fetchForecast,
       _now = now ?? DateTime.now;

  /// 测试用构造，完整注入缓存与接口并放开测试环境调用。
  @visibleForTesting
  factory WeatherController.forTesting({
    Future<WeatherPrefs> Function()? readPrefs,
    Future<void> Function(WeatherPrefs prefs)? savePrefs,
    Future<CampusWeatherSnapshot?> Function(CampusZone campus)? readCache,
    Future<void> Function(CampusWeatherSnapshot snapshot)? saveCache,
    Future<CampusWeatherSnapshot> Function(CampusZone campus)? fetchForecast,
    DateTime Function()? now,
  }) => WeatherController._(
    readPrefs: readPrefs ?? () async => const WeatherPrefs(),
    savePrefs: savePrefs ?? (_) async {},
    readCache: readCache ?? (_) async => null,
    saveCache: saveCache ?? (_) async {},
    fetchForecast: fetchForecast,
    now: now,
    allowNetworkInTests: true,
  );

  static final WeatherController instance = WeatherController._();
  static final _log = AppLog.logger('weather.controller');

  /// 缓存有效期（30 分钟内直接复用，不重复请求）。
  static const Duration cacheTtl = Duration(minutes: 30);

  final Future<WeatherPrefs> Function() _readPrefs;
  final Future<void> Function(WeatherPrefs prefs) _savePrefs;
  final Future<CampusWeatherSnapshot?> Function(CampusZone campus) _readCache;
  final Future<void> Function(CampusWeatherSnapshot snapshot) _saveCache;
  final Future<CampusWeatherSnapshot> Function(CampusZone campus)
  _fetchForecast;
  final DateTime Function() _now;
  final bool _allowNetworkInTests;

  bool _enabled = true;
  CampusZone _campus = CampusZone.main;
  final Map<CampusZone, CampusWeatherSnapshot> _snapshots = {};
  bool _loading = false;
  String? _error;
  Future<void>? _starting;
  Future<void>? _refreshing;

  bool get enabled => _enabled;
  CampusZone get campus => _campus;
  CampusWeatherSnapshot? get current => _enabled ? _snapshots[_campus] : null;
  bool get loading => _loading;
  String? get error => _error;

  /// 供明日课表提醒去重使用的轻量状态键（值对象，可直接放进 Record）。
  Object get reminderInputKey => (
    _enabled,
    _campus,
    _enabled ? _snapshots[_campus]?.fetchedAt : null,
  );

  bool get _skipNetwork =>
      !_allowNetworkInTests && Platform.environment.containsKey('FLUTTER_TEST');

  /// 幂等初始化：先加载本机偏好与磁盘缓存，再按 30 分钟冷却静默更新。
  Future<void> ensureStarted() => _starting ??= _start();

  Future<void> _start() async {
    final prefs = await _readPrefs();
    _enabled = prefs.enabled;
    _campus = prefs.campus;
    final cached = await _readCache(_campus);
    if (cached != null) {
      _snapshots[_campus] = cached;
    }
    notifyListeners();
    if (_enabled && !_skipNetwork) {
      unawaited(refresh(force: false));
    }
  }

  /// 开关「校园天气与出行提示」；关闭后立刻隐藏全部天气组件并停止请求。
  Future<void> setEnabled(bool value) async {
    await ensureStarted();
    if (_enabled == value) return;
    _enabled = value;
    _error = null;
    notifyListeners();
    await _savePrefs(WeatherPrefs(enabled: _enabled, campus: _campus));
    onCampusWeatherUpdated?.call();
    if (_enabled && !_skipNetwork) {
      unawaited(refresh(force: false));
    }
  }

  /// 切换当前关注的校区（校本部 / 国际工程师学院）。
  Future<void> selectCampus(CampusZone zone) async {
    await ensureStarted();
    if (_campus == zone) return;
    _campus = zone;
    _error = null;
    if (!_snapshots.containsKey(zone)) {
      final cached = await _readCache(zone);
      if (cached != null) {
        _snapshots[zone] = cached;
      }
    }
    notifyListeners();
    await _savePrefs(WeatherPrefs(enabled: _enabled, campus: _campus));
    onCampusWeatherUpdated?.call();
    if (_enabled && !_skipNetwork) {
      unawaited(refresh(force: false));
    }
  }

  /// 静默或强制刷新当前校区天气；离线/失败时保留旧缓存且不向外抛异常。
  Future<void> refresh({bool force = false}) {
    if (!_enabled) return Future<void>.value();
    final existing = _snapshots[_campus];
    if (!force &&
        existing != null &&
        _now().difference(existing.fetchedAt) < cacheTtl) {
      return Future<void>.value();
    }
    if (_refreshing case final pending?) return pending;
    final targetCampus = _campus;
    final work = _doRefresh(targetCampus).whenComplete(() {
      _refreshing = null;
    });
    _refreshing = work;
    return work;
  }

  Future<void> _doRefresh(CampusZone targetCampus) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final fresh = await _fetchForecast(targetCampus);
      _snapshots[targetCampus] = fresh;
      await _saveCache(fresh);
      onCampusWeatherUpdated?.call();
    } catch (error, stackTrace) {
      _log.warning(
        'refresh.degraded',
        fields: {'campus': targetCampus.id},
        error: error,
        stackTrace: stackTrace,
      );
      _error = '天气更新失败，请稍后重试';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// 为指定日期返回明日提醒所需的天气后缀映射（仅含未来 5 天内有异常天气的日期）。
  Map<String, String> buildReminderWeatherSuffixes() {
    final snap = current;
    if (snap == null) return const {};
    final map = <String, String>{};
    for (final day in snap.daily) {
      final suffix = buildNextDayReminderWeatherSuffix(
        weather: snap,
        tomorrow: day.date,
      );
      if (suffix != null) {
        final key =
            '${day.date.year.toString().padLeft(4, '0')}-'
            '${day.date.month.toString().padLeft(2, '0')}-'
            '${day.date.day.toString().padLeft(2, '0')}';
        map[key] = suffix;
      }
    }
    return map;
  }

  /// 构造供桌面小组件使用的轻量天气快照；关闭开关或无缓存时返回 null。
  Map<String, Object?>? buildWidgetWeatherPayload({DateTime? now}) {
    final snap = current;
    if (snap == null) return null;
    return buildWidgetWeatherPayloadJson(weather: snap, now: now ?? _now());
  }

  /// 测试用：直接写入内存天气状态并重置启动标记。
  @visibleForTesting
  void debugSetState({
    bool enabled = true,
    CampusZone campus = CampusZone.main,
    CampusWeatherSnapshot? snapshot,
  }) {
    _starting = Future<void>.value();
    _enabled = enabled;
    _campus = campus;
    _snapshots.clear();
    if (snapshot != null) {
      _snapshots[snapshot.campus] = snapshot;
    }
    _loading = false;
    _error = null;
    notifyListeners();
  }
}
