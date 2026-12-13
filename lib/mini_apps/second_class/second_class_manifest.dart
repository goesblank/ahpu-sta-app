import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/config/campus_config.dart';

/// 安徽工程大学第二课堂小程序入口。
///
/// 通过统一身份认证 CAS 单点直达安工程第二课堂系统（公网直连可达）。
final secondClassManifest = AppManifest(
  id: 'second-class',
  label: '第二课堂',
  color: const Color(0xFFFF6B35),
  icon: Icons.school_outlined,
  url: 'http://${CampusHosts.secondClass}/login_ahpu.jsp',
  requiresPortal: true,
  useCampusVpn: false,
);
