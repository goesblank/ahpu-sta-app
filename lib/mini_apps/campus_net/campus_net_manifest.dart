import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import 'campus_net_page.dart';

/// 安徽工程大学「一键连接校园网」小程序入口。
final campusNetManifest = AppManifest(
  id: 'campus-net',
  label: '校园网',
  color: const Color(0xFF009688),
  icon: Icons.wifi_rounded,
  entry: (_) => const CampusNetPage(),
);
