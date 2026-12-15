import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/logging/app_log.dart';
import 'campus_net_models.dart';

/// 校园网 Android 原生 Wi-Fi 绑定桥接（通道 `ahpu/campus_wifi`）。
///
/// 非 Android 平台或无原生实现的测试环境下优雅降级，避免抛出未捕获平台异常。
class CampusWifiBridge {
  CampusWifiBridge._();
  static final _log = AppLog.logger('campus_net.wifi_bridge');
  static const MethodChannel _channel = MethodChannel('ahpu/campus_wifi');

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// 查询当前 Wi-Fi 连接、Captive Portal 标记与进程绑定状态。
  static Future<CampusWifiStatus> getWifiStatus() async {
    if (!_isAndroid) {
      return const CampusWifiStatus(connected: true, validated: false);
    }
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getWifiStatus',
      );
      if (raw == null) return const CampusWifiStatus(connected: false);
      return CampusWifiStatus.fromMap(raw);
    } catch (error, stackTrace) {
      _log.warning('wifi.status_failed', error: error, stackTrace: stackTrace);
      return const CampusWifiStatus(connected: false);
    }
  }

  /// 将当前 App 进程的 Socket/WebView 路由临时绑定到活跃 Wi-Fi 网卡。
  static Future<CampusWifiStatus> bindToWifi() async {
    if (!_isAndroid) {
      return const CampusWifiStatus(connected: true, bound: true);
    }
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'bindToWifi',
      );
      if (raw == null) return const CampusWifiStatus(connected: false);
      return CampusWifiStatus.fromMap(raw);
    } catch (error, stackTrace) {
      _log.warning('wifi.bind_failed', error: error, stackTrace: stackTrace);
      return const CampusWifiStatus(connected: false);
    }
  }

  /// 解除进程网络绑定，恢复系统默认网络路由。
  static Future<void> unbindNetwork() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('unbindNetwork');
    } catch (error, stackTrace) {
      _log.warning('wifi.unbind_failed', error: error, stackTrace: stackTrace);
    }
  }
}
