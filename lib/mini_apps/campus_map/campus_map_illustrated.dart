import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/colors.dart';
import 'campus_map_data.dart';

/// 双校区手绘导览底图配置（图像资源、宽高比与归一化热区坐标）。
class IllustratedCampusSpec {
  const IllustratedCampusSpec({
    required this.campusId,
    required this.assetPath,
    required this.imageWidth,
    required this.imageHeight,
    required this.anchors,
  });

  final String campusId;
  final String assetPath;
  final double imageWidth;
  final double imageHeight;

  /// `place.id -> Offset(x, y)`，坐标归一化在 `[0.0, 1.0]`，锚定在手绘建筑中心。
  final Map<String, Offset> anchors;

  double get aspectRatio => imageWidth / imageHeight;

  /// 校本部手绘校园地图（原图 4096 × 2896）。
  static const main = IllustratedCampusSpec(
    campusId: 'main',
    assetPath: 'assets/map/ahpu_main_illustrated.jpg',
    imageWidth: 4096,
    imageHeight: 2896,
    anchors: {
      // 校门与南侧沿北京中路
      'feature:1008': Offset(0.378, 0.820), // 校本部大门（绿38）
      'feature:1009': Offset(0.148, 0.844), // 南二门（绿31）
      'feature:1011': Offset(0.184, 0.878), // 北京中路人行天桥（绿34）
      'feature:1016': Offset(0.378, 0.865), // 安工程南门公交站（正南门外）
      'main-bank': Offset(0.184, 0.838), // 校内银行网点（绿1）
      'main-adpark': Offset(0.546, 0.715), // 国家广告产业园（绿27）
      // 教学与科研（西区 / 中区）
      'main-t01': Offset(0.318, 0.685), // 1号教学楼（橙1）
      'main-t02': Offset(0.425, 0.655), // 2号教学楼（橙2）
      'main-t03': Offset(0.406, 0.592), // 3号教学楼（橙3）
      'main-t04': Offset(0.450, 0.748), // 4号教学楼（橙4）
      'main-lab-hum': Offset(0.299, 0.752), // 人文与马克思主义学院楼（橙21）
      'main-lib': Offset(0.338, 0.742), // 图书馆（橙16）
      'main-hall-acad': Offset(0.346, 0.552), // 学术报告厅（橙14）
      'main-lab-chem': Offset(0.296, 0.560), // 化学与环境工程学院楼（橙13/15）
      'main-lab-bio': Offset(0.350, 0.507), // 生物与食品工程学院楼（橙12）
      'feature:1006': Offset(0.483, 0.580), // 六艺柱（绿26）
      'main-b02': Offset(0.560, 0.612), // B座（橙B）
      'main-b03': Offset(0.585, 0.538), // C座教学楼（橙C）
      'main-b04': Offset(0.587, 0.462), // D座教学楼（橙D）
      'main-inc': Offset(0.100, 0.762), // 创业孵化基地（橙18）
      // 湖泊、体育场、场馆与活动中心
      'feature:1005': Offset(0.135, 0.445), // 校内景观湖（镜湖）
      'feature:1001': Offset(0.394, 0.431), // 第一田径场（绿17）
      'feature:1002': Offset(0.481, 0.293), // 第二田径场（绿19）
      'feature:1003': Offset(0.390, 0.350), // 中区篮球场（绿16）
      'main-indoor': Offset(0.492, 0.441), // 风雨操场（绿23）
      'main-gym': Offset(0.552, 0.363), // 校本部体育馆（绿22）
      'main-act': Offset(0.571, 0.191), // 师生活动中心（绿21）
      'main-act-old': Offset(0.272, 0.478), // 师生活动中心在建/南侧馆（橙19）
      'feature:1007': Offset(0.456, 0.220), // 水杉营地（绿18）
      // 食堂、生活服务与北区校门
      'main-hosp': Offset(0.171, 0.722), // 校医院（绿3）
      'main-kinder': Offset(0.248, 0.550), // 附属幼儿园（绿7）
      'main-c02': Offset(0.269, 0.400), // 第二食堂（绿10）
      'main-c03': Offset(0.315, 0.245), // 第三食堂（绿12 西翼）
      'main-c04': Offset(0.335, 0.238), // 第四食堂（绿12 东翼）
      'main-express': Offset(0.493, 0.118), // 快递站（绿20）
      'feature:1012': Offset(0.312, 0.172), // 小北门（绿32）
      'feature:1017': Offset(0.495, 0.084), // 神山路 / 北门公交站
      // 女生宿舍（粉1–粉11，严格对应原图粉色圆圈）
      'main-df01': Offset(0.218, 0.368),
      'main-df02': Offset(0.216, 0.330),
      'main-df03': Offset(0.216, 0.298),
      'main-df04': Offset(0.216, 0.265),
      'main-df05': Offset(0.216, 0.235),
      'main-df06': Offset(0.278, 0.372),
      'main-df07': Offset(0.234, 0.412),
      'main-df08': Offset(0.278, 0.310),
      'main-df09': Offset(0.332, 0.320),
      'main-df10': Offset(0.332, 0.355),
      'main-df11': Offset(0.278, 0.268),
      // 西区与北区男生及研究生宿舍（蓝1、蓝11–16、紫1–2）
      'main-d01': Offset(0.332, 0.455),
      'main-d11': Offset(0.352, 0.178),
      'main-d12': Offset(0.402, 0.153),
      'main-d13': Offset(0.449, 0.133),
      'main-d14': Offset(0.350, 0.135),
      'main-d15': Offset(0.397, 0.116),
      'main-d16': Offset(0.442, 0.094),
      'main-dg01': Offset(0.278, 0.224),
      'main-dg02': Offset(0.278, 0.191),
      // 校本部东区（鸠江北路以东）
      'feature:1014': Offset(0.652, 0.295), // 东区西门 / 过街通道东口
      'main-t05': Offset(0.768, 0.348), // 5号教学楼（橙5）
      'main-t06': Offset(0.695, 0.248), // 6号教学楼（橙6）
      'main-t07': Offset(0.758, 0.193), // 7号教学楼（橙7）
      'main-t08': Offset(0.746, 0.146), // 8号教学楼（橙8）
      'main-t09': Offset(0.692, 0.175), // 9号教学楼（橙9）
      'main-lab-eng': Offset(0.864, 0.446), // 工程训练中心（橙20）
      'main-lab-des': Offset(0.841, 0.174), // 设计学院综合实验室（橙10）
      'main-c05': Offset(0.838, 0.113), // 第五食堂（绿28）
      'main-market-e': Offset(0.844, 0.199), // 东区超市（绿29）
      'feature:1004': Offset(0.918, 0.292), // 东区篮球场
      'feature:1013': Offset(0.928, 0.155), // 大北门（绿33）
      'feature:1015': Offset(0.948, 0.268), // 云从路东侧通道
      'main-dg03': Offset(0.677, 0.094), // 紫3
      'main-dg04': Offset(0.680, 0.131), // 紫4
      'main-dg05': Offset(0.830, 0.088), // 研究生宿舍（北）
      'main-dg06': Offset(0.858, 0.259), // 研究生宿舍（中东）
      'main-d17': Offset(0.739, 0.096), // 蓝17
      'main-d18': Offset(0.742, 0.130), // 蓝18
      'main-d19': Offset(0.896, 0.089), // 蓝19
      'main-d20': Offset(0.898, 0.132), // 蓝20
      'main-d21': Offset(0.904, 0.180), // 蓝21
      'main-d22': Offset(0.908, 0.228), // 蓝22
      'main-d25': Offset(0.920, 0.328), // 蓝25
    },
  );

  /// 国际工程师学院校区手绘校园地图（原图裁除海报外框后 1230 × 1456）。
  static const iec = IllustratedCampusSpec(
    campusId: 'iec',
    assetPath: 'assets/map/ahpu_iec_illustrated.jpg',
    imageWidth: 1230,
    imageHeight: 1456,
    anchors: {
      'feature:2010': Offset(0.540, 0.045), // 北校门
      'feature:2011': Offset(0.256, 0.204), // 田径体育场
      'iec-b21': Offset(0.170, 0.204), // 体育场看台
      'iec-b22': Offset(0.440, 0.142), // 风雨操场
      'iec-b04': Offset(0.398, 0.254), // 北篮球场
      'iec-b23': Offset(0.546, 0.175), // 北苑餐厅
      'iec-b14': Offset(0.683, 0.122), // 学生书院7-8号楼
      'iec-b13': Offset(0.683, 0.202), // 学生书院7-7号楼
      'iec-b12': Offset(0.683, 0.277), // 学生书院7-6号楼
      'iec-b03': Offset(0.813, 0.116), // 协同创新中心
      'iec-b15': Offset(0.824, 0.230), // 学生书院7-9号楼
      'feature:2015': Offset(0.524, 0.330), // 正心桥
      'feature:2014': Offset(0.414, 0.392), // 梦溪旭日
      'feature:2008': Offset(0.440, 0.460), // 梦溪湖
      'iec-b10': Offset(0.556, 0.394), // 学生书院7-4号楼
      'iec-b09': Offset(0.546, 0.476), // 学生书院7-3号楼
      'iec-b11': Offset(0.687, 0.373), // 学生书院7-5号楼
      'iec-b08': Offset(0.687, 0.451), // 学生书院7-2号楼
      'iec-b07': Offset(0.687, 0.528), // 学生书院7-1号楼
      'iec-b24': Offset(0.826, 0.508), // 南苑餐厅 · 师生活动中心
      'iec-b05': Offset(0.540, 0.586), // 图文信息中心
      'feature:2013': Offset(0.615, 0.622), // 师生服务中心
      'iec-b06': Offset(0.694, 0.624), // 学习中心
      'feature:2001': Offset(0.895, 0.630), // 东校门
      'feature:2012': Offset(0.255, 0.460), // 西篮球场
      'iec-b25': Offset(0.244, 0.519), // 工程实训中心-3
      'iec-b19': Offset(0.225, 0.639), // 工程实训中心-2
      'iec-b18': Offset(0.322, 0.586), // 工程实训中心-1
      'iec-b17': Offset(0.322, 0.633), // 电气工程学院实验楼
      'iec-b16': Offset(0.315, 0.720), // 机械工程学院 · 人工智能学院
      'iec-b01': Offset(0.672, 0.770), // 电气工程学院
      'iec-b02': Offset(0.822, 0.754), // 创业孵化中心
      'feature:2002': Offset(0.540, 0.855), // 南校门
      'feature:2009': Offset(0.720, 0.934), // 轻轨2号线 · 梦溪路站
    },
  );

  static IllustratedCampusSpec? forCampus(String? campusId) => switch (campusId) {
    'main' => main,
    'iec' => iec,
    _ => null,
  };
}

/// 可交互的高清手绘校园地图画布：
/// 支持双指缩放、双击放大/复原、精准建筑热区点击、分类高亮与搜索结果平滑聚焦，
/// 深色模式下自动施加柔光护眼滤镜。
class CampusMapIllustratedView extends StatefulWidget {
  const CampusMapIllustratedView({
    super.key,
    required this.campusId,
    required this.places,
    required this.selectedPlace,
    required this.markerPlaces,
    required this.category,
    required this.viewportInsets,
    required this.resetToken,
    required this.zoomDelta,
    required this.onPlaceSelected,
    required this.onBackgroundTap,
  });

  final String campusId;
  final List<CampusPlace> places;
  final CampusPlace? selectedPlace;
  final List<CampusPlace> markerPlaces;
  final PlaceCategory? category;
  final EdgeInsets viewportInsets;
  final int resetToken;
  final int zoomDelta;
  final ValueChanged<CampusPlace> onPlaceSelected;
  final VoidCallback onBackgroundTap;

  @override
  State<CampusMapIllustratedView> createState() =>
      _CampusMapIllustratedViewState();
}

class _CampusMapIllustratedViewState extends State<CampusMapIllustratedView>
    with SingleTickerProviderStateMixin {
  static const double _minScale = 1.0;
  static const double _maxScale = 8.0;

  final TransformationController _transform = TransformationController();
  final ValueNotifier<double> _scaleNotifier = ValueNotifier<double>(1.0);
  late final AnimationController _animController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  Animation<Matrix4>? _matrixAnim;
  Size _viewportSize = Size.zero;
  Offset? _lastDoubleTapLocal;
  bool _initialFramed = false;

  IllustratedCampusSpec get _spec =>
      IllustratedCampusSpec.forCampus(widget.campusId) ??
      IllustratedCampusSpec.main;

  void _syncScaleFromTransform() {
    final scale = _transform.value.getMaxScaleOnAxis().clamp(
      _minScale,
      _maxScale,
    );
    if ((scale - _scaleNotifier.value).abs() > 0.005) {
      _scaleNotifier.value = scale;
    }
  }

  @override
  void initState() {
    super.initState();
    _transform.addListener(_syncScaleFromTransform);
    _animController.addListener(() {
      final anim = _matrixAnim;
      if (anim != null) {
        _transform.value = anim.value;
      }
    });
  }

  @override
  void didUpdateWidget(covariant CampusMapIllustratedView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.campusId != widget.campusId) {
      final oldSpec = IllustratedCampusSpec.forCampus(oldWidget.campusId);
      if (oldSpec != null) {
        unawaited(AssetImage(oldSpec.assetPath).evict());
      }
    }
    if (oldWidget.campusId != widget.campusId ||
        oldWidget.resetToken != widget.resetToken) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _resetView(animate: oldWidget.campusId == widget.campusId);
      });
    }
    if (oldWidget.zoomDelta != widget.zoomDelta) {
      final step = widget.zoomDelta > oldWidget.zoomDelta ? 1.38 : 1 / 1.38;
      _zoomBy(step);
    }
    if (oldWidget.selectedPlace?.id != widget.selectedPlace?.id &&
        widget.selectedPlace != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusPlace(widget.selectedPlace!);
      });
    }
  }

  @override
  void dispose() {
    _transform.removeListener(_syncScaleFromTransform);
    unawaited(AssetImage(_spec.assetPath).evict());
    _scaleNotifier.dispose();
    _animController.dispose();
    _transform.dispose();
    super.dispose();
  }

  Size _canvasSize(Size viewport) {
    if (viewport.isEmpty) return const Size(1024, 724);
    final aspect = _spec.aspectRatio;
    // 默认将手绘地图等比铺满视口短边以上，留出舒适的初始观感与缩放空间。
    final fitWidth = viewport.width;
    final fitHeight = fitWidth / aspect;
    if (fitHeight >= viewport.height * 0.72) {
      return Size(fitWidth, fitHeight);
    }
    final h = viewport.height * 0.86;
    return Size(h * aspect, h);
  }

  Matrix4 _centeredMatrix(Size viewport, Size canvas, {double scale = 1.0}) {
    final safeTop = widget.viewportInsets.top;
    final safeBottom = widget.viewportInsets.bottom;
    final usableHeight = math.max(120.0, viewport.height - safeTop - safeBottom);
    final tx = (viewport.width - canvas.width * scale) / 2;
    final ty = safeTop + (usableHeight - canvas.height * scale) / 2;
    return Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  void _animateTo(Matrix4 target, {bool animate = true}) {
    _animController.stop();
    if (!animate) {
      _transform.value = target;
      return;
    }
    _matrixAnim = Matrix4Tween(
      begin: _transform.value.clone(),
      end: target,
    ).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
    );
    _animController.forward(from: 0);
  }

  void _resetView({bool animate = true}) {
    if (_viewportSize.isEmpty) return;
    final canvas = _canvasSize(_viewportSize);
    final initialScale = _spec.aspectRatio > 1.1 ? 1.18 : 1.0;
    _animateTo(
      _centeredMatrix(_viewportSize, canvas, scale: initialScale),
      animate: animate,
    );
  }

  void _focusPlace(CampusPlace place) {
    if (_viewportSize.isEmpty) return;
    final anchor = _spec.anchors[place.id];
    if (anchor == null) return;
    final canvas = _canvasSize(_viewportSize);
    final px = anchor.dx * canvas.width;
    final py = anchor.dy * canvas.height;
    final currentScale = _transform.value.getMaxScaleOnAxis();
    final targetScale = math.max(currentScale, 2.35).clamp(_minScale, 3.6);
    final safeTop = widget.viewportInsets.top;
    final safeBottom = widget.viewportInsets.bottom;
    final centerX = _viewportSize.width / 2;
    final centerY =
        safeTop + math.max(80.0, _viewportSize.height - safeTop - safeBottom) / 2;
    final tx = centerX - px * targetScale;
    final ty = centerY - py * targetScale;
    final target = Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(targetScale, targetScale, 1, 1);
    _animateTo(target);
  }

  void _zoomBy(double factor, {Offset? focalViewport}) {
    if (_viewportSize.isEmpty) return;
    final current = _transform.value;
    final currentScale = current.getMaxScaleOnAxis();
    final nextScale = (currentScale * factor).clamp(_minScale, _maxScale);
    final ratio = nextScale / currentScale;
    if ((ratio - 1.0).abs() < 0.005) return;

    final focal =
        focalViewport ??
        Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    final scenePoint = _transform.toScene(focal);
    final tx = focal.dx - scenePoint.dx * nextScale;
    final ty = focal.dy - scenePoint.dy * nextScale;
    final target = Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(nextScale, nextScale, 1, 1);
    _animateTo(target);
  }

  void _handleDoubleTap() {
    final currentScale = _transform.value.getMaxScaleOnAxis();
    if (currentScale > 2.0) {
      _resetView(animate: true);
    } else {
      _zoomBy(2.3, focalViewport: _lastDoubleTapLocal);
    }
  }

  static Color _pinColor(CampusPlace place) {
    if (place.name.contains('校医院')) return const Color(0xFFDC2626);
    if (place.kind == 'gate') return const Color(0xFF15803D);
    if (const {'bus_stop', '公交站', '轨道交通'}.contains(place.kind)) {
      return const Color(0xFFD97706);
    }
    if (place.buildingType == 'dormitory') {
      if (place.name.startsWith('女')) return const Color(0xFFDB2777);
      if (place.name.startsWith('男')) return const Color(0xFF2563EB);
      if (place.name.startsWith('研')) return const Color(0xFF7C3AED);
      return const Color(0xFFC2410C);
    }
    return switch (place.buildingType) {
      'library' => const Color(0xFF1D4ED8),
      'teaching' => const Color(0xFF2563EB),
      'lab' => const Color(0xFF0D9488),
      'canteen' => const Color(0xFFEA580C),
      'sports' => const Color(0xFF059669),
      'office' => const Color(0xFF6366F1),
      'commercial' => const Color(0xFFB45309),
      _ => place.kind == 'sports'
          ? const Color(0xFF059669)
          : const Color(0xFF475569),
    };
  }

  static String _shortName(CampusPlace place) {
    var name = place.name.trim();
    if (place.buildingType == 'dormitory') {
      name = name
          .replaceFirst('学生书院', '书院')
          .replaceFirst('号楼', '')
          .replaceFirst('宿舍楼', '');
    } else {
      name = name.replaceFirst(RegExp(r'（[^）]*）$'), '');
    }
    return name.length > 8 ? '${name.substring(0, 8)}…' : name;
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final spec = _spec;

    final byId = <String, CampusPlace>{
      for (final p in widget.places)
        if (p.campusId == spec.campusId || p.campusId == null) p.id: p,
    };
    final markerIds = <String>{for (final p in widget.markerPlaces) p.id};
    final selectedId = widget.selectedPlace?.id;
    final hasFilter = widget.category != null || markerIds.isNotEmpty;

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewport = Size(constraints.maxWidth, constraints.maxHeight);
        final canvas = _canvasSize(viewport);
        if (_viewportSize != viewport) {
          _viewportSize = viewport;
          if (!_initialFramed && !viewport.isEmpty) {
            _initialFramed = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              if (widget.selectedPlace != null &&
                  spec.anchors.containsKey(widget.selectedPlace!.id)) {
                _focusPlace(widget.selectedPlace!);
              } else {
                _resetView(animate: false);
              }
            });
          }
        }

        // 深色模式下直接通过图像着色器 BlendMode.modulate 温和压暗，
        // 避免 ColorFiltered(saveLayer) 在放大时触发离屏降采样导致细节发糊。
        final mapImage = Image.asset(
          spec.assetPath,
          width: canvas.width,
          height: canvas.height,
          fit: BoxFit.fill,
          filterQuality: FilterQuality.high,
          color: isDark ? const Color(0xFFD2D7E0) : null,
          colorBlendMode: isDark ? BlendMode.modulate : null,
        );

        return ColoredBox(
          color: isDark ? const Color(0xFF14181F) : const Color(0xFFF7F5EE),
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: widget.onBackgroundTap,
            onDoubleTapDown: (d) => _lastDoubleTapLocal = d.localPosition,
            onDoubleTap: _handleDoubleTap,
            child: InteractiveViewer(
              transformationController: _transform,
              minScale: _minScale,
              maxScale: _maxScale,
              constrained: false,
              boundaryMargin: EdgeInsets.symmetric(
                horizontal: viewport.width * 0.45,
                vertical: viewport.height * 0.45,
              ),
              child: SizedBox(
                width: canvas.width,
                height: canvas.height,
                child: ValueListenableBuilder<double>(
                  valueListenable: _scaleNotifier,
                  builder: (context, scale, child) {
                    // 反向缩放标点，保证放大查看手绘细节时标点小巧精致不遮挡插画。
                    // 仅在缩放比例实际变化时重建标点，纯平移拖动零重建。
                    final inv = 1 / scale;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        child!,
                        for (final entry in spec.anchors.entries)
                          if (byId[entry.key] case final place?)
                            _buildPin(
                              place: place,
                              anchor: entry.value,
                              canvas: canvas,
                              invScale: inv,
                              selected: place.id == selectedId,
                              highlighted:
                                  place.id == selectedId ||
                                  (hasFilter && markerIds.contains(place.id)),
                              dimmed:
                                  hasFilter &&
                                  place.id != selectedId &&
                                  !markerIds.contains(place.id),
                              palette: palette,
                              isDark: isDark,
                            ),
                      ],
                    );
                  },
                  child: mapImage,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPin({
    required CampusPlace place,
    required Offset anchor,
    required Size canvas,
    required double invScale,
    required bool selected,
    required bool highlighted,
    required bool dimmed,
    required AppPalette palette,
    required bool isDark,
  }) {
    final x = anchor.dx * canvas.width;
    final y = anchor.dy * canvas.height;
    final color = _pinColor(place);

    if (selected) {
      final flipDown = anchor.dy < 0.08;
      final dot = Container(
        width: 10,
        height: 10,
        margin: flipDown
            ? const EdgeInsets.only(bottom: 2)
            : const EdgeInsets.only(top: 2),
        decoration: BoxDecoration(
          color: palette.accent,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
        ),
      );
      final bubble = Container(
        padding: const EdgeInsets.symmetric(
          horizontal: 9,
          vertical: 4,
        ),
        decoration: BoxDecoration(
          color: palette.accent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white, width: 1.5),
          boxShadow: const [
            BoxShadow(
              color: Color(0x40000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          _shortName(place),
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: Colors.white,
            height: 1.1,
          ),
        ),
      );
      return Positioned(
        left: x,
        top: y,
        child: Transform.scale(
          scale: invScale,
          alignment: Alignment.topLeft,
          child: FractionalTranslation(
            translation: Offset(-0.5, flipDown ? 0.0 : -1.0),
            child: GestureDetector(
              onTap: () => widget.onPlaceSelected(place),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: flipDown ? [dot, bubble] : [bubble, dot],
              ),
            ),
          ),
        ),
      );
    }

    if (highlighted) {
      return Positioned(
        left: x,
        top: y,
        child: Transform.scale(
          scale: invScale,
          alignment: Alignment.topLeft,
          child: FractionalTranslation(
            translation: const Offset(-0.5, -0.5),
            child: GestureDetector(
              onTap: () => widget.onPlaceSelected(place),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xEB1E242E)
                      : const Color(0xF5FFFFFF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: color, width: 1.2),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x28000000),
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _shortName(place),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    // 默认自由浏览态：柔和精致的半透明交互圆点，保留手绘原图的建筑插画与手写楼名，
    // 点击任意圆点立即高亮并弹出楼宇详情与一键步行导航。
    return Positioned(
      left: x,
      top: y,
      child: Transform.scale(
        scale: invScale,
        alignment: Alignment.topLeft,
        child: FractionalTranslation(
          translation: const Offset(-0.5, -0.5),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onPlaceSelected(place),
            child: SizedBox(
              width: 26,
              height: 26,
              child: Center(
                child: Opacity(
                  opacity: dimmed ? 0.22 : 0.78,
                  child: Container(
                    width: place.buildingType == 'dormitory' ? 7.5 : 9.5,
                    height: place.buildingType == 'dormitory' ? 7.5 : 9.5,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x33000000),
                          blurRadius: 3,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
