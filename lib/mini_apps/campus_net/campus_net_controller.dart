import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/auth/passkey_store.dart';
import '../../core/logging/app_log.dart';
import '../../core/network/vpn_gateway.dart';
import 'campus_net_bridge.dart';
import 'campus_net_models.dart';
import 'campus_net_probe.dart';
import 'campus_net_script.dart';
import 'campus_net_store.dart';

/// 校园网一键连接控制器：统一管理安全凭据、Wi-Fi 进程绑定、204 探测与自动化状态机。
class CampusNetController extends ChangeNotifier {
  CampusNetController._({
    Future<CampusNetConfig> Function()? readConfig,
    Future<void> Function(CampusNetConfig config)? saveConfig,
    Future<void> Function()? clearConfig,
    Future<String?> Function()? readPortalStudentId,
    Future<CampusWifiStatus> Function()? getWifiStatus,
    Future<CampusWifiStatus> Function()? bindToWifi,
    Future<void> Function()? unbindNetwork,
    Future<CampusNetProbeResult> Function()? probe,
    Future<void> Function()? notifyNetworkChanged,
    DateTime Function()? now,
  }) : _readConfig = readConfig ?? CampusNetStore.read,
       _saveConfig = saveConfig ?? CampusNetStore.save,
       _clearConfig = clearConfig ?? CampusNetStore.clear,
       _readPortalStudentId = readPortalStudentId ?? _defaultPortalStudentId,
       _getWifiStatus = getWifiStatus ?? CampusWifiBridge.getWifiStatus,
       _bindToWifi = bindToWifi ?? CampusWifiBridge.bindToWifi,
       _unbindNetwork = unbindNetwork ?? CampusWifiBridge.unbindNetwork,
       _probe = probe ?? CampusNetProbe().probe,
       _notifyNetworkChanged =
           notifyNetworkChanged ?? _defaultNotifyNetworkChanged,
       _now = now ?? DateTime.now;

  /// 测试用构造，完整注入 Wi-Fi 桥接、204 探测与存储。
  @visibleForTesting
  factory CampusNetController.forTesting({
    Future<CampusNetConfig> Function()? readConfig,
    Future<void> Function(CampusNetConfig config)? saveConfig,
    Future<void> Function()? clearConfig,
    Future<String?> Function()? readPortalStudentId,
    Future<CampusWifiStatus> Function()? getWifiStatus,
    Future<CampusWifiStatus> Function()? bindToWifi,
    Future<void> Function()? unbindNetwork,
    Future<CampusNetProbeResult> Function()? probe,
    Future<void> Function()? notifyNetworkChanged,
    DateTime Function()? now,
  }) => CampusNetController._(
    readConfig: readConfig ?? () async => const CampusNetConfig(),
    saveConfig: saveConfig ?? (_) async {},
    clearConfig: clearConfig ?? () async {},
    readPortalStudentId: readPortalStudentId ?? () async => null,
    getWifiStatus:
        getWifiStatus ?? () async => const CampusWifiStatus(connected: true),
    bindToWifi:
        bindToWifi ??
        () async => const CampusWifiStatus(connected: true, bound: true),
    unbindNetwork: unbindNetwork ?? () async {},
    probe:
        probe ??
        () async => const CampusNetProbeResult(kind: CampusNetProbeKind.online),
    notifyNetworkChanged: notifyNetworkChanged ?? () async {},
    now: now,
  );

  static final CampusNetController instance = CampusNetController._();
  static final _log = AppLog.logger('campus_net.controller');

  static Future<String?> _defaultPortalStudentId() async {
    final bundle = await PasskeyStore.read();
    final id = bundle?.studentId?.trim();
    return (id == null || id.isEmpty) ? null : id;
  }

  static Future<void> _defaultNotifyNetworkChanged() =>
      VpnGateway.instance.networkChanged();

  final Future<CampusNetConfig> Function() _readConfig;
  final Future<void> Function(CampusNetConfig config) _saveConfig;
  final Future<void> Function() _clearConfig;
  final Future<String?> Function() _readPortalStudentId;
  final Future<CampusWifiStatus> Function() _getWifiStatus;
  final Future<CampusWifiStatus> Function() _bindToWifi;
  final Future<void> Function() _unbindNetwork;
  final Future<CampusNetProbeResult> Function() _probe;
  final Future<void> Function() _notifyNetworkChanged;
  final DateTime Function() _now;

  CampusNetConfig _config = const CampusNetConfig();
  CampusWifiStatus _wifiStatus = const CampusWifiStatus(connected: false);
  CampusNetPhase _phase = CampusNetPhase.idle;
  String _statusMessage = '连接校园网 Wi-Fi 后点击下方按钮一键上线';
  Uri? _activePortalUri;
  bool _forceRelogin = false;
  bool _triedFallbackPortal = false;
  bool _showWebView = false;
  bool _networkBound = false;
  int _sessionToken = 0;
  Timer? _timeoutTimer;
  Future<void>? _starting;

  CampusNetConfig get config => _config;
  CampusWifiStatus get wifiStatus => _wifiStatus;
  CampusNetPhase get phase => _phase;
  String get statusMessage => _statusMessage;
  Uri? get activePortalUri => _activePortalUri;
  int get portalSessionId => _sessionToken;
  bool get forceRelogin => _forceRelogin;
  bool get showWebView => _showWebView;
  bool get isBusy => _phase.isBusy;

  /// 幂等加载本地配置与当前 Wi-Fi 状态。
  Future<void> ensureStarted() => _starting ??= _start();

  Future<void> _start() async {
    _config = await _readConfig();
    if (_config.username.isEmpty) {
      final portalId = await _readPortalStudentId();
      if (portalId != null && portalId.isNotEmpty) {
        _config = _config.copyWith(username: portalId);
      }
    }
    _wifiStatus = await _getWifiStatus();
    if (_wifiStatus.connected &&
        _wifiStatus.validated &&
        !_wifiStatus.captivePortal) {
      _phase = CampusNetPhase.online;
      _statusMessage = '当前 Wi-Fi 已连接外网';
    } else if (_wifiStatus.connected && _wifiStatus.captivePortal) {
      _phase = CampusNetPhase.idle;
      _statusMessage = '检测到校园网 Wi-Fi 需要登录认证，点击一键连接';
    }
    notifyListeners();
  }

  /// 重新读取当前 Wi-Fi 状态。
  Future<void> refreshWifiStatus() async {
    _wifiStatus = await _getWifiStatus();
    notifyListeners();
  }

  /// 一键填入已绑定统一门户的学号。
  Future<String?> importPortalStudentId() async {
    final id = await _readPortalStudentId();
    if (id != null && id.isNotEmpty) {
      _config = _config.copyWith(username: id);
      notifyListeners();
    }
    return id;
  }

  /// 保存用户编辑的账号、密码与运营商设置。
  Future<void> updateConfig({
    required String username,
    required String password,
    required CampusNetOperator operator,
    String customOperatorKeyword = '',
  }) async {
    _config = _config.copyWith(
      username: username.trim(),
      password: password,
      operator: operator,
      customOperatorKeyword: customOperatorKeyword.trim(),
    );
    await _saveConfig(_config);
    notifyListeners();
  }

  /// 清空已保存的校园网凭据。
  Future<void> clearCredentials() async {
    await _clearConfig();
    _config = const CampusNetConfig();
    notifyListeners();
  }

  void setWebViewVisible(bool visible) {
    if (_showWebView == visible) return;
    _showWebView = visible;
    notifyListeners();
  }

  /// 构造注入当前认证页的 SAM+ 自动认证脚本。
  String buildInjectionScript() => CampusNetScript.build(
    username: _config.username,
    password: _config.password,
    operatorKeywords: _config.operatorMatchKeywords,
    forceRelogin: _forceRelogin,
    allowedPortalHost: _activePortalUri?.host,
  );

  /// 发起一键连接校园网或强制下线续期。
  Future<void> connect({bool forceRelogin = false}) async {
    await ensureStarted();
    if (!_config.hasCredentials) {
      _phase = CampusNetPhase.failed;
      _statusMessage = '请先填写校园网学号与密码';
      notifyListeners();
      return;
    }

    final token = ++_sessionToken;
    _timeoutTimer?.cancel();
    _forceRelogin = forceRelogin;
    _triedFallbackPortal = false;
    _activePortalUri = null;
    _showWebView = false;
    _phase = CampusNetPhase.checkingWifi;
    _statusMessage = '正在检查校园网 Wi-Fi 并绑定路由…';
    notifyListeners();

    try {
      final status = await _bindToWifi();
      if (token != _sessionToken) return;
      _wifiStatus = status;
      _networkBound = status.bound;
      _log.info(
        'wifi.bind.completed',
        fields: {
          'stage': 'campus_net.wifi_bind',
          'outcome': status.connected ? 'success' : 'failure',
          'details': {
            'connected': status.connected,
            'bound': status.bound,
            'captive_portal': status.captivePortal,
            'validated': status.validated,
            'force_relogin': forceRelogin,
          },
        },
      );

      if (!status.connected) {
        await _releaseBinding();
        _phase = CampusNetPhase.failed;
        _statusMessage = '未检测到已连接的 Wi-Fi，请先连接校园网无线后再试';
        notifyListeners();
        return;
      }

      _phase = CampusNetPhase.probing;
      _statusMessage = '正在探测校园网在线状态与门户入口…';
      notifyListeners();

      final probeResult = await _probe();
      if (token != _sessionToken) return;

      if (probeResult.isOnline && !forceRelogin) {
        await _completeOnline(
          token,
          message: '校园网已在线，无需重复认证',
        );
        return;
      }

      final targetUri = forceRelogin
          ? CampusNetProbe.fallbackPortalUri
          : (probeResult.portalUri ?? CampusNetProbe.defaultPortalUri);

      _activePortalUri = targetUri;
      _phase = CampusNetPhase.authenticating;
      _statusMessage = forceRelogin
          ? '正在打开校园网门户执行下线重连…'
          : '正在打开校园网认证门户并自动填表…';
      _log.info(
        'portal.open',
        fields: {
          'stage': 'campus_net.portal',
          'outcome': 'started',
          'details': {
            'probe_kind': probeResult.kind.name,
            'portal_scheme': targetUri.scheme,
            'portal_host': targetUri.host,
            'portal_path': targetUri.path,
            'force_relogin': forceRelogin,
          },
        },
      );
      _startTimeoutGuard(token);
      notifyListeners();
    } catch (error, stackTrace) {
      _log.warning('connect.failed', error: error, stackTrace: stackTrace);
      if (token != _sessionToken) return;
      await _releaseBinding();
      _phase = CampusNetPhase.failed;
      _statusMessage = '发起校园网连接失败，请确认 Wi-Fi 状态后重试';
      notifyListeners();
    }
  }

  /// 处理内嵌 WebView 注入脚本回传的状态事件。
  Future<void> handleScriptMessage(String rawJson) async {
    final token = _sessionToken;
    Map<String, dynamic> event;
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return;
      event = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return;
    }

    final type = '${event['type'] ?? ''}'.trim();
    final message = '${event['message'] ?? ''}'.trim();
    final pageHost = '${event['host'] ?? ''}'.trim();
    final pagePath = '${event['path'] ?? ''}'.trim();
    _log.debug(
      'script.event',
      fields: {
        'stage': 'campus_net.script',
        'details': {
          'event_type': type,
          'message': message,
          if (pageHost.isNotEmpty) 'page_host': pageHost,
          if (pagePath.isNotEmpty) 'page_path': pagePath,
        },
      },
    );

    switch (type) {
      case 'progress':
        if (message.isNotEmpty) {
          _statusMessage = message;
          notifyListeners();
        }
        return;
      case 'captcha':
        _timeoutTimer?.cancel();
        _phase = CampusNetPhase.needsManualAction;
        _showWebView = true;
        _statusMessage =
            message.isNotEmpty ? message : '门户需要输入图形验证码，请在下方网页完成';
        notifyListeners();
        return;
      case 'already_online':
        await _completeOnline(
          token,
          message: message.isNotEmpty ? message : '校园网当前已在线',
        );
        return;
      case 'success':
        await _verifyAfterSubmit(token);
        return;
      case 'failed':
        if (!_triedFallbackPortal &&
            _activePortalUri != CampusNetProbe.fallbackPortalUri) {
          _triedFallbackPortal = true;
          _activePortalUri = CampusNetProbe.fallbackPortalUri;
          _statusMessage = '主入口未完成认证，正在尝试备用入口…';
          notifyListeners();
          return;
        }
        _timeoutTimer?.cancel();
        _phase = CampusNetPhase.needsManualAction;
        _showWebView = true;
        _statusMessage =
            message.isNotEmpty ? message : '自动认证未成功，请查看下方网页提示或手动操作';
        notifyListeners();
        return;
    }
  }

  /// 处理内嵌认证网页的主文档资源/HTTP 加载异常，避免主入口不可达时死等超时。
  void handleWebError({
    required int errorCode,
    required String description,
    required bool isMainFrame,
    Uri? failedUri,
  }) {
    _log.warning(
      'webview.error',
      fields: {
        'stage': 'campus_net.webview',
        'outcome': 'failure',
        'reason_code': 'webview_load_failed',
        'details': {
          'error_code': errorCode,
          'description': description,
          'is_main_frame': isMainFrame,
          'failed_scheme': ?failedUri?.scheme,
          'failed_host': ?failedUri?.host,
          'failed_path': ?failedUri?.path,
        },
      },
    );
    if (!isMainFrame || _phase != CampusNetPhase.authenticating) return;
    if (!_triedFallbackPortal &&
        _activePortalUri != CampusNetProbe.fallbackPortalUri) {
      _triedFallbackPortal = true;
      _activePortalUri = CampusNetProbe.fallbackPortalUri;
      _statusMessage = '门户主入口加载异常，正在尝试备用入口…';
      notifyListeners();
      return;
    }
    _timeoutTimer?.cancel();
    _phase = CampusNetPhase.needsManualAction;
    _showWebView = true;
    _statusMessage = '认证门户加载失败（$errorCode），请确认已连入校园网 Wi-Fi 后重试或手动操作';
    notifyListeners();
  }

  /// 用户在展开的网页中手动完成后，点击「验证网络状态」触发终验与解绑。
  Future<void> verifyManualCompletion() async {
    final token = _sessionToken;
    await _verifyAfterSubmit(token, fromManual: true);
  }

  /// 取消进行中的认证并确保立即解除进程 Wi-Fi 绑定。
  Future<void> cancel() async {
    _sessionToken++;
    _timeoutTimer?.cancel();
    await _releaseBinding();
    _activePortalUri = null;
    if (_phase.isBusy || _phase == CampusNetPhase.needsManualAction) {
      _phase = CampusNetPhase.idle;
      _statusMessage = '已取消校园网认证';
    }
    notifyListeners();
  }

  void _startTimeoutGuard(int token) {
    _timeoutTimer?.cancel();
    _timeoutTimer = Timer(const Duration(seconds: 35), () {
      if (token != _sessionToken || !_phase.isBusy) return;
      _log.warning(
        'connect.timeout',
        fields: {
          'stage': 'campus_net.timeout',
          'outcome': 'timeout',
          'reason_code': 'campus_net_auth_timeout',
          'details': {
            'portal_host': ?_activePortalUri?.host,
            'portal_path': ?_activePortalUri?.path,
          },
        },
      );
      _phase = CampusNetPhase.needsManualAction;
      _showWebView = true;
      _statusMessage = '自动认证耗时较长，已展开门户网页，可查看状态或手动完成';
      notifyListeners();
    });
  }

  Future<void> _verifyAfterSubmit(int token, {bool fromManual = false}) async {
    if (token != _sessionToken) return;
    _phase = CampusNetPhase.verifying;
    _statusMessage = '正在核验外网连通性…';
    notifyListeners();

    for (var i = 0; i < 3; i++) {
      final res = await _probe();
      if (token != _sessionToken) return;
      if (res.isOnline) {
        await _completeOnline(
          token,
          message: '校园网认证成功（${_config.effectiveOperatorLabel}）',
        );
        return;
      }
      if (i < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 900));
      }
    }
    if (token != _sessionToken) return;
    _timeoutTimer?.cancel();
    _phase = CampusNetPhase.needsManualAction;
    _showWebView = true;
    _statusMessage = fromManual
        ? '尚未检测到外网放行，请确认门户页面提示后再点击核验'
        : '门户已提交但外网尚未放行，请查看下方网页确认是否需要补充操作';
    notifyListeners();
  }

  Future<void> _completeOnline(int token, {required String message}) async {
    if (token != _sessionToken) return;
    _timeoutTimer?.cancel();
    await _releaseBinding();
    if (token != _sessionToken) return;
    _activePortalUri = null;
    _showWebView = false;
    _phase = CampusNetPhase.online;
    _statusMessage = message;
    _config = _config.copyWith(
      lastConnectedAt: _now(),
      lastResultMessage: message,
    );
    await _saveConfig(_config);
    // 认证成功后刷新全局网络探测，使课表/成绩/电费立即切回校内直连。
    unawaited(_notifyNetworkChanged());
    notifyListeners();
  }

  Future<void> _releaseBinding() async {
    if (!_networkBound) return;
    _networkBound = false;
    await _unbindNetwork();
  }

  @override
  void dispose() {
    _timeoutTimer?.cancel();
    unawaited(_releaseBinding());
    super.dispose();
  }
}
