import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/app_snack_bar.dart';
import '../../../core/colors.dart';
import 'app_icon_controller.dart';
import 'app_icon_models.dart';

/// 应用图标设置页：仅提供可直接替换原桌面图标的内置图标切换。
class AppIconPage extends StatefulWidget {
  const AppIconPage({super.key, this.controller});

  /// 可注入的控制器；为空时由页面自建并在退出时释放。
  final AppIconController? controller;

  @override
  State<AppIconPage> createState() => _AppIconPageState();
}

class _AppIconPageState extends State<AppIconPage> with WidgetsBindingObserver {
  late final AppIconController _controller =
      widget.controller ?? AppIconController();
  late final bool _ownsController = widget.controller == null;
  // 提示和重试随图标页一起退出，避免在设置页继续触发旧页面的写入。
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_controller.ensureStarted());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_controller.refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  Future<void> _selectBuiltin(String id) async {
    final ok = await _controller.setBuiltin(id);
    if (!mounted) return;
    if (!ok) {
      _showErrorWithRetry(_controller.errorMessage, () => _selectBuiltin(id));
      return;
    }
    final label = appIconChoices.firstWhere((item) => item.id == id).label;
    _showMessage('已切换为「$label」图标', tone: AppSnackBarTone.success);
  }

  void _showErrorWithRetry(String? message, Future<void> Function() retry) {
    final text = message ?? '操作失败，请稍后重试';
    _messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        AppSnackBar(
          tone: AppSnackBarTone.error,
          content: Text(text),
          action: SnackBarAction(
            label: '重试',
            onPressed: () {
              if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
              unawaited(retry());
            },
          ),
        ),
      );
  }

  void _showMessage(
    String message, {
    AppSnackBarTone tone = AppSnackBarTone.info,
  }) {
    _messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        AppSnackBar(
          tone: tone,
          content: Text(message),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return ScaffoldMessenger(
      key: _messengerKey,
      child: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          final palette = AppPalette.of(context);
          final state = _controller.state;
          return PopScope<Object?>(
            canPop: !_controller.busy,
            child: Scaffold(
              appBar: AppBar(title: const Text('应用图标')),
              body: ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  if (_controller.busy)
                    LinearProgressIndicator(
                      key: const Key('app_icon_busy'),
                      minHeight: 2,
                      color: palette.accent,
                      backgroundColor: palette.rowDivider,
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
                    child: Semantics(
                      header: true,
                      child: Text(
                        '内置图标',
                        style: TextStyle(
                          color: palette.labelText,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    _controller.unsupported
                        ? '当前系统暂不支持切换应用图标。'
                        : '选择后会直接替换桌面应用图标（不会新建快捷方式）；桌面布局可能随之微调。',
                    style: TextStyle(
                      color: palette.labelText,
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _BuiltinGrid(
                    state: state,
                    busy: _controller.busy,
                    onSelected: _selectBuiltin,
                  ),
                  if (_controller.error && _controller.errorMessage != null)
                    _InlineError(
                      message: _controller.errorMessage!,
                      onRetry: () => unawaited(_controller.refresh()),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BuiltinGrid extends StatelessWidget {
  const _BuiltinGrid({
    required this.state,
    required this.busy,
    required this.onSelected,
  });

  final AppIconState state;
  final bool busy;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    const gap = 8.0;
    const minCardWidth = 76.0;
    const maxCardWidth = 116.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxColumns = constraints.maxWidth.isFinite
            ? math.max(
                1,
                ((constraints.maxWidth + gap) / (minCardWidth + gap)).floor(),
              )
            : appIconChoices.length;
        final columns = math.min(appIconChoices.length, maxColumns);
        final rows = <List<AppIconChoice>>[];
        for (var i = 0; i < appIconChoices.length; i += columns) {
          rows.add(
            appIconChoices.sublist(
              i,
              math.min(i + columns, appIconChoices.length),
            ),
          );
        }
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: maxCardWidth * columns + gap * (columns - 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (rowIndex, row) in rows.indexed) ...[
                  if (rowIndex > 0) const SizedBox(height: gap),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < columns; i++) ...[
                          if (i > 0) const SizedBox(width: gap),
                          if (i < row.length)
                            Expanded(
                              child: _BuiltinCard(
                                key: Key('app_icon_choice_${row[i].id}'),
                                choice: row[i],
                                selected: state.builtinId == row[i].id,
                                enabled: state.supported && !busy,
                                onTap: () => onSelected(row[i].id),
                              ),
                            )
                          else
                            const Expanded(child: SizedBox.shrink()),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BuiltinCard extends StatelessWidget {
  const _BuiltinCard({
    super.key,
    required this.choice,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final AppIconChoice choice;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final border = selected ? palette.accent : palette.divider;
    const iconSize = 56.0;
    const cardRadius = BorderRadius.all(Radius.circular(8));
    final iconCacheSize = math.max(
      1,
      (iconSize * MediaQuery.devicePixelRatioOf(context)).round(),
    );
    return Semantics(
      selected: selected,
      button: true,
      enabled: enabled,
      label: '${choice.label}图标',
      child: Material(
        color: palette.surface,
        borderRadius: cardRadius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: Container(
            padding: const EdgeInsets.all(8),
            foregroundDecoration: BoxDecoration(
              border: Border.all(color: border, width: selected ? 2 : 1),
              borderRadius: cardRadius,
            ),
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: iconSize),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.asset(
                            choice.assetPath,
                            cacheWidth: iconCacheSize,
                            cacheHeight: iconCacheSize,
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.medium,
                            errorBuilder: (_, _, _) => ColoredBox(
                              color: palette.pageBg,
                              child: Icon(
                                Icons.apps_rounded,
                                color: palette.hint,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (selected)
                      Positioned(
                        right: -4,
                        top: -4,
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: palette.accent,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: palette.surface,
                              width: 2,
                            ),
                          ),
                          child: Icon(
                            Icons.check,
                            size: 14,
                            color: palette.surface,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  choice.label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: enabled ? palette.titleText : palette.hint,
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        decoration: BoxDecoration(
          color: palette.danger.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline, size: 18, color: palette.danger),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: palette.titleText,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
            TextButton(onPressed: onRetry, child: const Text('刷新状态')),
          ],
        ),
      ),
    );
  }
}
