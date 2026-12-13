import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/auth/webview_cookie_bridge.dart';
import '../../core/colors.dart';
import '../../core/config/campus_config.dart';
import 'electricity_api.dart';
import 'electricity_store.dart';

/// 安工程校园一卡通服务大厅授权页：引导用户登录 `tysf:8053` 并进入电控查询，
/// 完成后将 `:8063` 代理所需的 `JSESSIONID` 同步到本机门户 Cookie 仓库。
class ElectricityAuthPage extends StatefulWidget {
  const ElectricityAuthPage({super.key});

  @override
  State<ElectricityAuthPage> createState() => _ElectricityAuthPageState();
}

class _ElectricityAuthPageState extends State<ElectricityAuthPage> {
  late final WebViewController _controller;
  int _progress = 0;
  bool _syncing = false;
  bool _finished = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageFinished: (url) => _maybeAutoSync(url),
        ),
      )
      ..loadRequest(ElectricityApi.ahpuCardPortalUri);
  }

  void _maybeAutoSync(String url) {
    if (_finished || _syncing) return;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (uri.host.toLowerCase() == CampusHosts.tysf.toLowerCase() &&
        uri.port == 8063 &&
        uri.path.toLowerCase().contains('checkele')) {
      unawaited(_syncSession(manual: false));
    }
  }

  Future<void> _captureCardAccount() async {
    try {
      final raw = await _controller.runJavaScriptReturningResult('''
        (function() {
          var el = document.querySelector('input[name="account"], #account');
          if (el && el.value) return String(el.value);
          var text = document.body ? document.body.innerText : '';
          var m = text.match(/(?:账号|卡号)[：:\\s]*(\\d{4,12})/);
          return m ? m[1] : '';
        })();
      ''');
      final decoded = raw is String && raw.startsWith('"')
          ? jsonDecode(raw)
          : raw;
      if (decoded is String && decoded.trim().isNotEmpty) {
        await ElectricityStore.saveCardAccount(decoded.trim());
      }
    } catch (_) {
      // 无法提取卡号时保持默认空串，不影响 Tsm.html 查询。
    }
  }

  Future<void> _syncSession({required bool manual}) async {
    if (_finished || _syncing) return;
    setState(() {
      _syncing = true;
      _error = null;
    });
    try {
      await _captureCardAccount();
      final count = await WebViewCookieBridge.syncUrlsToPortalStore([
        ElectricityApi.ahpuTsmApi.toString(),
        'http://${CampusHosts.tysf}:8063/web/',
        ElectricityApi.ahpuCardPortalUri.toString(),
      ]);
      if (!mounted) return;
      if (count == 0) {
        if (manual) {
          setState(() {
            _error = '尚未检测到一卡通会话，请先登录并进入「电控缴费/电费查询」页面';
          });
        }
        return;
      }
      _finished = true;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted && manual) {
        setState(() => _error = '同步会话失败，请重试');
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(
        title: const Text('一卡通电控授权'),
        actions: [
          TextButton(
            onPressed: _syncing ? null : () => _syncSession(manual: true),
            child: const Text('完成授权'),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: _progress < 100
              ? LinearProgressIndicator(
                  minHeight: 2,
                  value: _progress / 100,
                  color: scheme.primary,
                  backgroundColor: palette.rowDivider,
                )
              : const SizedBox(height: 2),
        ),
      ),
      body: Column(
        children: [
          Material(
            color: _error == null
                ? scheme.primaryContainer
                : scheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    _error == null ? Icons.info_outline : Icons.error_outline,
                    size: 18,
                    color: _error == null
                        ? scheme.onPrimaryContainer
                        : scheme.onErrorContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error ??
                          '请登录校园一卡通服务大厅并打开「电控缴费 / 电费查询」页面，随后点击右上角「完成授权」。',
                      style: const TextStyle(fontSize: 12, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(child: WebViewWidget(controller: _controller)),
        ],
      ),
    );
  }
}
