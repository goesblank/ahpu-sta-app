import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/config/campus_config.dart';

/// 安徽工程大学第二课堂小程序入口（替代原南信大 PU / 双创 / 劳动独立模块）。
///
/// 首期通过通用 H5 承载页复用统一身份认证与 WebVPN；完成二课接口抓包后，
/// 可无缝替换为原生 `SecondClassPage` 与学习页学分卡片。
final secondClassManifest = AppManifest(
  id: 'second-class',
  label: '第二课堂',
  color: const Color(0xFFFF6B35),
  icon: Icons.school_outlined,
  url: 'https://${CampusHosts.secondClass}/',
  requiresPortal: true,
  useCampusVpn: true,
);
