import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import 'free_classroom_mobile_page.dart';
import 'free_classroom_widgets.dart';

/// 空教室小程序：通过安工程移动教务（校内直连 / 校外 WebVPN）提供空教室查询。
const freeClassroomManifest = AppManifest(
  id: 'free-classroom',
  label: '空教室',
  color: kClassroomColor,
  icon: Icons.meeting_room_outlined,
  entry: _entry,
);

Widget _entry(BuildContext context) => const FreeClassroomMobilePage();
