import 'package:flutter/material.dart';

import '../../core/network/wxsmart_service_hall.dart';
import '../../core/ui/campus_portal_webview_page.dart';

/// 安徽工程大学「图书馆座位预约」独立小程序页面。
///
/// 与原生 OPAC 馆藏查询模块独立拆分，经微校园服务大厅（`wxsmart`）统一门户免密直达，
/// 校内直连、校外自动经 Enlink WebVPN `:10443` 透明代理。
class LibrarySeatPage extends StatelessWidget {
  const LibrarySeatPage({super.key, this.serviceHall});

  /// 可选注入服务大厅客户端（供测试覆盖）。
  final WxsmartServiceHall? serviceHall;

  @override
  Widget build(BuildContext context) {
    return CampusPortalWebViewPage(
      title: '图书馆座位预约',
      preset: WxsmartAppPreset.librarySeat,
      diagnosticsScope: 'library_seat.web',
      guideIcon: Icons.event_seat_outlined,
      guideMessage: '绑定安工程统一门户后，可自动免密进入图书馆座位预约系统',
      serviceHall: serviceHall,
    );
  }
}
