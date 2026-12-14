import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/network/wxsmart_service_hall.dart';
import 'library_seat_page.dart';

/// 图书馆座位预约小程序的首页入口（与图书馆馆藏查询拆分，经微校园服务大厅免密直达）。
final librarySeatManifest = AppManifest(
  id: 'library-seat',
  label: '座位预约',
  color: const Color(0xFF00897B),
  icon: Icons.event_seat_outlined,
  entry: _entry,
  onPortalBindingChanged: _onPortalBindingChanged,
);

Widget _entry(BuildContext context) => const LibrarySeatPage();

void _onPortalBindingChanged(bool bound) {
  WxsmartServiceHall.instance.clearCache();
  if (!bound) {
    unawaited(WxsmartSelectionStore.clearAll());
  }
}
