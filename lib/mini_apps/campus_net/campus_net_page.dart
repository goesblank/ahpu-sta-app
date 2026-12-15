import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/app_snack_bar.dart';
import '../../core/colors.dart';
import '../../core/time_format.dart';
import 'campus_net_controller.dart';
import 'campus_net_models.dart';
import 'campus_net_script.dart';

/// 安徽工程大学「一键连接校园网」页面。
///
/// 结合 Android 原生 Wi-Fi 路由临时绑定、204 连通性探测与可控内嵌 SAM+ 自动认证引擎，
/// 支持一键上线、强制下线续期以及验证码/异常时自动展开网页交由用户接管。
class CampusNetPage extends StatefulWidget {
  const CampusNetPage({super.key, this.controller});

  final CampusNetController? controller;

  @override
  State<CampusNetPage> createState() => _CampusNetPageState();
}

class _CampusNetPageState extends State<CampusNetPage> {
  late final CampusNetController _controller =
      widget.controller ?? CampusNetController.instance;

  final _userController = TextEditingController();
  final _passController = TextEditingController();
  final _customOpController = TextEditingController();

  CampusNetOperator _selectedOperator = CampusNetOperator.telecom;
  bool _obscurePassword = true;
  bool _syncedFromStore = false;

  WebViewController? _webController;
  Uri? _loadedUri;
  int _loadedSessionId = -1;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onControllerChanged);
    unawaited(_boot());
  }

  Future<void> _boot() async {
    await _controller.ensureStarted();
    if (!mounted) return;
    _syncFieldsFromConfig();
  }

  void _syncFieldsFromConfig() {
    if (_syncedFromStore) return;
    _syncedFromStore = true;
    final cfg = _controller.config;
    _userController.text = cfg.username;
    _passController.text = cfg.password;
    _customOpController.text = cfg.customOperatorKeyword;
    setState(() => _selectedOperator = cfg.operator);
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final target = _controller.activePortalUri;
    final sessionId = _controller.portalSessionId;
    if (target != null &&
        (target != _loadedUri || sessionId != _loadedSessionId)) {
      _loadedUri = target;
      _loadedSessionId = sessionId;
      unawaited(_loadPortalUri(target));
    } else if (target == null) {
      _loadedUri = null;
      _loadedSessionId = -1;
    }
  }

  WebViewController _ensureWebView() {
    final existing = _webController;
    if (existing != null) return existing;
    late final WebViewController created;
    created = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        CampusNetScript.jsChannelName,
        onMessageReceived: (message) {
          unawaited(_controller.handleScriptMessage(message.message));
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (_controller.phase == CampusNetPhase.authenticating) {
              unawaited(
                created
                    .runJavaScript(_controller.buildInjectionScript())
                    .catchError((_) {}),
              );
            }
          },
          onUrlChange: (_) {
            if (_controller.phase == CampusNetPhase.authenticating) {
              unawaited(
                created
                    .runJavaScript(_controller.buildInjectionScript())
                    .catchError((_) {}),
              );
            }
          },
          onWebResourceError: (err) {
            _controller.handleWebError(
              errorCode: err.errorCode,
              description: err.description,
              isMainFrame: err.isForMainFrame ?? true,
              failedUri: err.url == null ? null : Uri.tryParse(err.url!),
            );
          },
          onHttpError: (err) {
            final status = err.response?.statusCode ?? 0;
            final uri = err.request?.uri;
            final isFavicon = uri?.path.toLowerCase().endsWith('/favicon.ico') ?? false;
            if (status >= 400 && !isFavicon) {
              _controller.handleWebError(
                errorCode: status,
                description: 'HTTP $status',
                isMainFrame: false,
                failedUri: uri,
              );
            }
          },
        ),
      );
    _webController = created;
    if (mounted) {
      setState(() {});
    }
    return created;
  }

  Future<void> _loadPortalUri(Uri uri) async {
    final web = _ensureWebView();
    try {
      await web.loadRequest(uri);
    } catch (_) {
      // 网络暂未就绪时交由控制器超时保护处理。
    }
  }

  Future<void> _saveFormToController() => _controller.updateConfig(
    username: _userController.text,
    password: _passController.text,
    operator: _selectedOperator,
    customOperatorKeyword: _customOpController.text,
  );

  Future<void> _startConnect({required bool forceRelogin}) async {
    FocusScope.of(context).unfocus();
    await _saveFormToController();
    await _controller.connect(forceRelogin: forceRelogin);
  }

  Future<void> _importPortalId() async {
    final id = await _controller.importPortalStudentId();
    if (!mounted) return;
    if (id == null || id.isEmpty) {
      _toast('尚未绑定统一门户，请先手动输入学号', tone: AppSnackBarTone.info);
      return;
    }
    _userController.text = id;
    _toast('已填入统一门户学号', tone: AppSnackBarTone.success);
  }

  void _toast(String text, {AppSnackBarTone tone = AppSnackBarTone.info}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(AppSnackBar(tone: tone, content: Text(text)));
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    if (_controller.isBusy ||
        _controller.phase == CampusNetPhase.needsManualAction) {
      unawaited(_controller.cancel());
    }
    _userController.dispose();
    _passController.dispose();
    _customOpController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final c = _controller;
        final statusColor = switch (c.phase) {
          CampusNetPhase.online => palette.success,
          CampusNetPhase.failed => palette.danger,
          CampusNetPhase.needsManualAction => palette.warning,
          _ => palette.accent,
        };
        final statusIcon = switch (c.phase) {
          CampusNetPhase.online => Icons.wifi_rounded,
          CampusNetPhase.failed => Icons.wifi_off_rounded,
          CampusNetPhase.needsManualAction => Icons.touch_app_outlined,
          _ => Icons.router_outlined,
        };

        return Scaffold(
          backgroundColor: palette.pageBg,
          appBar: AppBar(
            title: const Text('校园网'),
            actions: [
              IconButton(
                tooltip: '刷新 Wi-Fi 状态',
                onPressed: c.isBusy
                    ? null
                    : () => unawaited(c.refreshWifiStatus()),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              _Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: c.isBusy
                                ? Padding(
                                    padding: const EdgeInsets.all(11),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: statusColor,
                                    ),
                                  )
                                : Icon(statusIcon, color: statusColor, size: 24),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  c.phase.label,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: palette.titleText,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  c.statusMessage,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: palette.labelText,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (c.config.lastConnectedAt case final at?) ...[
                        const SizedBox(height: 10),
                        Text(
                          '最近连接：${formatFullTime(at)}（${c.config.effectiveOperatorLabel}）',
                          style: TextStyle(fontSize: 11, color: palette.hint),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              key: const Key('campus_net_connect_btn'),
                              onPressed: c.isBusy
                                  ? null
                                  : () => unawaited(
                                      _startConnect(forceRelogin: false),
                                    ),
                              icon: const Icon(Icons.bolt_rounded, size: 18),
                              label: const Text('一键连接'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton(
                            key: const Key('campus_net_relogin_btn'),
                            onPressed: c.isBusy
                                ? () => unawaited(c.cancel())
                                : () => unawaited(
                                    _startConnect(forceRelogin: true),
                                  ),
                            child: Text(c.isBusy ? '取消' : '下线续期'),
                          ),
                        ],
                      ),
                      if (c.activePortalUri != null) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            TextButton.icon(
                              key: const Key('campus_net_toggle_web_btn'),
                              onPressed: () =>
                                  c.setWebViewVisible(!c.showWebView),
                              icon: Icon(
                                c.showWebView
                                    ? Icons.visibility_off_outlined
                                    : Icons.open_in_browser_outlined,
                                size: 16,
                              ),
                              label: Text(
                                c.showWebView ? '收起认证网页' : '查看认证网页',
                              ),
                            ),
                            const Spacer(),
                            if (c.phase == CampusNetPhase.needsManualAction)
                              FilledButton.tonal(
                                key: const Key('campus_net_verify_manual_btn'),
                                onPressed: () =>
                                    unawaited(c.verifyManualCompletion()),
                                child: const Text('已完成，核验联网'),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (c.activePortalUri != null && _webController != null) ...[
                const SizedBox(height: 12),
                // 折叠态保留真实视口宽度/高度并裁剪到 1px，避免 Android WebView 暂停布局导致 DOM 坐标为 0。
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    height: c.showWebView ? 440 : 1,
                    child: IgnorePointer(
                      ignoring: !c.showWebView,
                      child: Opacity(
                        opacity: c.showWebView ? 1 : 0.01,
                        child: OverflowBox(
                          minHeight: 440,
                          maxHeight: 440,
                          alignment: Alignment.topCenter,
                          child: WebViewWidget(controller: _webController!),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              _Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '校园网账号设置',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: palette.titleText,
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            key: const Key('campus_net_import_id_btn'),
                            onPressed: c.isBusy ? null : _importPortalId,
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text('填入统一门户学号'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: const Key('campus_net_username_field'),
                        controller: _userController,
                        enabled: !c.isBusy,
                        keyboardType: TextInputType.text,
                        decoration: InputDecoration(
                          labelText: '学号 / 校园网账号',
                          hintText: '输入校园网认证账号',
                          prefixIcon: const Icon(Icons.badge_outlined, size: 20),
                          filled: true,
                          fillColor: palette.pageBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: const Key('campus_net_password_field'),
                        controller: _passController,
                        enabled: !c.isBusy,
                        obscureText: _obscurePassword,
                        decoration: InputDecoration(
                          labelText: '校园网密码',
                          hintText: '仅加密保存在本机安全存储中',
                          prefixIcon: const Icon(Icons.lock_outline, size: 20),
                          suffixIcon: IconButton(
                            tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 20,
                            ),
                          ),
                          filled: true,
                          fillColor: palette.pageBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '运营商 / 服务商',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: palette.labelText,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final op in CampusNetOperator.values)
                            ChoiceChip(
                              key: Key('campus_net_op_${op.name}'),
                              label: Text(op.label),
                              selected: _selectedOperator == op,
                              onSelected: c.isBusy
                                  ? null
                                  : (_) => setState(
                                      () => _selectedOperator = op,
                                    ),
                            ),
                        ],
                      ),
                      if (_selectedOperator == CampusNetOperator.custom) ...[
                        const SizedBox(height: 10),
                        TextField(
                          key: const Key('campus_net_custom_op_field'),
                          controller: _customOpController,
                          enabled: !c.isBusy,
                          decoration: InputDecoration(
                            labelText: '自定义运营商关键词',
                            hintText: '填写认证页面上显示的服务名称关键词',
                            filled: true,
                            fillColor: palette.pageBg,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '密码使用系统 Keystore/Keychain 加密保存，不上传任何服务器。',
                              style: TextStyle(
                                fontSize: 11,
                                color: palette.hint,
                                height: 1.4,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: c.isBusy
                                ? null
                                : () async {
                                    await _saveFormToController();
                                    if (mounted) {
                                      _toast(
                                        '校园网配置已保存',
                                        tone: AppSnackBarTone.success,
                                      );
                                    }
                                  },
                            child: const Text('保存配置'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '使用说明',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.titleText,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '• 同时开启 4G/5G 移动数据时也能正常使用：认证期间会自动把本应用路由临时绑定到当前校园网 Wi-Fi，完成后自动恢复。\n'
                        '• 若电信等运营商接近到期（约 47 小时），可点「下线续期」先注销再重连。\n'
                        '• 认证成功后会自动刷新校内网络状态，课表、成绩与电费将立即切回校内直连。\n'
                        '• 若门户弹出图形验证码，页面会自动展开认证网页供手动输入。',
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.labelText,
                          height: 1.55,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppPalette.of(context).surface,
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
