import 'dart:async';
import 'dart:io';

import 'campus_net_detector.dart';
import 'vpn_http_adapter.dart';
import 'webvpn_url_codec.dart';

/// 一次已就绪的校园访问通道会话（WebVPN 模式下无本机代理端口，proxyPort 固定为 0）。
class VpnSession {
  const VpnSession({
    required this.engineId,
    required this.proxyPort,
    required this.establishedAt,
    required this.generation,
    this.usesWebVpn = true,
  });

  final int engineId;
  final int proxyPort;
  final DateTime establishedAt;
  final int generation;
  final bool usesWebVpn;
}

/// 通道可用性变化事件。
class VpnSessionChange {
  const VpnSessionChange.ready(VpnSession this.session)
    : reason = 'ready',
      recoverable = true;

  const VpnSessionChange.lost(this.reason, {required this.recoverable})
    : session = null;

  final VpnSession? session;
  final String reason;
  final bool recoverable;
}

/// WebView 与校园传输层共享的通道接口。
abstract interface class VpnSessionSource {
  VpnSession? get readySession;
  bool get foreground;
  Stream<VpnSessionChange> get changes;
  Future<VpnSession> ensureReady({bool userInitiated = true});
}

/// 校园网络网关状态。
sealed class VpnState {
  const VpnState();
}

class VpnDisconnected extends VpnState {
  const VpnDisconnected();
}

class VpnConnecting extends VpnState {
  const VpnConnecting(this.pending, this.epoch);
  final Future<VpnSession> pending;
  final int epoch;
}

class VpnReady extends VpnState {
  const VpnReady(this.session);
  final VpnSession session;
}

class VpnDraining extends VpnState {
  const VpnDraining(this.session);
  final VpnSession session;
}

/// 安徽工程大学纯 Dart 校园网关（校内直连 ↔ 校外 WebVPN 双模调度器）。
///
/// 替代原南信大 Rust Enlink SSL VPN：无需本机 SOCKS5/CONNECT 隧道或动态库，
/// 统一由 [CampusNetDetector] 判断网络位置，并由 [WebVpnUrlCodec] 透明完成 URL 改写。
class VpnGateway implements VpnRecoverableConnector, VpnSessionSource {
  VpnGateway({
    CampusNetDetector? detector,
    WebVpnUrlCodec? codec,
  }) : _detector = detector ?? CampusNetDetector.instance,
       _codec = codec ?? WebVpnUrlCodec.instance;

  static final instance = VpnGateway();

  /// 全局校园网探测入口，默认接入 [CampusNetDetector.instance.detect]。
  static CampusNetworkDetector? campusNetworkDetector =
      CampusNetDetector.instance.detect;

  final CampusNetDetector _detector;
  final WebVpnUrlCodec _codec;

  final _changes = StreamController<VpnSessionChange>.broadcast();
  VpnState _state = const VpnDisconnected();
  bool _foreground = true;
  int _generation = 0;

  VpnState get state => _state;

  @override
  VpnSession? get readySession => switch (_state) {
    VpnReady(:final session) => session,
    _ => null,
  };

  @override
  bool get foreground => _foreground;

  @override
  Stream<VpnSessionChange> get changes => _changes.stream;

  @override
  int? get sessionId => switch (_state) {
    VpnReady(:final session) || VpnDraining(:final session) => session.engineId,
    _ => null,
  };

  /// 查询当前是否需要使用 WebVPN。
  Future<bool> shouldUseWebVpn({bool forceRefresh = false}) =>
      _detector.shouldUseWebVpn(forceRefresh: forceRefresh);

  /// 按当前网络环境解析最终访问 URL（校外走 WebVPN，校内直连）。
  Future<Uri> resolveUri(Uri origin, {bool forceWebVpn = false}) async {
    if (!_codec.shouldProxyHost(origin.host)) return origin;
    final useWebVpn = forceWebVpn || await _detector.shouldUseWebVpn();
    return useWebVpn ? _codec.rewriteUri(origin) : origin;
  }

  @override
  Future<VpnSession> prepare() => ensureReady();

  @override
  Future<VpnSession> ensureReady({bool userInitiated = true}) async {
    if (_state case VpnReady(:final session)) return session;
    final useWebVpn = await _detector.shouldUseWebVpn();
    final gen = ++_generation;
    final session = VpnSession(
      engineId: gen,
      proxyPort: 0,
      establishedAt: DateTime.now(),
      generation: gen,
      usesWebVpn: useWebVpn,
    );
    _state = VpnReady(session);
    if (!_changes.isClosed) _changes.add(VpnSessionChange.ready(session));
    return session;
  }

  @override
  Future<void> invalidate(
    int engineId, {
    String reason = 'transport_failed',
  }) async {
    if (sessionId != engineId) return;
    _detector.invalidate();
    _state = const VpnDisconnected();
    if (!_changes.isClosed) {
      _changes.add(VpnSessionChange.lost(reason, recoverable: true));
    }
  }

  /// 网络切换时清空校园网探测缓存，让下一次请求重新判断校内/校外。
  Future<void> networkChanged() async {
    _detector.invalidate();
    _state = const VpnDisconnected();
    if (!_changes.isClosed) {
      _changes.add(
        const VpnSessionChange.lost('network_changed', recoverable: true),
      );
    }
  }

  Future<void> setForeground(bool foreground) async {
    _foreground = foreground;
  }

  Future<void> checkHealth() async {
    _detector.invalidate();
    await _detector.detect(forceRefresh: true);
  }

  /// WebVPN 模式不走底层 TCP CONNECT 隧道；保留直连实现以满足接口契约。
  @override
  Future<ConnectionTask<Socket>> connect(Uri uri) =>
      Socket.startConnect(uri.host, uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 80));

  Future<void> disconnected() async {
    _detector.invalidate();
    _state = const VpnDisconnected();
    if (!_changes.isClosed) {
      _changes.add(
        const VpnSessionChange.lost('disconnected', recoverable: false),
      );
    }
  }

  Future<void> reset() async {
    _detector.invalidate();
    _state = const VpnDisconnected();
    if (!_changes.isClosed) {
      _changes.add(const VpnSessionChange.lost('reset', recoverable: false));
    }
  }

  Future<void> dispose() async {
    await reset();
    await _changes.close();
  }
}
