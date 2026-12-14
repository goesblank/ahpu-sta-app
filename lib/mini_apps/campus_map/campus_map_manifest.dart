import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/config/campus_config.dart';
import 'campus_map_api.dart';
import 'campus_map_offline_source.dart';
import 'campus_map_page.dart';
import 'campus_map_source.dart';

const campusMapManifest = AppManifest(
  id: 'campus-map',
  label: '校园地图',
  color: Color(0xFF00B578),
  icon: Icons.map,
  entry: _campusMapEntry,
);

Widget _campusMapEntry(BuildContext context) => const _ConnectedCampusMap();

class _ConnectedCampusMap extends StatefulWidget {
  const _ConnectedCampusMap();
  @override
  State<_ConnectedCampusMap> createState() => _ConnectedCampusMapState();
}

class _ConnectedCampusMapState extends State<_ConnectedCampusMap> {
  static const _runtimeBaseUrl = String.fromEnvironment('CAMPUS_API_BASE_URL');

  CampusMapApi? _remoteApi;
  late final CampusMapSource _source = _createSource();

  CampusMapSource _createSource() {
    if (_runtimeBaseUrl.isNotEmpty || kCampusMapBaseUrl.isNotEmpty) {
      final api = CampusMapApi();
      _remoteApi = api;
      return api;
    }
    return OfflineCampusMapSource();
  }

  @override
  void dispose() {
    _remoteApi?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CampusMapPage(source: _source);
}
