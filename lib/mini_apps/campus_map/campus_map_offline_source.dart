import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle;

import 'campus_map_api.dart';
import 'campus_map_data.dart';
import 'campus_map_source.dart';

/// 双校区离线清单与路网资源路径。
const String kOfflineCampusCatalogAsset = 'assets/map/ahpu_campuses.json';

/// 离线道路节点与邻接边。
class _RoadEdge {
  const _RoadEdge({
    required this.to,
    required this.meters,
    required this.roadName,
  });

  final int to;
  final double meters;
  final String roadName;
}

class _RoadGraph {
  const _RoadGraph({required this.nodes, required this.adj});

  final List<GeoPoint> nodes;
  final List<List<_RoadEdge>> adj;

  static _RoadGraph parse(Map<String, dynamic> json) {
    final rawNodes = json['nodes'] as List? ?? const [];
    final nodes = <GeoPoint>[
      for (final item in rawNodes)
        if (item is List &&
            item.length >= 2 &&
            item[0] is num &&
            item[1] is num)
          GeoPoint(
            longitude: (item[0] as num).toDouble(),
            latitude: (item[1] as num).toDouble(),
          ),
    ];
    final adj = List<List<_RoadEdge>>.generate(nodes.length, (_) => []);
    final rawEdges = json['edges'] as List? ?? const [];
    for (final item in rawEdges) {
      if (item is! List || item.length < 3) continue;
      final u = (item[0] as num?)?.toInt();
      final v = (item[1] as num?)?.toInt();
      final meters = (item[2] as num?)?.toDouble();
      final name = item.length >= 4 && item[3] is String
          ? (item[3] as String).trim()
          : '校园道路';
      if (u == null ||
          v == null ||
          meters == null ||
          u < 0 ||
          v < 0 ||
          u >= nodes.length ||
          v >= nodes.length) {
        continue;
      }
      adj[u].add(_RoadEdge(to: v, meters: meters, roadName: name));
      adj[v].add(_RoadEdge(to: u, meters: meters, roadName: name));
    }
    return _RoadGraph(nodes: nodes, adj: adj);
  }

  /// 找到离给定坐标最近的路网节点编号；路网为空时返回 null。
  int? nearestNode(GeoPoint point) {
    if (nodes.isEmpty) return null;
    var bestIdx = 0;
    var bestDist = metersBetween(nodes[0], point);
    for (var i = 1; i < nodes.length; i++) {
      final d = metersBetween(nodes[i], point);
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  /// Dijkstra 最短路：返回经过的节点序号与各段路名；不可达时返回 null。
  ({List<int> nodePath, List<String> roadNames, double distanceM})?
  shortestPath(int start, int goal) {
    final n = nodes.length;
    if (start < 0 || goal < 0 || start >= n || goal >= n) return null;
    if (start == goal) {
      return (nodePath: [start], roadNames: const [], distanceM: 0.0);
    }
    final dist = List<double>.filled(n, double.infinity);
    final prev = List<int>.filled(n, -1);
    final prevRoad = List<String?>.filled(n, null);
    final visited = List<bool>.filled(n, false);
    dist[start] = 0;

    for (var step = 0; step < n; step++) {
      var u = -1;
      var best = double.infinity;
      for (var i = 0; i < n; i++) {
        if (!visited[i] && dist[i] < best) {
          best = dist[i];
          u = i;
        }
      }
      if (u == -1 || u == goal) break;
      visited[u] = true;
      for (final edge in adj[u]) {
        if (visited[edge.to]) continue;
        final nd = dist[u] + edge.meters;
        if (nd < dist[edge.to]) {
          dist[edge.to] = nd;
          prev[edge.to] = u;
          prevRoad[edge.to] = edge.roadName;
        }
      }
    }
    if (!dist[goal].isFinite) return null;

    final path = <int>[];
    final roads = <String>[];
    var cur = goal;
    while (cur != -1) {
      path.add(cur);
      if (prevRoad[cur] != null) roads.add(prevRoad[cur]!);
      cur = prev[cur];
    }
    return (
      nodePath: path.reversed.toList(growable: false),
      roadNames: roads.reversed.toList(growable: false),
      distanceM: dist[goal],
    );
  }
}

/// 安徽工程大学双校区（校本部 + 国际工程师学院）离线地图数据源。
///
/// 完全基于打包在 `assets/map/` 下的 GeoJSON、POI 清单与路网图运行，
/// 无需后端服务器或联网即可完成双校区浏览、搜索、3D 拉伸与同校区步行路线规划。
class OfflineCampusMapSource implements CampusMapSource, CampusMapRemoteSource {
  OfflineCampusMapSource({Future<String> Function(String key)? loadAsset})
    : _loadAsset = loadAsset ?? rootBundle.loadString;

  final Future<String> Function(String key) _loadAsset;

  CampusMapSnapshot? _cached;
  List<CampusRegion> _campuses = const [];
  final Map<String, CampusPlace> _placesById = {};
  final Map<String, _RoadGraph> _roadGraphs = {};

  @override
  bool get isConfigured => true;

  /// 按当前明暗主题为离线底图样式 JSON 切换配色；浅色模式或远端样式地址原样返回。
  static String applyThemeToStyle(String style, {required bool isDark}) {
    if (!isDark) return style;
    final trimmed = style.trimLeft();
    if (!trimmed.startsWith('{')) return style;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return style;
      final styleMap = Map<String, dynamic>.from(decoded);
      final sources = styleMap['sources'];
      if (sources is! Map || !sources.containsKey('campus_base')) return style;
      final rawLayers = styleMap['layers'];
      if (rawLayers is! List) return style;

      final darkPaints = <String, Map<String, Object>>{
        'background': {'background-color': '#141920'},
        'campus-parcel': {
          'fill-color': '#1A241E',
          'fill-outline-color': '#2F4535',
        },
        'campus-green': {
          'fill-color': [
            'match',
            ['get', 'green_role'],
            'grove',
            '#213B28',
            '#1F3325',
          ],
          'fill-outline-color': '#2D4B35',
          'fill-opacity': 0.9,
        },
        'campus-square': {
          'fill-color': '#262B33',
          'fill-outline-color': '#39414D',
        },
        'campus-water': {
          'fill-color': '#1A4261',
          'fill-outline-color': '#265E8A',
        },
        'campus-water-shore': {'line-color': '#2A6B9C'},
        'campus-sports-outer': {
          'fill-color': '#7A3E32',
          'fill-outline-color': '#9C5243',
        },
        'campus-sports-inner': {
          'fill-color': '#275933',
          'fill-outline-color': '#5C8F66',
        },
        'campus-sports-court': {
          'fill-color': '#2A557A',
          'fill-outline-color': '#5B87AD',
        },
        'campus-bridge': {
          'fill-color': '#3B424E',
          'fill-outline-color': '#5A6475',
        },
        'campus-road-path-casing': {'line-color': '#232A33'},
        'campus-road-path': {'line-color': '#323B47'},
        'campus-road-campus-casing': {'line-color': '#1F252E'},
        'campus-road-campus': {'line-color': '#3A4454'},
        'campus-road-major-casing': {'line-color': '#594426'},
        'campus-road-major': {'line-color': '#7A5E34'},
        'campus-building-shadow': {
          'fill-color': '#070A0E',
          'fill-opacity': 0.42,
        },
        'campus-building-fill': {
          'fill-color': [
            'match',
            ['get', 'building_type'],
            'library',
            '#3B5E94',
            'teaching',
            '#4A6E9E',
            'lab',
            '#366E6B',
            'canteen',
            '#8F5E38',
            'dormitory',
            '#845249',
            'sports',
            '#376E5A',
            'office',
            '#5B548C',
            'commercial',
            '#876E3D',
            '#4B5360',
          ],
          'fill-outline-color': '#8E99A8',
        },
        'campus-parcel-outline': {'line-color': '#466E4E'},
      };

      final updatedLayers = <Object?>[];
      for (final item in rawLayers) {
        if (item is! Map) {
          updatedLayers.add(item);
          continue;
        }
        final layer = Map<String, dynamic>.from(item);
        final override = darkPaints[layer['id']];
        if (override != null) {
          final paint = Map<String, dynamic>.from(
            layer['paint'] as Map? ?? const {},
          )..addAll(override);
          layer['paint'] = paint;
        }
        updatedLayers.add(layer);
      }
      styleMap['layers'] = updatedLayers;
      return jsonEncode(styleMap);
    } catch (_) {
      return style;
    }
  }

  @override
  Future<CampusMapSnapshot> loadCampus() async {
    if (_cached != null) return _cached!;

    final results = await Future.wait([
      _loadAsset(kOfflineCampusCatalogAsset),
      _loadAsset(kCampusBundledStyle),
    ]);
    final catalogRaw = results[0];
    final styleRaw = results[1];
    final catalogHead = jsonDecode(catalogRaw) as Map<String, dynamic>;
    final rawCampuses = <CampusRegion>[
      for (final item in (catalogHead['campuses'] as List? ?? const []))
        if (item is Map)
          CampusRegion.fromJson(Map<String, dynamic>.from(item)),
    ];
    final geoAssets = <String, String>{};
    final geoLoads = <Future<void>>[];
    for (final campus in rawCampuses) {
      final asset = campus.geoJsonAsset;
      if (asset != null && asset.isNotEmpty && !geoAssets.containsKey(asset)) {
        geoAssets[asset] = '';
        geoLoads.add(
          _loadAsset(asset).then((raw) => geoAssets[asset] = raw),
        );
      }
    }
    await Future.wait(geoLoads);

    final built = await compute(
      _buildOfflineMapBundle,
      _OfflineBuildInput(
        catalogRaw: catalogRaw,
        styleRaw: styleRaw,
        geoAssets: geoAssets,
      ),
    );
    _campuses = built.campuses;
    _placesById
      ..clear()
      ..addAll(built.placesById);
    _roadGraphs
      ..clear()
      ..addAll(built.roadGraphs);
    _cached = built.snapshot;
    return built.snapshot;
  }

  @override
  Future<CampusFloorSnapshot> loadFloor(
    String buildingId,
    String floorId,
  ) async => const CampusFloorSnapshot();

  @override
  Future<CampusPlace> loadPlace(CampusPlace place) async {
    if (_cached == null) await loadCampus();
    return _placesById[place.id] ?? place;
  }

  @override
  Future<List<CampusPlace>> searchPlaces(String query) async {
    final snapshot = await loadCampus();
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return snapshot.places;
    return [
      for (final place in snapshot.places)
        if (place.name.toLowerCase().contains(q) ||
            place.subtitle.toLowerCase().contains(q) ||
            place.description.toLowerCase().contains(q))
          place,
    ];
  }

  @override
  Future<CampusRouteResult?> planRoute(CampusRouteRequest request) async {
    await loadCampus();

    final destPlace = _placesById[request.destinationPlaceId];
    final destPoint = destPlace?.entrance ?? destPlace?.center;
    if (destPlace == null || destPoint == null || !destPoint.isValid) {
      throw const CampusMapApiException('目的地缺少位置信息，暂时无法规划路线');
    }

    GeoPoint? originPoint = request.originPoint;
    CampusPlace? originPlace;
    if (originPoint == null && request.originPlaceId != null) {
      originPlace = _placesById[request.originPlaceId!];
      originPoint = originPlace?.entrance ?? originPlace?.center;
    }
    if (originPoint == null || !originPoint.isValid) {
      throw const CampusMapApiException('起点缺少位置信息，请重新选择起点');
    }

    final originCampus =
        originPlace?.campusId ?? _nearestCampusId(originPoint);
    final destCampus = destPlace.campusId ?? _nearestCampusId(destPoint);

    final directMeters = metersBetween(originPoint, destPoint);
    if (originCampus != null &&
        destCampus != null &&
        originCampus != destCampus &&
        directMeters > 1500) {
      final km = (directMeters / 1000).toStringAsFixed(1);
      throw CampusMapApiException(
        '两校区直线相距约 $km 公里，暂不支持跨校区步行规划，建议乘公交或轨道交通 2 号线（梦溪路站）往返',
      );
    }

    final graph = destCampus == null ? null : _roadGraphs[destCampus];
    final coordinates = <List<double>>[
      [originPoint.longitude, originPoint.latitude],
    ];
    final instructions = <String>[];
    var totalMeters = 0.0;

    if (graph != null && graph.nodes.isNotEmpty) {
      final startNode = graph.nearestNode(originPoint);
      final endNode = graph.nearestNode(destPoint);
      final solved = (startNode != null && endNode != null)
          ? graph.shortestPath(startNode, endNode)
          : null;
      if (solved != null && solved.nodePath.isNotEmpty) {
        final firstPt = graph.nodes[solved.nodePath.first];
        if (metersBetween(originPoint, firstPt) > 4) {
          coordinates.add([firstPt.longitude, firstPt.latitude]);
          totalMeters += metersBetween(originPoint, firstPt);
        }
        String? lastRoad;
        for (var i = 1; i < solved.nodePath.length; i++) {
          final prevPt = graph.nodes[solved.nodePath[i - 1]];
          final curPt = graph.nodes[solved.nodePath[i]];
          coordinates.add([curPt.longitude, curPt.latitude]);
          totalMeters += metersBetween(prevPt, curPt);
          final road = i - 1 < solved.roadNames.length
              ? solved.roadNames[i - 1]
              : '校园道路';
          if (road.isNotEmpty && road != lastRoad) {
            instructions.add('沿$road步行');
            lastRoad = road;
          }
        }
        final lastPt = graph.nodes[solved.nodePath.last];
        if (metersBetween(lastPt, destPoint) > 4) {
          coordinates.add([destPoint.longitude, destPoint.latitude]);
          totalMeters += metersBetween(lastPt, destPoint);
        }
      }
    }

    if (coordinates.length < 2) {
      coordinates.add([destPoint.longitude, destPoint.latitude]);
      totalMeters = max(1.0, directMeters);
      instructions.add('沿校园道路前往${destPlace.name}');
    }
    instructions.add('到达${destPlace.name}');

    final rounded = totalMeters.round();
    final summary = rounded >= 1000
        ? '全程约 ${(totalMeters / 1000).toStringAsFixed(1)} 公里'
        : '全程约 $rounded 米';

    return CampusRouteResult(
      geoJson: {
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'properties': const {'type': 'outdoor'},
            'geometry': {'type': 'LineString', 'coordinates': coordinates},
          },
        ],
      },
      instructions: instructions,
      summary: summary,
    );
  }

  String? _nearestCampusId(GeoPoint point) {
    if (_campuses.isEmpty) return null;
    CampusRegion best = _campuses.first;
    var bestDist = metersBetween(best.center, point);
    for (var i = 1; i < _campuses.length; i++) {
      final d = metersBetween(_campuses[i].center, point);
      if (d < bestDist) {
        bestDist = d;
        best = _campuses[i];
      }
    }
    return best.id;
  }

  @override
  Future<Map<String, dynamic>> locateWifi(
    List<Map<String, dynamic>> observations,
  ) async => const {};

  @override
  Future<Map<String, dynamic>> loadFingerprints({
    String? buildingId,
    String? floorId,
  }) async => const {};

  @override
  Future<Map<String, dynamic>> submitFingerprint(
    Map<String, dynamic> sample, {
    String? collectToken,
  }) async => const {};
}

class _OfflineBuildInput {
  const _OfflineBuildInput({
    required this.catalogRaw,
    required this.styleRaw,
    required this.geoAssets,
  });

  final String catalogRaw;
  final String styleRaw;
  final Map<String, String> geoAssets;
}

class _OfflineBuildResult {
  const _OfflineBuildResult({
    required this.campuses,
    required this.placesById,
    required this.roadGraphs,
    required this.snapshot,
  });

  final List<CampusRegion> campuses;
  final Map<String, CampusPlace> placesById;
  final Map<String, _RoadGraph> roadGraphs;
  final CampusMapSnapshot snapshot;
}

_OfflineBuildResult _buildOfflineMapBundle(_OfflineBuildInput input) {
  final catalog = jsonDecode(input.catalogRaw) as Map<String, dynamic>;

  final campuses = <CampusRegion>[
    for (final item in (catalog['campuses'] as List? ?? const []))
      if (item is Map)
        CampusRegion.fromJson(Map<String, dynamic>.from(item)),
  ];

  final places = <CampusPlace>[];
  final placesById = <String, CampusPlace>{};
  for (final raw in (catalog['places'] as List? ?? const [])) {
    if (raw is! Map) continue;
    final place = CampusPlace.fromJson(Map<String, dynamic>.from(raw));
    places.add(place);
    placesById[place.id] = place;
  }

  final roadGraphs = <String, _RoadGraph>{};
  final rawGraphs = catalog['roadGraphs'];
  if (rawGraphs is Map) {
    for (final entry in rawGraphs.entries) {
      if (entry.value is Map) {
        roadGraphs[entry.key.toString()] = _RoadGraph.parse(
          Map<String, dynamic>.from(entry.value as Map),
        );
      }
    }
  }

  final baseFeatures = <Map<String, dynamic>>[];
  final buildingFeatures = <Map<String, dynamic>>[];
  final clickableFeatures = <Map<String, dynamic>>[];

  for (final campus in campuses) {
    final asset = campus.geoJsonAsset;
    if (asset == null || asset.isEmpty) continue;
    final geoRaw = input.geoAssets[asset];
    if (geoRaw == null || geoRaw.isEmpty) continue;
    final geo = jsonDecode(geoRaw) as Map<String, dynamic>;
    for (final item in (geo['features'] as List? ?? const [])) {
      if (item is! Map) continue;
      final feature = Map<String, dynamic>.from(item);
      final props = Map<String, dynamic>.from(
        feature['properties'] as Map? ?? const {},
      );
      final layer = props['layer'] as String? ?? '';
      if (layer != 'feature_hit') {
        baseFeatures.add(feature);
      }
      if (props['building_id'] is String &&
          (props['building_id'] as String).isNotEmpty) {
        buildingFeatures.add(feature);
      }
      if (props['feature_id'] is num) {
        clickableFeatures.add(feature);
      }
    }
  }

  final style = Map<String, dynamic>.from(
    jsonDecode(input.styleRaw) as Map<String, dynamic>,
  );
  final sources = Map<String, dynamic>.from(
    style['sources'] as Map? ?? const {},
  );
  sources['campus_base'] = {
    'type': 'geojson',
    'data': {'type': 'FeatureCollection', 'features': baseFeatures},
  };
  style['sources'] = sources;
  if (campuses.isNotEmpty) {
    final initial = campuses.first;
    style['center'] = [initial.center.longitude, initial.center.latitude];
    style['zoom'] = initial.zoom;
  }

  final snapshot = CampusMapSnapshot(
    places: List.unmodifiable(places),
    campuses: List.unmodifiable(campuses),
    buildingGeoJson: {
      'type': 'FeatureCollection',
      'features': buildingFeatures,
    },
    featuresGeoJson: {
      'type': 'FeatureCollection',
      'features': clickableFeatures,
    },
    styleString: jsonEncode(style),
    attribution: catalog['attribution'] as String?,
    bounds: campuses.isEmpty ? null : campuses.first.bounds,
  );

  return _OfflineBuildResult(
    campuses: campuses,
    placesById: placesById,
    roadGraphs: roadGraphs,
    snapshot: snapshot,
  );
}
