import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../config/campus_config.dart';
import '../logging/app_log.dart';
import 'vpn_http_adapter.dart' show CampusNetworkState;

/// 校园网络访问模式：支持自动探测、强制校内直连、强制校外 WebVPN。
enum CampusNetworkMode {
  /// 自动探测校园网可达性：在校直连，校外走 WebVPN。
  auto,

  /// 始终直连校园内网（不经过 WebVPN）。
  directOnly,

  /// 始终通过 WebVPN 网关访问校内服务。
  webVpnOnly,
}

/// 校园网环境探测器：单飞探测、短 TTL 缓存，并在网络切换时立即失效。
class CampusNetDetector {
  CampusNetDetector({
    Future<bool> Function()? probe,
    this.cacheTtl = const Duration(seconds: 60),
  }) : _probe = probe ?? _defaultProbe;

  static final instance = CampusNetDetector();
  static final _log = AppLog.logger('core.network.detector');

  /// 用户可在设置页切换访问模式。
  final mode = ValueNotifier<CampusNetworkMode>(CampusNetworkMode.auto);

  final Future<bool> Function() _probe;
  final Duration cacheTtl;

  CampusNetworkState? _cached;
  DateTime? _cachedAt;
  Future<CampusNetworkState>? _inflight;
  int _epoch = 0;

  /// 返回当前校园网状态。
  Future<CampusNetworkState> detect({bool forceRefresh = false}) {
    switch (mode.value) {
      case CampusNetworkMode.directOnly:
        return Future.value(CampusNetworkState.onCampus);
      case CampusNetworkMode.webVpnOnly:
        return Future.value(CampusNetworkState.offCampus);
      case CampusNetworkMode.auto:
        break;
    }
    final cached = _cached;
    final at = _cachedAt;
    if (!forceRefresh &&
        cached != null &&
        at != null &&
        DateTime.now().difference(at) < cacheTtl) {
      return Future.value(cached);
    }
    if (!forceRefresh && _inflight != null) {
      return _inflight!;
    }
    final epoch = ++_epoch;
    late final Future<CampusNetworkState> request;
    request = _runProbe(epoch).whenComplete(() {
      if (identical(_inflight, request)) _inflight = null;
    });
    return _inflight = request;
  }

  /// 当前是否应走 WebVPN（校外或用户强制开启时为 true）。
  Future<bool> shouldUseWebVpn({bool forceRefresh = false}) async =>
      await detect(forceRefresh: forceRefresh) != CampusNetworkState.onCampus;

  /// 网络切换或用户修改模式时清空探测缓存，并作废在途探测结果。
  void invalidate() {
    _epoch++;
    _cached = null;
    _cachedAt = null;
    _inflight = null;
  }

  Future<CampusNetworkState> _runProbe(int epoch) async {
    try {
      final reachable = await _probe();
      final state = reachable
          ? CampusNetworkState.onCampus
          : CampusNetworkState.offCampus;
      if (epoch == _epoch) {
        _cached = state;
        _cachedAt = DateTime.now();
      }
      _log.debug('probe.completed', fields: {'state': state.name});
      return state;
    } catch (error) {
      _log.debug('probe.failed', fields: {'error_kind': error.runtimeType.toString()});
      if (epoch == _epoch) {
        _cached = CampusNetworkState.offCampus;
        _cachedAt = DateTime.now();
      }
      return CampusNetworkState.offCampus;
    }
  }

  /// 默认探测策略：向校内教务主机发起 2 秒短超时 HTTP HEAD 探测，避免本机 TUN VPN
  /// 虚拟网卡假握手误判为校内直连，且不携带任何用户凭据。
  static Future<bool> _defaultProbe() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 2);
    try {
      final req = await client
          .head(CampusHosts.jwxt, 80, '/ahpu/login.action')
          .timeout(const Duration(seconds: 2));
      req.followRedirects = false;
      final res = await req.close().timeout(const Duration(seconds: 2));
      await res.drain<void>().timeout(const Duration(milliseconds: 500));
      return res.statusCode >= 200 && res.statusCode < 500;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }
}
