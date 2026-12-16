/// 安徽工程大学双校区校园天气模型与出行联动纯逻辑。
library;

import 'package:flutter/material.dart';

/// 安徽工程大学双校区固定坐标（不申请 GPS 定位权限）。
enum CampusZone {
  /// 校本部（鸠江区北京中路）。
  main('main', '校本部', '本部', 31.352, 118.414),

  /// 国际工程师学院校区（赤铸山路与梦溪路交口）。
  iec('iec', '国际工程师学院', '国工院', 31.368, 118.458);

  const CampusZone(
    this.id,
    this.label,
    this.shortLabel,
    this.latitude,
    this.longitude,
  );

  final String id;
  final String label;
  final String shortLabel;
  final double latitude;
  final double longitude;

  static CampusZone fromId(Object? raw) {
    final text = '$raw'.trim();
    for (final zone in values) {
      if (zone.id == text) return zone;
    }
    return CampusZone.main;
  }
}

/// WMO 天气代码对应的中文描述与图标。
class WeatherCodeInfo {
  const WeatherCodeInfo({
    required this.label,
    required this.icon,
    required this.isPrecipitation,
    this.isSevere = false,
  });

  final String label;
  final IconData icon;
  final bool isPrecipitation;
  final bool isSevere;
}

/// 将 Open-Meteo WMO `weather_code` 映射为中文标签、图标与降水标记。
WeatherCodeInfo describeWeatherCode(int code) {
  return switch (code) {
    0 => const WeatherCodeInfo(
      label: '晴',
      icon: Icons.wb_sunny_outlined,
      isPrecipitation: false,
    ),
    1 || 2 => const WeatherCodeInfo(
      label: '多云',
      icon: Icons.wb_cloudy_outlined,
      isPrecipitation: false,
    ),
    3 => const WeatherCodeInfo(
      label: '阴',
      icon: Icons.cloud_outlined,
      isPrecipitation: false,
    ),
    45 || 48 => const WeatherCodeInfo(
      label: '有雾',
      icon: Icons.cloud_queue_rounded,
      isPrecipitation: false,
    ),
    51 || 53 || 55 => const WeatherCodeInfo(
      label: '毛毛雨',
      icon: Icons.grain_rounded,
      isPrecipitation: true,
    ),
    56 || 57 => const WeatherCodeInfo(
      label: '冻雨',
      icon: Icons.ac_unit_rounded,
      isPrecipitation: true,
      isSevere: true,
    ),
    61 => const WeatherCodeInfo(
      label: '小雨',
      icon: Icons.umbrella_outlined,
      isPrecipitation: true,
    ),
    63 => const WeatherCodeInfo(
      label: '中雨',
      icon: Icons.umbrella_rounded,
      isPrecipitation: true,
    ),
    65 || 66 || 67 => const WeatherCodeInfo(
      label: '大雨',
      icon: Icons.umbrella_rounded,
      isPrecipitation: true,
      isSevere: true,
    ),
    71 || 73 || 75 || 77 || 85 || 86 => const WeatherCodeInfo(
      label: '降雪',
      icon: Icons.ac_unit_rounded,
      isPrecipitation: true,
      isSevere: true,
    ),
    80 || 81 => const WeatherCodeInfo(
      label: '阵雨',
      icon: Icons.umbrella_outlined,
      isPrecipitation: true,
    ),
    82 => const WeatherCodeInfo(
      label: '强阵雨',
      icon: Icons.thunderstorm_outlined,
      isPrecipitation: true,
      isSevere: true,
    ),
    95 || 96 || 99 => const WeatherCodeInfo(
      label: '雷阵雨',
      icon: Icons.thunderstorm_outlined,
      isPrecipitation: true,
      isSevere: true,
    ),
    _ => const WeatherCodeInfo(
      label: '多云',
      icon: Icons.cloud_outlined,
      isPrecipitation: false,
    ),
  };
}

/// 单小时气象预报。
class HourlyWeather {
  const HourlyWeather({
    required this.time,
    required this.temperatureC,
    required this.precipitationProbability,
    required this.precipitationMm,
    required this.weatherCode,
    required this.windSpeedKmh,
  });

  factory HourlyWeather.fromJson(Map<String, dynamic> json) => HourlyWeather(
    time: DateTime.parse('${json['time']}'),
    temperatureC: _toDouble(json['temperatureC']) ?? 0,
    precipitationProbability: _toInt(json['precipitationProbability']) ?? 0,
    precipitationMm: _toDouble(json['precipitationMm']) ?? 0,
    weatherCode: _toInt(json['weatherCode']) ?? 0,
    windSpeedKmh: _toDouble(json['windSpeedKmh']) ?? 0,
  );

  final DateTime time;
  final double temperatureC;
  final int precipitationProbability;
  final double precipitationMm;
  final int weatherCode;
  final double windSpeedKmh;

  WeatherCodeInfo get info => describeWeatherCode(weatherCode);

  Map<String, dynamic> toJson() => {
    'time': time.toIso8601String(),
    'temperatureC': temperatureC,
    'precipitationProbability': precipitationProbability,
    'precipitationMm': precipitationMm,
    'weatherCode': weatherCode,
    'windSpeedKmh': windSpeedKmh,
  };
}

/// 单日气象预报。
class DailyWeather {
  const DailyWeather({
    required this.date,
    required this.weatherCode,
    required this.tempMaxC,
    required this.tempMinC,
    required this.precipitationProbabilityMax,
    required this.windSpeedMaxKmh,
  });

  factory DailyWeather.fromJson(Map<String, dynamic> json) => DailyWeather(
    date: DateTime.parse('${json['date']}'),
    weatherCode: _toInt(json['weatherCode']) ?? 0,
    tempMaxC: _toDouble(json['tempMaxC']) ?? 0,
    tempMinC: _toDouble(json['tempMinC']) ?? 0,
    precipitationProbabilityMax:
        _toInt(json['precipitationProbabilityMax']) ?? 0,
    windSpeedMaxKmh: _toDouble(json['windSpeedMaxKmh']) ?? 0,
  );

  final DateTime date;
  final int weatherCode;
  final double tempMaxC;
  final double tempMinC;
  final int precipitationProbabilityMax;
  final double windSpeedMaxKmh;

  WeatherCodeInfo get info => describeWeatherCode(weatherCode);

  Map<String, dynamic> toJson() => {
    'date': _dateKey(date),
    'weatherCode': weatherCode,
    'tempMaxC': tempMaxC,
    'tempMinC': tempMinC,
    'precipitationProbabilityMax': precipitationProbabilityMax,
    'windSpeedMaxKmh': windSpeedMaxKmh,
  };
}

/// 单个校区的完整天气快照（实时 + 逐小时 + 未来 5 天）。
class CampusWeatherSnapshot {
  const CampusWeatherSnapshot({
    required this.campus,
    required this.fetchedAt,
    required this.currentTempC,
    required this.apparentTempC,
    required this.currentWeatherCode,
    required this.currentWindSpeedKmh,
    required this.hourly,
    required this.daily,
  });

  factory CampusWeatherSnapshot.fromJson(Map<String, dynamic> json) =>
      CampusWeatherSnapshot(
        campus: CampusZone.fromId(json['campus']),
        fetchedAt: DateTime.parse('${json['fetchedAt']}'),
        currentTempC: _toDouble(json['currentTempC']) ?? 0,
        apparentTempC: _toDouble(json['apparentTempC']) ?? 0,
        currentWeatherCode: _toInt(json['currentWeatherCode']) ?? 0,
        currentWindSpeedKmh: _toDouble(json['currentWindSpeedKmh']) ?? 0,
        hourly: List.unmodifiable([
          for (final item in (json['hourly'] as List? ?? const []))
            if (item is Map)
              HourlyWeather.fromJson(Map<String, dynamic>.from(item)),
        ]),
        daily: List.unmodifiable([
          for (final item in (json['daily'] as List? ?? const []))
            if (item is Map)
              DailyWeather.fromJson(Map<String, dynamic>.from(item)),
        ]),
      );

  /// 从 Open-Meteo `/v1/forecast` 响应解析快照。
  factory CampusWeatherSnapshot.fromOpenMeteoJson(
    Map<String, dynamic> json, {
    required CampusZone campus,
    required DateTime fetchedAt,
  }) {
    final current = Map<String, dynamic>.from(
      json['current'] as Map? ?? const {},
    );
    final hourlyMap = Map<String, dynamic>.from(
      json['hourly'] as Map? ?? const {},
    );
    final hTimes = (hourlyMap['time'] as List?) ?? const [];
    final hTemps = (hourlyMap['temperature_2m'] as List?) ?? const [];
    final hProbs = (hourlyMap['precipitation_probability'] as List?) ?? const [];
    final hPrecip = (hourlyMap['precipitation'] as List?) ?? const [];
    final hCodes = (hourlyMap['weather_code'] as List?) ?? const [];
    final hWinds = (hourlyMap['wind_speed_10m'] as List?) ?? const [];
    final hourly = <HourlyWeather>[];
    for (var i = 0; i < hTimes.length; i++) {
      final parsedTime = DateTime.tryParse('${hTimes[i]}');
      if (parsedTime == null) continue;
      hourly.add(
        HourlyWeather(
          time: parsedTime,
          temperatureC: _atDouble(hTemps, i) ?? 0,
          precipitationProbability: _atInt(hProbs, i) ?? 0,
          precipitationMm: _atDouble(hPrecip, i) ?? 0,
          weatherCode: _atInt(hCodes, i) ?? 0,
          windSpeedKmh: _atDouble(hWinds, i) ?? 0,
        ),
      );
    }

    final dailyMap = Map<String, dynamic>.from(
      json['daily'] as Map? ?? const {},
    );
    final dTimes = (dailyMap['time'] as List?) ?? const [];
    final dCodes = (dailyMap['weather_code'] as List?) ?? const [];
    final dMax = (dailyMap['temperature_2m_max'] as List?) ?? const [];
    final dMin = (dailyMap['temperature_2m_min'] as List?) ?? const [];
    final dProb =
        (dailyMap['precipitation_probability_max'] as List?) ?? const [];
    final dWind = (dailyMap['wind_speed_10m_max'] as List?) ?? const [];
    final daily = <DailyWeather>[];
    for (var i = 0; i < dTimes.length; i++) {
      final parsedDate = DateTime.tryParse('${dTimes[i]}');
      if (parsedDate == null) continue;
      daily.add(
        DailyWeather(
          date: DateTime(parsedDate.year, parsedDate.month, parsedDate.day),
          weatherCode: _atInt(dCodes, i) ?? 0,
          tempMaxC: _atDouble(dMax, i) ?? 0,
          tempMinC: _atDouble(dMin, i) ?? 0,
          precipitationProbabilityMax: _atInt(dProb, i) ?? 0,
          windSpeedMaxKmh: _atDouble(dWind, i) ?? 0,
        ),
      );
    }

    return CampusWeatherSnapshot(
      campus: campus,
      fetchedAt: fetchedAt,
      currentTempC: _toDouble(current['temperature_2m']) ?? 0,
      apparentTempC:
          _toDouble(current['apparent_temperature']) ??
          _toDouble(current['temperature_2m']) ??
          0,
      currentWeatherCode: _toInt(current['weather_code']) ?? 0,
      currentWindSpeedKmh: _toDouble(current['wind_speed_10m']) ?? 0,
      hourly: List.unmodifiable(hourly),
      daily: List.unmodifiable(daily),
    );
  }

  final CampusZone campus;
  final DateTime fetchedAt;
  final double currentTempC;
  final double apparentTempC;
  final int currentWeatherCode;
  final double currentWindSpeedKmh;
  final List<HourlyWeather> hourly;
  final List<DailyWeather> daily;

  WeatherCodeInfo get currentInfo => describeWeatherCode(currentWeatherCode);

  /// 查找指定自然日的日预报。
  DailyWeather? dailyForDate(DateTime date) {
    for (final d in daily) {
      if (d.date.year == date.year &&
          d.date.month == date.month &&
          d.date.day == date.day) {
        return d;
      }
    }
    return null;
  }

  /// 返回从 [now] 起未来 [count] 个小时的逐小时预报。
  List<HourlyWeather> nextHours(DateTime now, {int count = 12}) {
    final floorHour = DateTime(now.year, now.month, now.day, now.hour);
    return [
      for (final h in hourly)
        if (!h.time.isBefore(floorHour)) h,
    ].take(count).toList();
  }

  Map<String, dynamic> toJson() => {
    'campus': campus.id,
    'fetchedAt': fetchedAt.toIso8601String(),
    'currentTempC': currentTempC,
    'apparentTempC': apparentTempC,
    'currentWeatherCode': currentWeatherCode,
    'currentWindSpeedKmh': currentWindSpeedKmh,
    'hourly': [for (final h in hourly) h.toJson()],
    'daily': [for (final d in daily) d.toJson()],
  };
}

/// 场景化出行微提示（仅在异常天气下产出；晴好常态返回 null）。
class WeatherTravelTip {
  const WeatherTravelTip({
    required this.message,
    required this.icon,
    this.isSevere = false,
  });

  final String message;
  final IconData icon;
  final bool isSevere;
}

/// 为首页「今日/明日课表」生成克制的单行异常天气出行提示；晴好天气返回 null。
///
/// 匹配规则：将每节待上课程/活动时段向前提 30 分钟覆盖出门路程；
/// 仅在降水概率 ≥ 40%、降雨/降雪天气码、大风（≥ 38 km/h）、早课低温（≤ 4°C）
/// 或跨日降温 ≥ 8°C 时产出单行提示。
WeatherTravelTip? buildTimetableWeatherTip({
  required CampusWeatherSnapshot weather,
  required DateTime now,
  required List<({DateTime start, DateTime end})> windows,
  required bool isTomorrow,
}) {
  if (windows.isEmpty) return null;
  final matchedHours = <HourlyWeather>[];
  for (final h in weather.hourly) {
    final hEnd = h.time.add(const Duration(hours: 1));
    for (final w in windows) {
      final commuteStart = w.start.subtract(const Duration(minutes: 30));
      if (h.time.isBefore(w.end) && hEnd.isAfter(commuteStart)) {
        matchedHours.add(h);
        break;
      }
    }
  }

  // 1. 优先提示降水/雷雨/降雪。
  HourlyWeather? rainHit;
  for (final h in matchedHours) {
    final info = h.info;
    if (h.precipitationProbability >= 40 ||
        info.isPrecipitation ||
        h.precipitationMm >= 0.3) {
      if (rainHit == null ||
          h.precipitationProbability > rainHit.precipitationProbability) {
        rainHit = h;
      }
    }
  }
  if (rainHit != null) {
    final info = rainHit.info;
    final label = info.isPrecipitation ? info.label : '降水';
    final prefix = isTomorrow ? '明日' : '';
    final prob = rainHit.precipitationProbability > 0
        ? '（${rainHit.precipitationProbability}%）'
        : '';
    return WeatherTravelTip(
      message: '$prefix${_hhmm(rainHit.time)}前后预计有$label$prob，记得带伞',
      icon: info.isSevere ? Icons.thunderstorm_outlined : Icons.umbrella_outlined,
      isSevere: info.isSevere,
    );
  }

  // 2. 强风提醒。
  final windy = matchedHours.where((h) => h.windSpeedKmh >= 38).toList();
  if (windy.isNotEmpty) {
    final prefix = isTomorrow ? '明日' : '今日';
    return WeatherTravelTip(
      message: '$prefix课间风力较大，出行注意防风',
      icon: Icons.air_rounded,
    );
  }

  // 3. 低温 / 早课寒潮 / 剧烈降温提醒。
  final coldest = matchedHours.isEmpty
      ? null
      : matchedHours.reduce(
          (a, b) => a.temperatureC <= b.temperatureC ? a : b,
        );
  if (coldest != null && coldest.temperatureC <= 4.0) {
    final earliest = windows
        .map((w) => w.start)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final label = isTomorrow
        ? (earliest.hour <= 9 ? '明日早课' : '明日上课时段')
        : '上课时段';
    return WeatherTravelTip(
      message: '$label气温约 ${coldest.temperatureC.round()}°C，注意添衣保暖',
      icon: Icons.thermostat_outlined,
    );
  }

  if (isTomorrow) {
    final todayDay = weather.dailyForDate(now);
    final tomorrowDay = weather.dailyForDate(now.add(const Duration(days: 1)));
    if (todayDay != null &&
        tomorrowDay != null &&
        todayDay.tempMaxC - tomorrowDay.tempMaxC >= 8.0) {
      return WeatherTravelTip(
        message:
            '明日降温明显（${tomorrowDay.tempMinC.round()}~${tomorrowDay.tempMaxC.round()}°C），注意添衣',
        icon: Icons.thermostat_outlined,
      );
    }
  }

  return null;
}

/// 为晚间「明日课表提醒」系统通知拼接克制的天气后缀；常规晴好返回 null。
String? buildNextDayReminderWeatherSuffix({
  required CampusWeatherSnapshot weather,
  required DateTime tomorrow,
}) {
  final day = weather.dailyForDate(tomorrow);
  if (day == null) return null;
  final info = day.info;
  final range = '${day.tempMinC.round()}~${day.tempMaxC.round()}°C';
  if (day.precipitationProbabilityMax >= 45 || info.isPrecipitation) {
    final label = info.isPrecipitation ? info.label : '有雨';
    return '明日$label $range，记得带伞';
  }
  if (day.windSpeedMaxKmh >= 40) {
    return '明日风大 $range，注意防风';
  }
  if (day.tempMinC <= 4.0) {
    return '明日低温 $range，注意添衣';
  }
  final today = weather.dailyForDate(tomorrow.subtract(const Duration(days: 1)));
  if (today != null && today.tempMaxC - day.tempMaxC >= 8.0) {
    return '明日降温 $range，注意添衣';
  }
  return null;
}

/// 为第二课堂活动详情时间行生成天气轻提示（仅覆盖未来 5 天内且存在雨雪/大风/极端气温时返回）。
String? buildActivityWeatherHint({
  required CampusWeatherSnapshot weather,
  required DateTime start,
  required DateTime end,
  required DateTime now,
}) {
  if (!end.isAfter(now)) return null;
  final daysAway = DateTime(start.year, start.month, start.day)
      .difference(DateTime(now.year, now.month, now.day))
      .inDays;
  if (daysAway < 0 || daysAway > 4) return null;

  // 优先按逐小时精确匹配（单日或短时活动）；否则退回活动开始日的日预报。
  final matchedHours = <HourlyWeather>[
    for (final h in weather.hourly)
      if (h.time.isBefore(end) &&
          h.time.add(const Duration(hours: 1)).isAfter(
            start.subtract(const Duration(minutes: 30)),
          ))
        h,
  ];
  if (matchedHours.isNotEmpty) {
    HourlyWeather? rainHit;
    for (final h in matchedHours) {
      if (h.precipitationProbability >= 40 ||
          h.info.isPrecipitation ||
          h.precipitationMm >= 0.3) {
        if (rainHit == null ||
            h.precipitationProbability > rainHit.precipitationProbability) {
          rainHit = h;
        }
      }
    }
    if (rainHit != null) {
      final label = rainHit.info.isPrecipitation ? rainHit.info.label : '降水';
      final prob = rainHit.precipitationProbability > 0
          ? '（${rainHit.precipitationProbability}%）'
          : '';
      return '活动时段预计有$label$prob，户外出行请备伞';
    }
    if (matchedHours.any((h) => h.windSpeedKmh >= 38)) {
      return '活动时段风力较大，户外活动注意防风';
    }
    final minT = matchedHours
        .map((h) => h.temperatureC)
        .reduce((a, b) => a < b ? a : b);
    final maxT = matchedHours
        .map((h) => h.temperatureC)
        .reduce((a, b) => a > b ? a : b);
    if (minT <= 3.0) return '活动时段偏冷（约 ${minT.round()}°C），户外请添衣';
    if (maxT >= 35.0) return '活动时段高温（约 ${maxT.round()}°C），注意防暑';
    return null;
  }

  final day = weather.dailyForDate(start);
  if (day == null) return null;
  if (day.precipitationProbabilityMax >= 45 || day.info.isPrecipitation) {
    final label = day.info.isPrecipitation ? day.info.label : '降水';
    return '活动当天预计有$label（${day.tempMinC.round()}~${day.tempMaxC.round()}°C），户外请备伞';
  }
  if (day.windSpeedMaxKmh >= 40) {
    return '活动当天风力较大，户外活动注意防风';
  }
  return null;
}

/// 为指定自然日构建桌面小组件克制版异常天气短提示；晴好天气返回 null。
({String advisory, bool severe})? buildWidgetWeatherAdvisory({
  required CampusWeatherSnapshot weather,
  required DateTime date,
  required DateTime now,
}) {
  final day = weather.dailyForDate(date);
  if (day == null) return null;
  final info = day.info;
  final isToday =
      date.year == now.year && date.month == now.month && date.day == now.day;
  final isTomorrow =
      date.year == now.add(const Duration(days: 1)).year &&
      date.month == now.add(const Duration(days: 1)).month &&
      date.day == now.add(const Duration(days: 1)).day;
  final dayPrefix = isToday
      ? '今日'
      : isTomorrow
      ? '明日'
      : '${date.month}/${date.day}';
  final range = '${day.tempMinC.round()}~${day.tempMaxC.round()}°';
  if (day.precipitationProbabilityMax >= 45 || info.isPrecipitation) {
    final label = info.isPrecipitation ? info.label : '有雨';
    return (
      advisory: '$dayPrefix$label $range · 记得带伞',
      severe: info.isSevere || day.precipitationProbabilityMax >= 75,
    );
  }
  if (day.windSpeedMaxKmh >= 40) {
    return (advisory: '$dayPrefix大风 $range · 注意防风', severe: false);
  }
  if (day.tempMinC <= 4.0) {
    return (advisory: '$dayPrefix低温 $range · 注意添衣', severe: day.tempMinC <= 0);
  }
  if (day.tempMaxC >= 35.0) {
    return (advisory: '$dayPrefix高温 $range · 注意防暑', severe: true);
  }
  final prev = weather.dailyForDate(date.subtract(const Duration(days: 1)));
  if (prev != null && prev.tempMaxC - day.tempMaxC >= 8.0) {
    return (advisory: '$dayPrefix降温 $range · 注意添衣', severe: false);
  }
  return null;
}

/// 构造下发给 Android 桌面小组件的极简天气快照（未来 5 天，零多余字段）。
Map<String, Object?> buildWidgetWeatherPayloadJson({
  required CampusWeatherSnapshot weather,
  required DateTime now,
}) {
  final days = <String, Map<String, Object?>>{};
  for (final day in weather.daily.take(5)) {
    final adv = buildWidgetWeatherAdvisory(
      weather: weather,
      date: day.date,
      now: now,
    );
    final info = day.info;
    days[_dateKey(day.date)] = {
      'label': info.label,
      'minTemp': day.tempMinC.round(),
      'maxTemp': day.tempMaxC.round(),
      'rainProb': day.precipitationProbabilityMax,
      'precip': info.isPrecipitation || day.precipitationProbabilityMax >= 45,
      'severe': adv?.severe ?? info.isSevere,
      if (adv != null) 'advisory': adv.advisory,
    };
  }
  return {
    'campus': weather.campus.shortLabel,
    'fetchedAt': weather.fetchedAt.millisecondsSinceEpoch,
    'currentTemp': weather.currentTempC.round(),
    'currentLabel': weather.currentInfo.label,
    'currentPrecip': weather.currentInfo.isPrecipitation,
    'currentSevere': weather.currentInfo.isSevere,
    'days': days,
  };
}

String _hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String _dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

double? _toDouble(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim());
  return null;
}

int? _toInt(Object? v) {
  if (v is int) return v;
  if (v is num) return v.round();
  if (v is String) return int.tryParse(v.trim());
  return null;
}

double? _atDouble(List<dynamic> list, int i) =>
    i >= 0 && i < list.length ? _toDouble(list[i]) : null;

int? _atInt(List<dynamic> list, int i) =>
    i >= 0 && i < list.length ? _toInt(list[i]) : null;
