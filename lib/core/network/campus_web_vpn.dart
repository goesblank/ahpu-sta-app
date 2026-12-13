import 'dart:async';

import 'package:flutter/foundation.dart';

import '../auth/portal_exceptions.dart';
import 'vpn_gateway.dart';
import 'web_proxy_bridge.dart';

/// 决定应用内 WebView 的校内访问方式（安工程纯 Dart WebVPN 版本）。
///
/// 相比原南信大依赖 Android 进程级 SOCKS5 ProxyController 的实现，
/// 安工程版通过 [CampusWebVpnLease.resolveUrl] 直接改写 WebVPN URL，
/// 无需系统 WebView 代理权限，天然支持全版本 Android 与 iOS。
class CampusWebVpn {
  CampusWebVpn({
    required VpnSessionSource tunnel,
    WebProxyBridge bridge = const WebProxyBridge(),
  }) : _tunnel = tunnel;

  static final instance = CampusWebVpn(tunnel: VpnGateway.instance);

  final VpnSessionSource _tunnel;
  final _stack = <CampusWebVpnLease>[];

  @visibleForTesting
  int? get appliedPort => null;

  CampusWebVpnLease register({
    required bool useCampusVpn,
    void Function(PortalException error)? onLost,
  }) {
    final lease = CampusWebVpnLease._(this, useCampusVpn, onLost);
    _stack.add(lease);
    return lease;
  }

  @visibleForTesting
  Future<void> dispose() async {
    _stack.clear();
  }

  Future<void> _prepare(CampusWebVpnLease lease) async {
    if (lease._released) return;
    if (lease.useCampusVpn) {
      await _tunnel.ensureReady();
    }
    lease._prepared = true;
  }

  Future<String> _resolveUrl(CampusWebVpnLease lease, String url) async {
    if (!lease.useCampusVpn) return url;
    final parsed = Uri.tryParse(url);
    if (parsed == null) return url;
    final tunnel = _tunnel;
    if (tunnel is VpnGateway) {
      return (await tunnel.resolveUri(parsed)).toString();
    }
    return url;
  }

  Future<void> _release(CampusWebVpnLease lease) async {
    if (lease._released) return;
    lease._released = true;
    _stack.remove(lease);
  }
}

/// 一个 WebView 页面在 [CampusWebVpn] 中的生命周期登记。
class CampusWebVpnLease {
  CampusWebVpnLease._(this._owner, this.useCampusVpn, this._onLost);

  final CampusWebVpn _owner;
  final bool useCampusVpn;
  // 保留回调字段以兼容旧调用方签名。
  // ignore: unused_field
  final void Function(PortalException error)? _onLost;
  bool _prepared = false;
  bool _released = false;

  bool get prepared => _prepared;

  Future<void> prepare() => _owner._prepare(this);

  /// 将目标 URL 转换为当前网络环境可直接加载的地址（校内直连 / 校外 WebVPN）。
  Future<String> resolveUrl(String url) => _owner._resolveUrl(this, url);

  Future<void> release() => _owner._release(this);
}
