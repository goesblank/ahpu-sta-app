import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/colors.dart';
import '../../core/logging/app_log.dart';
import '../../core/navigation/app_page.dart';
import '../../core/network/campus_web_vpn.dart';
import '../../core/network/web_diagnostics.dart';
import '../../core/schedule/ahpu_calendar.dart';
import '../../core/time_format.dart';
import 'calendar_controller.dart';
import 'calendar_models.dart';

/// 校历与作息表小程序页面。
class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, this.controller, this.now});

  final CalendarController? controller;

  /// 测试时可注入固定日期。
  final DateTime? now;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage>
    with SingleTickerProviderStateMixin {
  late final _controller = widget.controller ?? CalendarController();
  late final _ownsController = widget.controller == null;
  late final _tabs = TabController(length: 2, vsync: this);
  DateTime? _selectedDate;

  DateTime get _today {
    final base = widget.now ?? DateTime.now();
    return DateTime(base.year, base.month, base.day);
  }

  @override
  void initState() {
    super.initState();
    _selectedDate = _today;
    unawaited(_controller.ensureLoaded());
  }

  @override
  void dispose() {
    _tabs.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  void _openOfficialLink(OfficialCalendarLink link) {
    Navigator.of(context).push<void>(
      AppPageRoute(
        builder: (context) =>
            _CalendarOfficialWebPage(title: link.title, url: link.url),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final today = _today;
    final semester = AhpuCalendar.semesterForDate(today);
    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(
        title: const Text('校历'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: '校历总览'),
            Tab(text: '作息表'),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: TabBarView(
          controller: _tabs,
          children: [
            _buildCalendarTab(context, semester, today),
            _buildBellScheduleTab(context),
          ],
        ),
      ),
    );
  }

  Widget _buildCalendarTab(
    BuildContext context,
    AhpuSemesterCalendar semester,
    DateTime today,
  ) {
    final palette = AppPalette.of(context);
    final bottomPadding = 24.0 + MediaQuery.paddingOf(context).bottom;
    final selected = _selectedDate ?? today;
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPadding),
      children: [
        _SemesterSummaryCard(semester: semester, today: today),
        const SizedBox(height: 12),
        _SelectedDayCard(semester: semester, date: selected, today: today),
        const SizedBox(height: 12),
        _CalendarMatrixCard(
          semester: semester,
          today: today,
          selectedDate: selected,
          onSelectDate: (date) => setState(() => _selectedDate = date),
        ),
        const SizedBox(height: 12),
        _MilestonesCard(milestones: semester.milestones),
        const SizedBox(height: 12),
        ListenableBuilder(
          listenable: _controller,
          builder: (context, _) => _OfficialCalendarLinksCard(
            controller: _controller,
            onOpen: _openOfficialLink,
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: Text(
            '教务处制 · ${AhpuCalendar.motto} · ${AhpuCalendar.spirit}',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: palette.hint),
          ),
        ),
      ],
    );
  }

  Widget _buildBellScheduleTab(BuildContext context) {
    final palette = AppPalette.of(context);
    final bottomPadding = 24.0 + MediaQuery.paddingOf(context).bottom;
    final now = widget.now ?? DateTime.now();
    final nowMinutes = now.hour * 60 + now.minute;
    const sections = ['上午', '下午', '晚上'];
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPadding),
      children: [
        for (final section in sections) ...[
          _BellSectionCard(
            section: section,
            prepTime: AhpuCalendar.prepBells
                .firstWhere((b) => b.section == section)
                .time,
            periods: [
              for (final p in AhpuCalendar.standardPeriods)
                if (p.section == section) p,
            ],
            nowMinutes: nowMinutes,
          ),
          const SizedBox(height: 12),
        ],
        _SurfaceCard(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '教学场所说明',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
                const SizedBox(height: 8),
                for (final (index, note) in AhpuCalendar.campusVenueNotes.indexed)
                  Padding(
                    padding: EdgeInsets.only(top: index == 0 ? 0 : 6),
                    child: Text(
                      '注${index + 1}：$note',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: palette.labelText,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SemesterSummaryCard extends StatelessWidget {
  const _SemesterSummaryCard({required this.semester, required this.today});

  final AhpuSemesterCalendar semester;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final status = semester.statusLabelAt(today);
    final progress = semester.progressAt(today);
    return _SurfaceCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  semester.title,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: palette.titleText,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: palette.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    status,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: palette.accent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '今天 ${today.year}年${today.month}月${today.day}日 · ${_weekdayName(today.weekday)} · 共 ${semester.maxWeeks} 个教学周',
              style: TextStyle(fontSize: 12, color: palette.labelText),
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: palette.rowDivider,
                color: palette.accent,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${formatMonthDay(semester.start)} 开学',
                    style: TextStyle(fontSize: 11, color: palette.hint),
                  ),
                ),
                Expanded(
                  child: Text(
                    '${formatMonthDay(semester.vacationStart)} 寒假开始',
                    textAlign: TextAlign.end,
                    style: TextStyle(fontSize: 11, color: palette.hint),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectedDayCard extends StatelessWidget {
  const _SelectedDayCard({
    required this.semester,
    required this.date,
    required this.today,
  });

  final AhpuSemesterCalendar semester;
  final DateTime date;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isToday = _sameDay(date, today);
    final mark = semester.markOn(date);
    final milestones = semester.milestonesOn(date);
    final status = semester.statusLabelAt(date);
    return _SurfaceCard(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.event_note_outlined, size: 18, color: palette.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${date.year}年${date.month}月${date.day}日 ${_weekdayName(date.weekday)} · $status${isToday ? '（今天）' : ''}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                ),
              ],
            ),
            if (mark != null) ...[
              const SizedBox(height: 6),
              Text(
                mark.isStatutoryHoliday
                    ? '法定节假日：${mark.label}'
                    : '校历标注：${mark.label}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: mark.isStatutoryHoliday
                      ? palette.danger
                      : palette.accent,
                ),
              ),
            ],
            for (final item in milestones) ...[
              const SizedBox(height: 4),
              Text(
                '${item.title}：${item.detail}',
                style: TextStyle(
                  fontSize: 12,
                  color: palette.labelText,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CalendarMatrixCard extends StatelessWidget {
  const _CalendarMatrixCard({
    required this.semester,
    required this.today,
    required this.selectedDate,
    required this.onSelectDate,
  });

  final AhpuSemesterCalendar semester;
  final DateTime today;
  final DateTime selectedDate;
  final ValueChanged<DateTime> onSelectDate;

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final totalRows = 1 + semester.maxWeeks + semester.vacationWeeks;
    return _SurfaceCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  Text(
                    '学期周历',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '点击日期查看安排',
                    style: TextStyle(fontSize: 11, color: palette.hint),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                SizedBox(
                  width: 42,
                  child: Text(
                    '周次',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: palette.labelText,
                    ),
                  ),
                ),
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Text(
                      _weekdays[i],
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: i >= 5 ? palette.accent : palette.labelText,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Divider(height: 1, color: palette.rowDivider),
            for (var rowIndex = 0; rowIndex < totalRows; rowIndex++) ...[
              _buildWeekRow(context, rowIndex),
              if (rowIndex + 1 < totalRows)
                Divider(height: 1, color: palette.rowDivider),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildWeekRow(BuildContext context, int week) {
    final palette = AppPalette.of(context);
    final days = semester.datesOfWeek(week);
    final isVacationRow = week > semester.maxWeeks;
    final weekLabel = week == 0
        ? '预备'
        : isVacationRow
        ? '寒假'
        : '第$week周';
    final isCurrentWeek = days.any((d) => _sameDay(d, today));
    return Container(
      color: isCurrentWeek
          ? palette.accent.withValues(alpha: 0.06)
          : isVacationRow
          ? palette.success.withValues(alpha: 0.05)
          : null,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 42,
            child: Text(
              weekLabel,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isCurrentWeek ? FontWeight.w700 : FontWeight.w500,
                color: isCurrentWeek
                    ? palette.accent
                    : isVacationRow
                    ? palette.success
                    : palette.labelText,
              ),
            ),
          ),
          for (final day in days) Expanded(child: _buildDayCell(context, day)),
        ],
      ),
    );
  }

  Widget _buildDayCell(BuildContext context, DateTime day) {
    final palette = AppPalette.of(context);
    final isToday = _sameDay(day, today);
    final isSelected = _sameDay(day, selectedDate);
    final mark = semester.markOn(day);
    final isStatutory = mark?.isStatutoryHoliday == true;
    final isMonthStart = day.day == 1;
    final isWeekend =
        day.weekday == DateTime.saturday || day.weekday == DateTime.sunday;

    Color? bgColor;
    Color textColor = isWeekend ? palette.accent : palette.titleText;
    if (isToday) {
      bgColor = palette.accent;
      textColor = Colors.white;
    } else if (isStatutory) {
      bgColor = palette.danger.withValues(alpha: 0.14);
      textColor = palette.danger;
    } else if (isSelected) {
      bgColor = palette.accent.withValues(alpha: 0.16);
      textColor = palette.accent;
    }

    final subLabel = mark != null
        ? _shortMarkLabel(mark.label)
        : isMonthStart
        ? '${day.month}月'
        : '';

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => onSelectDate(day),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 1.5),
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(8),
          border: isSelected && !isToday
              ? Border.all(color: palette.accent, width: 1)
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${day.day}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: isToday || isStatutory || isMonthStart
                    ? FontWeight.w700
                    : FontWeight.w500,
                color: textColor,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              subLabel.isEmpty ? ' ' : subLabel,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(
                fontSize: 9,
                color: isToday
                    ? Colors.white.withValues(alpha: 0.9)
                    : isStatutory
                    ? palette.danger
                    : isMonthStart
                    ? palette.accent
                    : palette.hint,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _shortMarkLabel(String label) {
    if (label.length <= 3) return label;
    return switch (label) {
      '老生报到' => '报到',
      '新生报到' => '迎新',
      '开学上课' => '开学',
      '寒假开始' => '放假',
      _ => label.substring(0, 2),
    };
  }
}

class _MilestonesCard extends StatelessWidget {
  const _MilestonesCard({required this.milestones});

  final List<AhpuCalendarMilestone> milestones;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return _SurfaceCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '学期重要事项',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: palette.titleText,
              ),
            ),
            const SizedBox(height: 10),
            for (final (index, item) in milestones.indexed) ...[
              if (index > 0) ...[
                const SizedBox(height: 8),
                Divider(height: 1, color: palette.rowDivider),
                const SizedBox(height: 8),
              ],
              Text(
                item.title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.titleText,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                item.detail,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: palette.labelText,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OfficialCalendarLinksCard extends StatelessWidget {
  const _OfficialCalendarLinksCard({
    required this.controller,
    required this.onOpen,
  });

  final CalendarController controller;
  final ValueChanged<OfficialCalendarLink> onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final links = controller.officialLinks;
    return _SurfaceCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '教务处官方校历原件',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '刷新校历原件列表',
                  iconSize: 18,
                  onPressed: controller.loading
                      ? null
                      : controller.refreshOfficialLinks,
                  icon: controller.loading
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                ),
              ],
            ),
            if (links.isEmpty && controller.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  controller.error!,
                  style: TextStyle(fontSize: 12, color: palette.hint),
                ),
              )
            else if (links.isEmpty && !controller.loading)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '暂无可展示的官网校历链接',
                  style: TextStyle(fontSize: 12, color: palette.hint),
                ),
              )
            else
              for (final (index, link) in links.indexed) ...[
                if (index > 0) Divider(height: 1, color: palette.rowDivider),
                Material(
                  type: MaterialType.transparency,
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      link.title,
                      style: TextStyle(fontSize: 13, color: palette.titleText),
                    ),
                    trailing: Icon(Icons.chevron_right, color: palette.chevron),
                    onTap: () => onOpen(link),
                  ),
                ),
              ],
          ],
        ),
      ),
    );
  }
}

class _BellSectionCard extends StatelessWidget {
  const _BellSectionCard({
    required this.section,
    required this.prepTime,
    required this.periods,
    required this.nowMinutes,
  });

  final String section;
  final String prepTime;
  final List<AhpuBellPeriod> periods;
  final int nowMinutes;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return _SurfaceCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  section,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
                const Spacer(),
                Text(
                  '预备铃 $prepTime',
                  style: TextStyle(fontSize: 12, color: palette.hint),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final (index, period) in periods.indexed) ...[
              if (index > 0) Divider(height: 1, color: palette.rowDivider),
              _buildPeriodRow(context, period),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPeriodRow(BuildContext context, AhpuBellPeriod period) {
    final palette = AppPalette.of(context);
    final active = _isMinuteInRange(nowMinutes, period.start, period.end);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active
                  ? palette.accent
                  : palette.accent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '${period.node}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: active ? Colors.white : palette.accent,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '第 ${period.node} 节',
              style: TextStyle(
                fontSize: 14,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? palette.accent : palette.titleText,
              ),
            ),
          ),
          Text(
            period.range,
            style: TextStyle(
              fontSize: 14,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: active ? palette.accent : palette.labelText,
            ),
          ),
        ],
      ),
    );
  }

  static bool _isMinuteInRange(int now, String start, String end) {
    final s = _toMinutes(start);
    final e = _toMinutes(end);
    if (s == null || e == null) return false;
    return now >= s && now <= e;
  }

  static int? _toMinutes(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return h * 60 + m;
  }
}

class _SurfaceCard extends StatelessWidget {
  const _SurfaceCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _CalendarOfficialWebPage extends StatefulWidget {
  const _CalendarOfficialWebPage({required this.title, required this.url});

  final String title;
  final String url;

  @override
  State<_CalendarOfficialWebPage> createState() =>
      _CalendarOfficialWebPageState();
}

class _CalendarOfficialWebPageState extends State<_CalendarOfficialWebPage> {
  static final _log = AppLog.logger('mini_apps.calendar.web');

  late final WebViewController _controller;
  late final WebDiagnostics _diagnostics;
  final _vpn = CampusWebVpn.instance.register(useCampusVpn: false);

  int _progress = 0;
  bool _canGoBack = false;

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
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null ||
                (uri.scheme != 'http' && uri.scheme != 'https')) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onWebResourceError: (error) => _diagnostics.resourceError(error),
          onHttpError: (error) => _diagnostics.httpError(error),
          onPageStarted: (url) => _diagnostics.pageStarted(url),
          onUrlChange: (_) => unawaited(_refreshCanGoBack()),
          onPageFinished: (url) {
            _diagnostics.pageFinished(url);
            unawaited(_refreshCanGoBack());
          },
        ),
      );
    _diagnostics = WebDiagnostics(_controller, scope: 'calendar.official');
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      await _diagnostics.attach();
    } catch (error, stackTrace) {
      _log.warning(
        'diagnostics.attach_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    await _vpn.prepare();
    if (!mounted) return;
    final uri = Uri.tryParse(widget.url);
    if (uri != null) {
      await _controller.loadRequest(uri);
    }
  }

  Future<void> _refreshCanGoBack() async {
    try {
      final can = await _controller.canGoBack();
      if (mounted && can != _canGoBack) {
        setState(() => _canGoBack = can);
      }
    } catch (_) {
      // 页面销毁时忽略状态查询。
    }
  }

  @override
  void dispose() {
    unawaited(_vpn.release());
    _diagnostics.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final navigator = Navigator.of(context);
        unawaited(() async {
          if (await _controller.canGoBack()) {
            await _controller.goBack();
            await _refreshCanGoBack();
          } else if (mounted) {
            setState(() => _canGoBack = false);
            navigator.pop();
          }
        }());
      },
      child: Scaffold(
        backgroundColor: palette.pageBg,
        appBar: AppBar(
          title: Text(widget.title),
          actions: [
            IconButton(
              tooltip: '刷新',
              onPressed: _controller.reload,
              icon: const Icon(Icons.refresh),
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
        body: WebViewWidget(controller: _controller),
      ),
    );
  }
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _weekdayName(int weekday) => switch (weekday) {
  DateTime.monday => '周一',
  DateTime.tuesday => '周二',
  DateTime.wednesday => '周三',
  DateTime.thursday => '周四',
  DateTime.friday => '周五',
  DateTime.saturday => '周六',
  DateTime.sunday => '周日',
  _ => '',
};
