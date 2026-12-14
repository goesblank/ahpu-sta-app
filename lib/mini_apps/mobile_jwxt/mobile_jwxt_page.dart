import 'package:flutter/material.dart';

import '../../core/network/wxsmart_service_hall.dart';
import '../../core/ui/campus_portal_webview_page.dart';

/// 安徽工程大学「移动教务」独立小程序页面。
///
/// 通过微校园服务大厅（`wxsmart`）统一身份认证自动免密获取移动教务真实入口，
/// 校内直连、校外经 Enlink WebVPN `:10443` 透明代理，支持空教室查询、移动课表等能力。
class MobileJwxtPage extends StatelessWidget {
  const MobileJwxtPage({super.key, this.serviceHall});

  /// 可选注入服务大厅客户端（供测试覆盖）。
  final WxsmartServiceHall? serviceHall;

  @override
  Widget build(BuildContext context) {
    return CampusPortalWebViewPage(
      title: '移动教务',
      preset: WxsmartAppPreset.mobileJwxt,
      diagnosticsScope: 'mobile_jwxt.web',
      guideIcon: Icons.cast_for_education_outlined,
      guideMessage: '绑定安工程统一门户后，可自动免密进入移动教务查询空教室与教务信息',
      serviceHall: serviceHall,
    );
  }
}
