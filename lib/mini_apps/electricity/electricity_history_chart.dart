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

  /// 仅有一条有效记录：居中展示高亮圆点与参考基线。
  singlePoint,

  /// 窗口内记录落在同一天且不少于两条：按当天时间点绘制日内趋势折线。
  intraday,

  /// 窗口内跨越多天：按天取每日最后一条记录绘制多日趋势折线。
  daily,
}

/// 纯数据层的历史电量图表序列，便于独立单测各类边界条件。
@visibleForTesting
class ElectricityChartSeries {
  const ElectricityChartSeries({
    required this.mode,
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

  /// 总记录非空，但全部早于当前选择的 `days` 窗口。
  final bool hasOlderReadings;
  final List<ElecReading> points;
  final List<FlSpot> spots;

  /// X 轴整数刻度对应的标签（key 为刻度整数值）。
  final Map<int, String> xLabels;
  final double minX;
  final double maxX;
  final double xInterval;
  final double minY;
  final double maxY;
  final double yInterval;

  bool get isEmpty => mode == ElectricityChartMode.empty;

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _dayLabel(DateTime t) => '${_two(t.month)}-${_two(t.day)}';

  static String _clockLabel(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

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

  /// 按时间窗口构建图表坐标与刻度，防御单点、同日多次刷新、负电量与时钟偏移。
  static ElectricityChartSeries build(
    List<ElecReading> readings, {
    required int days,
    DateTime? now,
  }) {
    final safeDays = math.max(1, days);
    final clock = now ?? DateTime.now();
    final today = DateTime(clock.year, clock.month, clock.day);
    final windowStart = today.subtract(Duration(days: safeDays - 1));

    final valid = <ElecReading>[
      for (final r in readings)
        if (r.kwh.isFinite) r,
    ]..sort((a, b) => a.time.compareTo(b.time));

    final inWindow = <ElecReading>[
      for (final r in valid)
        if (!r.time.isBefore(windowStart)) r,
    ];

    if (inWindow.isEmpty) {
      return ElectricityChartSeries(
        mode: ElectricityChartMode.empty,
        hasOlderReadings: valid.isNotEmpty,
        points: const [],
        spots: const [],
        xLabels: const {},
        minX: 0,
        maxX: 1,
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

    final ElectricityChartMode mode;
    final List<ElecReading> points;
    final List<FlSpot> spots;
    final Map<int, String> xLabels = {};
    final double minX;
    final double maxX;
    final double xInterval;

    if (inWindow.length == 1) {
      mode = ElectricityChartMode.singlePoint;
      points = List.unmodifiable(inWindow);
      spots = [FlSpot(0, points.first.kwh)];
      xLabels[0] = _dayLabel(points.first.time);
      minX = -1.0;
      maxX = 1.0;
      xInterval = 1.0;
    } else if (lastOfDay.length == 1) {
      // 同一天有多条记录：展示日内变化趋势，避免折叠成孤立单点。
      mode = ElectricityChartMode.intraday;
      points = List.unmodifiable(inWindow);
      spots = [
        for (var i = 0; i < points.length; i++)
          FlSpot(i.toDouble(), points[i].kwh),
      ];
      for (var i = 0; i < points.length; i++) {
        xLabels[i] = _clockLabel(points[i].time);
      }
      minX = -0.35;
      maxX = (points.length - 1) + 0.35;
      xInterval = math.max(1, ((points.length + 4) ~/ 5)).toDouble();
    } else {
      mode = ElectricityChartMode.daily;
      final firstDay = lastOfDay.keys.reduce((a, b) => a.isBefore(b) ? a : b);
      final lastDay = lastOfDay.keys.reduce((a, b) => a.isAfter(b) ? a : b);
      final start = firstDay.isAfter(windowStart) ? firstDay : windowStart;
      final end = lastDay.isAfter(today) ? lastDay : today;
      final dayCount = math.max(1, end.difference(start).inDays + 1);

      points = List.unmodifiable(
        lastOfDay.values.toList()..sort((a, b) => a.time.compareTo(b.time)),
      );
      int dayIndex(DateTime t) =>
          DateTime(t.year, t.month, t.day).difference(start).inDays;
      spots = [
        for (final r in points) FlSpot(dayIndex(r.time).toDouble(), r.kwh),
      ];
      for (var i = 0; i < dayCount; i++) {
        xLabels[i] = _dayLabel(start.add(Duration(days: i)));
      }
      minX = -0.5;
      maxX = dayCount - 0.5;
      xInterval = math.max(1, ((dayCount + 5) ~/ 6)).toDouble();
    }

    final dataMin = points.map((r) => r.kwh).reduce(math.min);
    final dataMax = points.map((r) => r.kwh).reduce(math.max);
    final rawSpan = dataMax - dataMin;
    final pad = rawSpan < 1.0 ? 2.0 : rawSpan * 0.25;
    final minY = dataMin >= 0 ? math.max(0.0, dataMin - pad) : dataMin - pad;
    final rawMaxY = dataMax + pad;
    final maxY = rawMaxY <= minY ? minY + 4.0 : rawMaxY;
    final yInterval = _niceInterval(maxY - minY);

    return ElectricityChartSeries(
      mode: mode,
      hasOlderReadings: false,
      points: points,
      spots: spots,
      xLabels: xLabels,
      minX: minX,
      maxX: maxX,
      xInterval: xInterval,
      minY: minY,
      maxY: maxY,
      yInterval: yInterval,
    );
  }
}

/// 历史电量折线图：跨天按日展示，同日多次刷新自动展示日内趋势，单条记录清晰标注基准线。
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
    final isSingle = series.mode == ElectricityChartMode.singlePoint;
    final minKwh = series.points.map((r) => r.kwh).reduce(math.min);
    final maxKwh = series.points.map((r) => r.kwh).reduce(math.max);
    final modeCaption = switch (series.mode) {
      ElectricityChartMode.singlePoint =>
        '已记录 1 次 · ${formatShortTime(series.points.first.time)}（${formatKwh(series.points.first.kwh)} 度）',
      ElectricityChartMode.intraday =>
        '今日 ${series.points.length} 次记录 · 最高 ${formatKwh(maxKwh)} / 最低 ${formatKwh(minKwh)} 度',
      ElectricityChartMode.daily =>
        '共 ${series.points.length} 天记录 · 最高 ${formatKwh(maxKwh)} / 最低 ${formatKwh(minKwh)} 度',
      ElectricityChartMode.empty => '',
    };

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
