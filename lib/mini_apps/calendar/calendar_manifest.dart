import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import 'calendar_page.dart';

/// 校历与作息表小程序入口。
const calendarManifest = AppManifest(
  id: 'calendar',
  label: '校历',
  color: Color(0xFF2B6CB0),
  icon: Icons.calendar_month_outlined,
  entry: _entry,
);

Widget _entry(BuildContext context) => const CalendarPage();
