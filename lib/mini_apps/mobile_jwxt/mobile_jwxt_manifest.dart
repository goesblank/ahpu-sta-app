import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/network/wxsmart_service_hall.dart';
import 'mobile_jwxt_page.dart';

/// 移动教务小程序的首页入口（独立模块，经微校园服务大厅免密直达）。
final mobileJwxtManifest = AppManifest(
  id: 'mobile-jwxt',
  label: '移动教务',
  color: const Color(0xFF3E6CE8),
  icon: Icons.cast_for_education_outlined,
  entry: _entry,
  onPortalBindingChanged: _onPortalBindingChanged,
);

Widget _entry(BuildContext context) => const MobileJwxtPage();

void _onPortalBindingChanged(bool bound) {
  WxsmartServiceHall.instance.clearCache();
  if (!bound) {
    unawaited(WxsmartSelectionStore.clearAll());
  }
}
