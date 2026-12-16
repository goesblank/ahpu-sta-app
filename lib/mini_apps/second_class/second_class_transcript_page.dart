import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/app_snack_bar.dart';
import '../../core/auth/portal_exceptions.dart';
import '../../core/colors.dart';
import '../../core/layout/adaptive_card_grid.dart';
import '../../core/pull_to_refresh.dart';
import '../../core/ui/app_bottom_sheet.dart';
import 'second_class_controller.dart';
import 'second_class_models.dart';

/// 第二课堂原生「二课成绩单」页面：
///
/// 展示五育基础/发展学时对照、80 基础学时进度、五级制成绩等级预测、
/// 官方完整版 PDF 下载分享与邮箱发送，以及自选成绩单（竞赛/任职最多 5 条排序）导出。
class SecondClassTranscriptPage extends StatefulWidget {
  const SecondClassTranscriptPage({super.key, this.controller});

  final SecondClassController? controller;

  @override
  State<SecondClassTranscriptPage> createState() =>
      _SecondClassTranscriptPageState();
}

class _SecondClassTranscriptPageState extends State<SecondClassTranscriptPage> {
  late final SecondClassController _controller =
      widget.controller ?? SecondClassController.instance;

  bool _exportingFull = false;
  bool _exportingOptional = false;
  String? _selectedTerm;

  Future<void> _recount() async {
    final err = await _controller.recountCredits();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        AppSnackBar(
          tone: err == null ? AppSnackBarTone.success : AppSnackBarTone.error,
          content: Text(err ?? '已触发服务端重算并刷新成绩单'),
        ),
      );
  }

  Future<void> _exportOfficialPdf({required bool optional}) async {
    if (optional ? _exportingOptional : _exportingFull) return;
    setState(() {
      if (optional) {
        _exportingOptional = true;
      } else {
        _exportingFull = true;
      }
    });
    try {
      final url = optional
          ? await _controller.requestOptionalTranscriptUrl()
          : await _controller.requestOfficialTranscriptUrl();
      if (url.isEmpty) {
        throw const PortalLoginError('服务端未返回成绩单下载地址，请先刷新重试');
      }
      final file = await _controller.downloadTranscriptPdf(
        url,
        fileName: optional
            ? 'ahpu-second-class-optional-transcript.pdf'
            : 'ahpu-second-class-transcript.pdf',
      );
      if (!mounted) return;
      setState(() {
        _exportingFull = false;
        _exportingOptional = false;
      });
      await _showExportReadySheet(
        title: optional ? '自选版成绩单已就绪' : '完整版成绩单已就绪',
        url: url,
        filePath: file.path,
      );
    } on PortalException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          AppSnackBar(tone: AppSnackBarTone.error, content: Text(e.message)),
        );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          AppSnackBar(
            tone: AppSnackBarTone.error,
            content: const Text('生成或下载成绩单 PDF 失败，请稍后重试'),
          ),
        );
    } finally {
      if (mounted) {
        setState(() {
          _exportingFull = false;
          _exportingOptional = false;
        });
      }
    }
  }

  Future<void> _showExportReadySheet({
    required String title,
    required String url,
    required String filePath,
  }) async {
    final palette = AppPalette.of(context);
    await showAppModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        top: false,
        child: Padding(
          key: const Key('second_class_transcript_export_sheet'),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: palette.titleText,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'PDF 已下载至本地缓存，可直接分享、保存到文件或使用 PDF 阅读器打开。',
                style: TextStyle(fontSize: 12, color: palette.hint),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                key: const Key('second_class_transcript_share_btn'),
                onPressed: () async {
                  Navigator.of(sheetCtx).pop();
                  await SharePlus.instance.share(
                    ShareParams(
                      files: [XFile(filePath, mimeType: 'application/pdf')],
                      subject: title,
                    ),
                  );
                },
                icon: const Icon(Icons.share_outlined, size: 18),
                label: const Text('分享 / 保存 / 打开 PDF'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('second_class_transcript_copy_url_btn'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: url));
                  if (!sheetCtx.mounted) return;
                  Navigator.of(sheetCtx).pop();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      AppSnackBar(
                        tone: AppSnackBarTone.success,
                        content: const Text('已复制官方成绩单下载链接'),
                      ),
                    );
                },
                icon: const Icon(Icons.link_rounded, size: 18),
                label: const Text('复制官方下载链接'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showSendEmailSheet() async {
    await showAppModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => _SendEmailSheet(
        initialEmail: _controller.profile?.email ?? '',
        onSend: (email) => _controller.requestOfficialTranscriptUrl(
          email: email,
        ),
        onFeedback: (tone, message) {
          if (!mounted) return;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(AppSnackBar(tone: tone, content: Text(message)));
        },
      ),
    );
  }

  Future<void> _openOptionalPicker({required bool isPosition}) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _OptionalTranscriptPickerPage(
          controller: _controller,
          isPosition: isPosition,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final c = _controller;
        final credits = c.credits;
        final profile = c.profile;
        final report = c.graduationReport;
        final breakdown =
            credits?.breakdownWith(profile) ??
            const <String, SecondClassCategoryBreakdown>{};
        final terms = credits?.terms ?? const <String>[];
        final activeTerm =
            _selectedTerm != null && terms.contains(_selectedTerm)
            ? _selectedTerm
            : null;
        final filteredItems = [
          for (final item in credits?.items ?? const <SecondClassCreditItem>[])
            if (activeTerm == null || item.term == activeTerm) item,
        ];
        final earnedBase = report?.earnedBaseHours ?? 0;
        final targetBase = report?.targetBaseHours ?? 80;
        final earnedDev = report?.earnedDevelopmentHours ?? 0;
        final totalHours = credits?.totalHours ?? 0;
        final gradeRating =
            report?.gradeRatingLabel ?? secondClassGradeRating(totalHours);

        return Scaffold(
          backgroundColor: palette.pageBg,
          appBar: AppBar(
            title: const Text('二课成绩单'),
            actions: [
              TextButton.icon(
                key: const Key('second_class_transcript_recount_btn'),
                onPressed: c.recounting ? null : _recount,
                icon: c.recounting
                    ? const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 1.8),
                      )
                    : const Icon(Icons.sync_rounded, size: 16),
                label: const Text('刷新成绩'),
              ),
            ],
          ),
          body: PullToRefresh(
            onRefresh: () => c.refresh(userInitiated: true),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                // 成绩单总览卡
                _Card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  profile?.name.isNotEmpty == true
                                      ? '${profile!.name} · 第二课堂成绩单'
                                      : '第二课堂成绩单',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: palette.titleText,
                                  ),
                                ),
                                if (profile != null &&
                                    (profile.college.isNotEmpty ||
                                        profile.className.isNotEmpty)) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    [profile.college, profile.className]
                                        .where((s) => s.isNotEmpty)
                                        .join(' · '),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: palette.hint,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Container(
                            key: const Key('second_class_transcript_grade_badge'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  (gradeRating == '不及格'
                                          ? palette.warning
                                          : palette.success)
                                      .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '预测：$gradeRating',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: gradeRating == '不及格'
                                    ? palette.warning
                                    : palette.success,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      AdaptiveCardGrid(
                        maxColumns: 3,
                        minItemWidth: MediaQuery.textScalerOf(context).scale(80),
                        children: [
                          _MetricTile(
                            value: formatSecondClassHours(totalHours),
                            label: '总学时',
                          ),
                          _MetricTile(
                            value: formatSecondClassHours(earnedBase),
                            label:
                                '基础学时/${formatSecondClassHours(targetBase)}',
                          ),
                          _MetricTile(
                            value: formatSecondClassHours(earnedDev),
                            label: '发展学时',
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '五级制参考（第 8 学期录入）：≥160 及格 · >160 中等 · ≥190 良好 · >220 优秀',
                        style: TextStyle(fontSize: 11, color: palette.hint),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // 官方 PDF 导出与自选成绩单卡
                _Card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '官方 PDF 成绩单导出',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: palette.titleText,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              key: const Key(
                                'second_class_transcript_download_btn',
                              ),
                              onPressed: _exportingFull
                                  ? null
                                  : () => _exportOfficialPdf(optional: false),
                              icon: _exportingFull
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.picture_as_pdf_outlined,
                                      size: 16,
                                    ),
                              label: const Text('下载完整版'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const Key(
                                'second_class_transcript_email_btn',
                              ),
                              onPressed: _showSendEmailSheet,
                              icon: const Icon(Icons.mail_outline, size: 16),
                              label: const Text('发至邮箱'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Divider(height: 1, color: palette.rowDivider),
                      const SizedBox(height: 10),
                      Text(
                        '自选版成绩单（自定义展示竞赛与任职，各最多 5 条）',
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.labelText,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            key: const Key(
                              'second_class_transcript_pick_award_btn',
                            ),
                            onPressed: () =>
                                _openOptionalPicker(isPosition: false),
                            icon: const Icon(
                              Icons.emoji_events_outlined,
                              size: 15,
                            ),
                            label: const Text('自选竞赛'),
                          ),
                          OutlinedButton.icon(
                            key: const Key(
                              'second_class_transcript_pick_role_btn',
                            ),
                            onPressed: () =>
                                _openOptionalPicker(isPosition: true),
                            icon: const Icon(Icons.badge_outlined, size: 15),
                            label: const Text('自选任职'),
                          ),
                          FilledButton.tonalIcon(
                            key: const Key(
                              'second_class_transcript_optional_pdf_btn',
                            ),
                            onPressed: _exportingOptional
                                ? null
                                : () => _exportOfficialPdf(optional: true),
                            icon: _exportingOptional
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.download_outlined, size: 15),
                            label: const Text('导出自选 PDF'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // 五育基础/发展学时明细对照表
                _Card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '五育学时构成（基础 + 发展）',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: palette.titleText,
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (final cat in kSecondClassCategories) ...[
                        _BreakdownRow(
                          category: cat,
                          breakdown:
                              breakdown[cat] ??
                              const SecondClassCategoryBreakdown(),
                          totalOverride: credits?.categoryHours[cat] ?? 0,
                          minRequired: c.graduationTarget.minHoursFor(cat),
                        ),
                        if (cat != kSecondClassCategories.last)
                          Divider(height: 14, color: palette.rowDivider),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // 学期成绩单记录
                _Card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '成绩单项目明细（${filteredItems.length}）',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: palette.titleText,
                            ),
                          ),
                          const Spacer(),
                          if (activeTerm != null)
                            GestureDetector(
                              onTap: () =>
                                  setState(() => _selectedTerm = null),
                              child: Text(
                                '全部学期',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.accent,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (terms.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 30,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              _TermChip(
                                label: '全部',
                                selected: activeTerm == null,
                                onTap: () =>
                                    setState(() => _selectedTerm = null),
                              ),
                              for (final term in terms) ...[
                                const SizedBox(width: 6),
                                _TermChip(
                                  label: term,
                                  selected: activeTerm == term,
                                  onTap: () =>
                                      setState(() => _selectedTerm = term),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      if (filteredItems.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: Text(
                              '暂无符合条件的成绩单明细',
                              style: TextStyle(
                                fontSize: 13,
                                color: palette.hint,
                              ),
                            ),
                          ),
                        )
                      else
                        for (final item in filteredItems) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.displayTitle,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                          color: palette.titleText,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        [
                                          if (item.category.isNotEmpty)
                                            '${item.category}育',
                                          if (item.sixSpecialModule.isNotEmpty)
                                            '「${item.sixSpecialModule}」',
                                          if (item.term.isNotEmpty) item.term,
                                          if (item.organizer.isNotEmpty)
                                            item.organizer,
                                        ].join(' · '),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: palette.hint,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      '+${formatSecondClassHours(item.hours)} 学时',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: palette.accent,
                                      ),
                                    ),
                                    if (item.developmentHours > 0)
                                      Text(
                                        '含发展 ${formatSecondClassHours(item.developmentHours)}',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: palette.hint,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Divider(height: 1, color: palette.rowDivider),
                        ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 自选成绩单竞赛/任职条目勾选与排序页（最多 5 条）。
class _OptionalTranscriptPickerPage extends StatefulWidget {
  const _OptionalTranscriptPickerPage({
    required this.controller,
    required this.isPosition,
  });

  final SecondClassController controller;
  final bool isPosition;

  @override
  State<_OptionalTranscriptPickerPage> createState() =>
      _OptionalTranscriptPickerPageState();
}

class _OptionalTranscriptPickerPageState
    extends State<_OptionalTranscriptPickerPage> {
  List<SecondClassTranscriptRecord> _records = const [];
  final List<String> _selectedIds = <String>[];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  String get _kindLabel => widget.isPosition ? '任职经历' : '竞赛获奖';
  String get _ownTag => widget.isPosition ? '任职' : '竞赛';
  String get _otherTag => widget.isPosition ? '竞赛' : '任职';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.controller.fetchOptionalTranscriptItems(
        isPosition: widget.isPosition,
      );
      if (!mounted) return;
      setState(() {
        _records = list;
        _selectedIds
          ..clear()
          ..addAll([
            for (final r in list)
              if (r.selectedType == _ownTag) r.id,
          ]);
      });
    } on PortalException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '加载自选成绩单列表失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toggle(String id) {
    if (_selectedIds.contains(id)) {
      setState(() => _selectedIds.remove(id));
      return;
    }
    if (_selectedIds.length >= 5) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          AppSnackBar(
            tone: AppSnackBarTone.error,
            content: Text('$_kindLabel最多选择 5 条'),
          ),
        );
      return;
    }
    setState(() => _selectedIds.add(id));
  }

  void _move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _selectedIds.length) return;
    setState(() {
      final moved = _selectedIds.removeAt(index);
      _selectedIds.insert(target, moved);
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.controller.saveOptionalTranscriptSelection(
        ids: _selectedIds,
        isPosition: widget.isPosition,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          AppSnackBar(
            tone: AppSnackBarTone.success,
            content: Text('已保存$_kindLabel展示顺序（${_selectedIds.length} 条）'),
          ),
        );
      Navigator.of(context).pop(true);
    } on PortalException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          AppSnackBar(tone: AppSnackBarTone.error, content: Text(e.message)),
        );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          AppSnackBar(
            tone: AppSnackBarTone.error,
            content: const Text('保存失败，请稍后重试'),
          ),
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final byId = {for (final r in _records) r.id: r};

    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(
        title: Text('选择成绩单$_kindLabel'),
        actions: [
          TextButton(
            key: const Key('second_class_optional_save_btn'),
            onPressed: _loading || _saving ? null : _save,
            child: Text(_saving ? '保存中...' : '保存'),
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
          if (_loading) ...[
            const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 12),
          ],
          if (_error != null)
            _Card(
              child: Text(
                _error!,
                style: TextStyle(fontSize: 13, color: palette.danger),
              ),
            )
          else ...[
            if (_selectedIds.isNotEmpty) ...[
              _Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '已选展示顺序（${_selectedIds.length} / 5）',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (var i = 0; i < _selectedIds.length; i++)
                      if (byId[_selectedIds[i]] case final rec?)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Text(
                                '${i + 1}. ',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: palette.accent,
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  rec.displayLabel,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: palette.titleText,
                                  ),
                                ),
                              ),
                              if (i > 0)
                                IconButton(
                                  tooltip: '上移',
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.arrow_upward,
                                    size: 16,
                                  ),
                                  onPressed: () => _move(i, -1),
                                ),
                              if (i < _selectedIds.length - 1)
                                IconButton(
                                  tooltip: '下移',
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.arrow_downward,
                                    size: 16,
                                  ),
                                  onPressed: () => _move(i, 1),
                                ),
                            ],
                          ),
                        ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            _Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '全部可选记录（${_records.length}）',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (!_loading && _records.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(
                          '暂无可选的$_kindLabel记录',
                          style: TextStyle(fontSize: 13, color: palette.hint),
                        ),
                      ),
                    )
                  else
                    for (final rec in _records)
                      CheckboxListTile(
                        key: Key('second_class_optional_rec_${rec.id}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: _selectedIds.contains(rec.id),
                        onChanged: rec.selectedType == _otherTag
                            ? null
                            : (_) => _toggle(rec.id),
                        title: Text(
                          rec.displayLabel,
                          style: TextStyle(
                            fontSize: 13,
                            color: rec.selectedType == _otherTag
                                ? palette.hint
                                : palette.titleText,
                          ),
                        ),
                        subtitle: rec.selectedType == _otherTag
                            ? Text(
                                '已在「$_otherTag」中选用',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: palette.hint,
                                ),
                              )
                            : null,
                      ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SendEmailSheet extends StatefulWidget {
  const _SendEmailSheet({
    required this.initialEmail,
    required this.onSend,
    required this.onFeedback,
  });

  final String initialEmail;
  final Future<String> Function(String email) onSend;
  final void Function(AppSnackBarTone tone, String message) onFeedback;

  @override
  State<_SendEmailSheet> createState() => _SendEmailSheetState();
}

class _SendEmailSheetState extends State<_SendEmailSheet> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initialEmail,
  );
  bool _sending = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _ctrl.text.trim();
    if (!email.contains('@')) {
      widget.onFeedback(AppSnackBarTone.error, '请输入有效的邮箱地址');
      return;
    }
    setState(() => _sending = true);
    try {
      await widget.onSend(email);
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onFeedback(AppSnackBarTone.success, '已请求发送成绩单至 $email');
    } on PortalException catch (e) {
      if (mounted) setState(() => _sending = false);
      widget.onFeedback(AppSnackBarTone.error, e.message);
    } catch (_) {
      if (mounted) setState(() => _sending = false);
      widget.onFeedback(AppSnackBarTone.error, '发送失败，请稍后重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: Padding(
        key: const Key('second_class_transcript_email_sheet'),
        padding: EdgeInsets.fromLTRB(16, 14, 16, 16 + bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '发送成绩单至邮箱',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: palette.titleText,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '学校第二课堂系统会将官方 PDF 成绩单发送至你填写的邮箱。',
              style: TextStyle(fontSize: 12, color: palette.hint),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('second_class_transcript_email_input'),
              controller: _ctrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: '接收邮箱',
                hintText: 'name@example.com',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('second_class_transcript_email_send_btn'),
              onPressed: _sending ? null : _submit,
              child: Text(_sending ? '发送中...' : '确认发送'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: child,
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: palette.titleText,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 3),
        Text(label, style: TextStyle(fontSize: 11, color: palette.hint)),
      ],
    );
  }
}

class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({
    required this.category,
    required this.breakdown,
    required this.totalOverride,
    required this.minRequired,
  });

  final String category;
  final SecondClassCategoryBreakdown breakdown;
  final double totalOverride;
  final double minRequired;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final total = breakdown.totalHours > 0
        ? breakdown.totalHours
        : totalOverride;
    final met = minRequired <= 0 || total >= minRequired;
    return Row(
      children: [
        SizedBox(
          width: 42,
          child: Text(
            '$category育',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: palette.titleText,
            ),
          ),
        ),
        Expanded(
          child: Text(
            '基础 ${formatSecondClassHours(breakdown.baseHours)} · 发展 ${formatSecondClassHours(breakdown.developmentHours)}',
            style: TextStyle(fontSize: 12, color: palette.labelText),
          ),
        ),
        Text(
          minRequired > 0
              ? '${formatSecondClassHours(total)} / ${formatSecondClassHours(minRequired)}'
              : formatSecondClassHours(total),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: met ? palette.success : palette.warning,
          ),
        ),
      ],
    );
  }
}

class _TermChip extends StatelessWidget {
  const _TermChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? palette.accent : palette.pageBg,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? Colors.white : palette.labelText,
          ),
        ),
      ),
    );
  }
}
