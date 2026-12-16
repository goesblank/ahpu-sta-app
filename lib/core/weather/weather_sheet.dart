import 'dart:async';

import 'package:flutter/material.dart';

import '../colors.dart';
import '../time_format.dart';
import 'weather_controller.dart';
import 'weather_models.dart';

const _weekdayCn = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

/// 打开校园双校区轻量天气详情半屏弹层。
Future<void> showWeatherDetailSheet(
  BuildContext context, {
  WeatherController? controller,
}) {
  final target = controller ?? WeatherController.instance;
  unawaited(target.ensureStarted());
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _WeatherDetailSheet(controller: target),
  );
}

class _WeatherDetailSheet extends StatelessWidget {
  const _WeatherDetailSheet({required this.controller});

  final WeatherController controller;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final weather = controller.current;
        final now = DateTime.now();
        final hours = weather?.nextHours(now, count: 12) ?? const [];
        return Container(
          key: const Key('weather_detail_sheet'),
          decoration: BoxDecoration(
            color: palette.pageBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: EdgeInsets.fromLTRB(
            16,
            10,
            16,
            16 + MediaQuery.paddingOf(context).bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.rowDivider,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: palette.surface,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            for (final zone in CampusZone.values)
                              Expanded(
                                child: GestureDetector(
                                  key: Key('weather_campus_${zone.id}'),
                                  onTap: () =>
                                      unawaited(controller.selectCampus(zone)),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 7,
                                    ),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: controller.campus == zone
                                          ? palette.accent
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      zone.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: controller.campus == zone
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: controller.campus == zone
                                            ? Colors.white
                                            : palette.labelText,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      key: const Key('weather_refresh_btn'),
                      tooltip: '刷新天气',
                      onPressed: controller.loading
                          ? null
                          : () => unawaited(controller.refresh(force: true)),
                      icon: controller.loading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(Icons.refresh_rounded, color: palette.titleText),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (weather == null)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      controller.loading
                          ? '正在获取校园天气…'
                          : (controller.error ?? '暂未获取到校园天气数据'),
                      style: TextStyle(fontSize: 13, color: palette.hint),
                    ),
                  )
                else ...[
                  _HeroWeatherCard(weather: weather),
                  if (hours.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _HourlyStripCard(hours: hours, now: now),
                  ],
                  if (weather.daily.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _DailyForecastCard(days: weather.daily, today: now),
                  ],
                ],
                const SizedBox(height: 10),
                Text(
                  '数据来源 Open-Meteo · 仅使用双校区固定坐标，不采集定位与个人信息',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: palette.hint),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HeroWeatherCard extends StatelessWidget {
  const _HeroWeatherCard({required this.weather});

  final CampusWeatherSnapshot weather;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final info = weather.currentInfo;
    final today = weather.dailyForDate(weather.fetchedAt);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: palette.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(info.icon, size: 28, color: palette.accent),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      '${weather.currentTempC.round()}°',
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                        color: palette.titleText,
                        height: 1.05,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      info.label,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                    if (today != null) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          '${today.tempMinC.round()}~${today.tempMaxC.round()}°',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.labelText,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '体感 ${weather.apparentTempC.round()}° · 风速 ${weather.currentWindSpeedKmh.round()} km/h · ${formatShortTime(weather.fetchedAt)} 更新',
                  style: TextStyle(fontSize: 11, color: palette.hint),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HourlyStripCard extends StatelessWidget {
  const _HourlyStripCard({required this.hours, required this.now});

  final List<HourlyWeather> hours;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '未来 12 小时',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: palette.titleText,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 82,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: hours.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final h = hours[index];
                final isNow = index == 0 && h.time.hour == now.hour;
                final timeLabel = isNow
                    ? '现在'
                    : '${h.time.hour.toString().padLeft(2, '0')}时';
                final info = h.info;
                final showRain = h.precipitationProbability >= 20;
                return SizedBox(
                  width: 48,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        timeLabel,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isNow ? FontWeight.w600 : FontWeight.w400,
                          color: isNow ? palette.accent : palette.hint,
                        ),
                      ),
                      Icon(
                        info.icon,
                        size: 20,
                        color: info.isPrecipitation
                            ? palette.accent
                            : palette.labelText,
                      ),
                      Text(
                        '${h.temperatureC.round()}°',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.titleText,
                        ),
                      ),
                      SizedBox(
                        height: 13,
                        child: showRain
                            ? Text(
                                '${h.precipitationProbability}%',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: palette.accent,
                                ),
                              )
                            : null,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DailyForecastCard extends StatelessWidget {
  const _DailyForecastCard({required this.days, required this.today});

  final List<DailyWeather> days;
  final DateTime today;

  String _dayLabel(DateTime d) {
    final t0 = DateTime(today.year, today.month, today.day);
    final diff = DateTime(d.year, d.month, d.day).difference(t0).inDays;
    if (diff == 0) return '今天';
    if (diff == 1) return '明天';
    if (diff == 2) return '后天';
    return _weekdayCn[(d.weekday - 1) % 7];
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '近期预报',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: palette.titleText,
            ),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < days.length; i++) ...[
            if (i > 0) Divider(height: 14, color: palette.rowDivider),
            Row(
              children: [
                SizedBox(
                  width: 44,
                  child: Text(
                    _dayLabel(days[i].date),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: i == 0 ? FontWeight.w600 : FontWeight.w500,
                      color: palette.titleText,
                    ),
                  ),
                ),
                Icon(
                  days[i].info.icon,
                  size: 18,
                  color: days[i].info.isPrecipitation
                      ? palette.accent
                      : palette.labelText,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    days[i].info.label,
                    style: TextStyle(fontSize: 12, color: palette.labelText),
                  ),
                ),
                if (days[i].precipitationProbabilityMax >= 20)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Text(
                      '${days[i].precipitationProbabilityMax}%',
                      style: TextStyle(fontSize: 11, color: palette.accent),
                    ),
                  ),
                Text(
                  '${days[i].tempMinC.round()}° / ${days[i].tempMaxC.round()}°',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
