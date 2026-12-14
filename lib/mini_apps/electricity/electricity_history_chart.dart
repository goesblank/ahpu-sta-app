import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/colors.dart';
import 'electricity_controller.dart';
import 'electricity_format.dart';
import 'electricity_models.dart';

/// 历史电量折线图的展示模式。
enum ElectricityChartMode {
  /// 时间窗口内无任何记录。
  empty,

  /// 按天聚合展示最近 N 天（如近 7 天 / 近 30 天）的日级电量趋势。
  daily,
}

/// 纯数据层的历史电量图表序列，便于独立单测各类边界条件。
@visibleForTesting
class ElectricityChartSeries {
  const ElectricityChartSeries({
    required this.mode,
    required this.days,
    required this.startDate,
    required this.endDate,
    required this.hasOlderReadings,
    required this.points,
    required this.spots,
    required this.xLabels,
    required this.minX,
    required this.maxX,
    required this.xInterval,
    required this.minY,
    required this.maxY,
    required this.yInterval,
  });

  final ElectricityChartMode mode;

  /// 当前展示的统计窗口天数（如 7 或 30）。
  final int days;

  /// X 轴起始日期（零点）。
  final DateTime startDate;

  /// X 轴结束日期（零点）。
  final DateTime endDate;

  /// 总记录非空，但全部早于当前选择的 `days` 窗口。
  final bool hasOlderReadings;
  final List<ElecReading> points;
  final List<FlSpot> spots;

  /// X 轴整数刻度对应的日期标签（key 为相对 [startDate] 的天数索引）。
  final Map<int, String> xLabels;
  final double minX;
  final double maxX;
  final double xInterval;
  final double minY;
  final double maxY;
  final double yInterval;

  bool get isEmpty => mode == ElectricityChartMode.empty;
  bool get isSingleDay => points.length == 1;

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String dayLabel(DateTime t) => '${_two(t.month)}-${_two(t.day)}';

  /// 为纵轴挑选 3~5 档整洁刻度间距，保证严格大于 0。
  static double _niceInterval(double span) {
    if (!span.isFinite || span <= 0) return 1.0;
    final raw = span / 4.0;
    final magnitude = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    final norm = raw / magnitude;
    final step = norm <= 1.0
        ? 1.0
        : norm <= 2.0
        ? 2.0
        : norm <= 5.0
        ? 5.0
        : 10.0;
    return math.max(0.5, step * magnitude);
  }

  /// 生成起止日完整、间距均匀且不重叠的 X 轴日期刻度。
  static Map<int, String> _buildDayTicks(DateTime start, int dayCount) {
    final labels = <int, String>{};
    if (dayCount <= 0) return labels;
    if (dayCount <= 5) {
      for (var i = 0; i < dayCount; i++) {
        labels[i] = dayLabel(start.add(Duration(days: i)));
      }
      return labels;
    }
    final step = dayCount <= 10 ? 2 : math.max(5, (dayCount / 5).round());
    final lastIdx = dayCount - 1;
    final minGapToLast = math.max(2, (step * 0.65).round());
    for (var i = 0; i < lastIdx; i += step) {
      if (lastIdx - i < minGapToLast) break;
      labels[i] = dayLabel(start.add(Duration(days: i)));
    }
    labels[lastIdx] = dayLabel(start.add(Duration(days: lastIdx)));
    return labels;
  }

  /// 按近 N 天自然日窗口构建图表坐标与刻度：始终按天聚合（每日取最后一条），
  /// 固定展开完整 `days` 天日期轴，确保切换近 7 天 / 近 30 天立即呈现范围变化。
  static ElectricityChartSeries build(
    List<ElecReading> readings, {
    required int days,
    DateTime? now,
  }) {
    final safeDays = math.max(1, days);
    final clock = now ?? DateTime.now();
    final today = DateTime(clock.year, clock.month, clock.day);
    final windowStart = DateTime(
      today.year,
      today.month,
      today.day - (safeDays - 1),
    );
    final tomorrowStart = DateTime(today.year, today.month, today.day + 1);

    final valid = <ElecReading>[
      for (final r in readings)
        if (r.kwh.isFinite) r,
    ]..sort((a, b) => a.time.compareTo(b.time));

    final inWindow = <ElecReading>[
      for (final r in valid)
        if (!r.time.isBefore(windowStart) && r.time.isBefore(tomorrowStart)) r,
    ];

    if (inWindow.isEmpty) {
      return ElectricityChartSeries(
        mode: ElectricityChartMode.empty,
        days: safeDays,
        startDate: windowStart,
        endDate: today,
        hasOlderReadings: valid.any((r) => r.time.isBefore(windowStart)),
        points: const [],
        spots: const [],
        xLabels: const {},
        minX: 0,
        maxX: math.max(1, safeDays - 1).toDouble(),
        xInterval: 1,
        minY: 0,
        maxY: 4,
        yInterval: 1,
      );
    }

    final lastOfDay = <DateTime, ElecReading>{};
    for (final r in inWindow) {
      lastOfDay[DateTime(r.time.year, r.time.month, r.time.day)] = r;
    }

    final start = windowStart;
    final end = today;
    int calendarDaysBetween(DateTime from, DateTime to) => DateTime.utc(
      to.year,
      to.month,
      to.day,
    ).difference(DateTime.utc(from.year, from.month, from.day)).inDays;
    final dayCount = math.max(safeDays, calendarDaysBetween(start, end) + 1);

    final points = List<ElecReading>.unmodifiable(
      lastOfDay.values.toList()..sort((a, b) => a.time.compareTo(b.time)),
    );
    int dayIndex(DateTime t) =>
        calendarDaysBetween(start, DateTime(t.year, t.month, t.day));
    final spots = [
      for (final r in points) FlSpot(dayIndex(r.time).toDouble(), r.kwh),
    ];
    final xLabels = _buildDayTicks(start, dayCount);
    final minX = -0.45;
    final maxX = (dayCount - 1) + 0.45;

    final dataMin = points.map((r) => r.kwh).reduce(math.min);
    final dataMax = points.map((r) => r.kwh).reduce(math.max);
    final rawSpan = dataMax - dataMin;
    final pad = rawSpan < 1.0 ? 2.0 : rawSpan * 0.25;
    final minY = dataMin >= 0 ? math.max(0.0, dataMin - pad) : dataMin - pad;
    final rawMaxY = dataMax + pad;
    final maxY = rawMaxY <= minY ? minY + 4.0 : rawMaxY;
    final yInterval = _niceInterval(maxY - minY);

    return ElectricityChartSeries(
      mode: ElectricityChartMode.daily,
      days: safeDays,
      startDate: start,
      endDate: end,
      hasOlderReadings: false,
      points: points,
      spots: spots,
      xLabels: xLabels,
      minX: minX,
      maxX: maxX,
      xInterval: 1.0,
      minY: minY,
      maxY: maxY,
      yInterval: yInterval,
    );
  }
}

/// 历史电量折线图：固定按近 7 天 / 近 30 天自然日横轴展示，每日取最新余额。
class ElectricityHistoryChart extends StatelessWidget {
  const ElectricityHistoryChart({
    super.key,
    required this.readings,
    required this.days,
    this.now,
  });

  final List<ElecReading> readings;

  /// 展示最近多少天。
  final int days;

  /// 可注入当前时间，便于单测确定性校验。
  @visibleForTesting
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final elec = ElecColors.of(palette);
    final series = ElectricityChartSeries.build(readings, days: days, now: now);

    if (series.isEmpty) {
      return SizedBox(
        height: 200,
        child: Center(
          child: Text(
            series.hasOlderReadings
                ? '近 $days 天暂无记录，可切换时间范围或刷新'
                : '暂无记录，刷新后再来看',
            style: TextStyle(fontSize: 12, color: palette.hint),
          ),
        ),
      );
    }

    const threshold = ElectricityController.lowKwhThreshold;
    final showThreshold = threshold > series.minY && threshold < series.maxY;
    final accent = palette.accent;
    final isSingle = series.isSingleDay;
    final minKwh = series.points.map((r) => r.kwh).reduce(math.min);
    final maxKwh = series.points.map((r) => r.kwh).reduce(math.max);
    final rangeText =
        '${ElectricityChartSeries.dayLabel(series.startDate)} ~ '
        '${ElectricityChartSeries.dayLabel(series.endDate)}';
    final modeCaption = isSingle
        ? '近 $days 天（$rangeText）· 已有 1 天记录（${formatKwh(series.points.first.kwh)} 度）'
        : '近 $days 天（$rangeText）· 已有 ${series.points.length} 天记录 · '
              '最高 ${formatKwh(maxKwh)} / 最低 ${formatKwh(minKwh)} 度';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            modeCaption,
            style: TextStyle(fontSize: 11, color: palette.hint),
          ),
        ),
        SizedBox(
          height: 200,
          child: LineChart(
            duration: const Duration(milliseconds: 200),
            LineChartData(
              minX: series.minX,
              maxX: series.maxX,
              minY: series.minY,
              maxY: series.maxY,
              clipData: const FlClipData.all(),
              gridData: FlGridData(
                drawVerticalLine: false,
                horizontalInterval: series.yInterval,
                getDrawingHorizontalLine: (_) =>
                    FlLine(color: palette.rowDivider, strokeWidth: 1),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 48,
                    interval: series.yInterval,
                    minIncluded: false,
                    maxIncluded: false,
                    getTitlesWidget: (value, meta) {
                      if (value <= meta.min || value >= meta.max) {
                        return const SizedBox.shrink();
                      }
                      return SideTitleWidget(
                        meta: meta,
                        child: Text(
                          formatKwh(value),
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(fontSize: 10, color: palette.hint),
                        ),
                      );
                    },
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 24,
                    interval: series.xInterval,
                    minIncluded: false,
                    maxIncluded: false,
                    getTitlesWidget: (value, meta) {
                      final rounded = value.round();
                      if ((value - rounded).abs() > 0.05) {
                        return const SizedBox.shrink();
                      }
                      final label = series.xLabels[rounded];
                      if (label == null) return const SizedBox.shrink();
                      return SideTitleWidget(
                        meta: meta,
                        child: Text(
                          label,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(fontSize: 10, color: palette.hint),
                        ),
                      );
                    },
                  ),
                ),
              ),
              extraLinesData: ExtraLinesData(
                horizontalLines: [
                  if (isSingle)
                    HorizontalLine(
                      y: series.points.first.kwh,
                      color: accent.withValues(alpha: 0.45),
                      strokeWidth: 1.2,
                      dashArray: [5, 4],
                    ),
                  if (showThreshold)
                    HorizontalLine(
                      y: threshold,
                      color: elec.warning,
                      strokeWidth: 1,
                      dashArray: [4, 4],
                    ),
                ],
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: series.spots,
                  color: accent,
                  barWidth: 2.2,
                  isCurved: false,
                  dotData: FlDotData(
                    show: true,
                    // 圆心是压在 accent 描边里的“挖空”，应当跟卡片底色一致：
                    // 深色下用纯白会变成一排扎眼的亮点，所以取 surface。
                    getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                      radius: isSingle ? 4.5 : 2.8,
                      color: palette.surface,
                      strokeWidth: isSingle ? 2.2 : 1.6,
                      strokeColor: accent,
                    ),
                  ),
                  belowBarData: BarAreaData(
                    show: series.spots.length > 1,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        accent.withValues(alpha: 0.18),
                        accent.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ],
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  // tooltip 两套主题下都画成深底白字：深色里 titleText 是浅色，
                  // 直接拿来当底色会和白字糊在一起，这里固定用浅色色板的主文字色。
                  getTooltipColor: (_) => AppColors.titleText,
                  getTooltipItems: (touched) => [
                    for (final spot in touched)
                      if (spot.spotIndex >= 0 &&
                          spot.spotIndex < series.points.length)
                        LineTooltipItem(
                          '${formatShortTime(series.points[spot.spotIndex].time)}\n'
                          '${formatKwh(spot.y)} 度',
                          const TextStyle(color: Colors.white, fontSize: 11),
                        ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
