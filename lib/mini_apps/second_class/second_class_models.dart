/// 安徽工程大学第二课堂（`2ndc`）原生数据模型。
library;

import 'dart:convert';

/// 五育固定展示顺序（对应安工程第二课堂「德智体美劳」模块分类）。
const List<String> kSecondClassCategories = ['德', '智', '体', '美', '劳'];

/// 第二课堂活动状态。
enum SecondClassActivityStatus {
  /// 报名进行中。
  enrolling('报名中'),

  /// 活动尚未开始。
  upcoming('未开始'),

  /// 活动正在进行中。
  ongoing('进行中'),

  /// 活动已结束。
  ended('已结束');

  const SecondClassActivityStatus(this.label);
  final String label;
}

/// 第二课堂活动广场官方榜单（对应 `/wxController/ActivityForStu` 的 `type` 参数）。
enum SecondClassChannel {
  /// 最新活动（`type=0`）。
  latest('最新活动', '0'),

  /// 可报名（`type=3`，服务端按当前学生身份筛选符合活动要求的活动）。
  enrollable('可报名', '3'),

  /// 正在报名（`type=2`，需携带当前时间 `edt`）。
  enrolling('正在报名', '2'),

  /// 最热活动（`type=1`）。
  hot('最热活动', '1'),

  /// 我的关注（`type=5`）。
  following('我的关注', '5');

  const SecondClassChannel(this.label, this.typeCode);
  final String label;
  final String typeCode;
}

/// 第二课堂活动广场官方课程内容分类（来自 `/CylEnumService/getKcnr?flag=1`）。
class SecondClassTopic {
  const SecondClassTopic({required this.value, required this.label});

  factory SecondClassTopic.fromJson(Map<String, dynamic> json) =>
      SecondClassTopic(
        value: _firstNonEmpty(
          json,
          const ['VALUE', 'value', 'EVALUE', 'evalue', 'id'],
        ),
        label: _firstNonEmpty(json, const ['LABEL', 'label', 'name']),
      );

  final String value;
  final String label;

  Map<String, dynamic> toJson() => {'value': value, 'label': label};
}

/// 学生在第二课堂中的社团/组织身份。
class SecondClassOrg {
  const SecondClassOrg({
    required this.id,
    required this.name,
    this.category = '',
    this.logoUrl = '',
    this.isManager = false,
  });

  factory SecondClassOrg.fromJson(Map<String, dynamic> json) => SecondClassOrg(
    id: '${json['zzbh'] ?? json['id'] ?? ''}'.trim(),
    name: '${json['zzmc'] ?? json['name'] ?? ''}'.trim(),
    category: '${json['lb'] ?? json['category'] ?? ''}'.trim(),
    logoUrl: '${json['zzlogo'] ?? json['logoUrl'] ?? ''}'.trim(),
    isManager:
        json['isManage'] == 1 ||
        json['isManage'] == true ||
        json['isManager'] == true,
  );

  final String id;
  final String name;
  final String category;
  final String logoUrl;
  final bool isManager;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'logoUrl': logoUrl,
    'isManager': isManager,
  };
}

/// 单个五育模块的基础学时与发展学时构成（来自 `userDetail.cj.submk` 或明细汇总）。
class SecondClassCategoryBreakdown {
  const SecondClassCategoryBreakdown({
    this.baseHours = 0,
    this.developmentHours = 0,
  });

  factory SecondClassCategoryBreakdown.fromJson(Map<String, dynamic> json) =>
      SecondClassCategoryBreakdown(
        baseHours: _parseDouble(json['baseHours'] ?? json['xs']) ?? 0,
        developmentHours:
            _parseDouble(json['developmentHours'] ?? json['fzxs']) ?? 0,
      );

  final double baseHours;
  final double developmentHours;

  double get totalHours => baseHours + developmentHours;

  Map<String, dynamic> toJson() => {
    'baseHours': baseHours,
    'developmentHours': developmentHours,
  };
}

/// 第二课堂个人画像（来自 `/userService/userDetail`）。
class SecondClassProfile {
  const SecondClassProfile({
    this.name = '',
    this.studentId = '',
    this.major = '',
    this.className = '',
    this.college = '',
    this.gradeTerm = '',
    this.enrollmentYear,
    this.email = '',
    this.scoreText = '',
    this.rank,
    this.serverQualified,
    this.serverWarningComment = '',
    this.baseHours,
    this.developmentHours,
    this.categoryBreakdown = const {},
    this.orgs = const [],
  });

  factory SecondClassProfile.fromJson(Map<String, dynamic> json) {
    final cj = json['cj'];
    double? baseHours = _parseDouble(json['baseHours']);
    double? devHours = _parseDouble(json['developmentHours']);
    final breakdown = <String, SecondClassCategoryBreakdown>{};
    final rawBreakdown = json['categoryBreakdown'];
    if (rawBreakdown is Map) {
      for (final entry in rawBreakdown.entries) {
        if (entry.value is Map) {
          final key = normalizeSecondClassCategory('${entry.key}');
          if (key.isNotEmpty) {
            breakdown[key] = SecondClassCategoryBreakdown.fromJson(
              Map<String, dynamic>.from(entry.value as Map),
            );
          }
        }
      }
    }
    if (cj is Map) {
      baseHours ??= _parseDouble(cj['xs']);
      devHours ??= _parseDouble(cj['fzxs']);
      final submk = cj['submk'];
      if (submk is Map) {
        for (final entry in submk.entries) {
          if (entry.value is Map) {
            final key = normalizeSecondClassCategory('${entry.key}');
            if (key.isNotEmpty) {
              breakdown[key] = SecondClassCategoryBreakdown.fromJson(
                Map<String, dynamic>.from(entry.value as Map),
              );
            }
          }
        }
      }
    }
    return SecondClassProfile(
      name: '${json['name'] ?? json['xm'] ?? ''}'.trim(),
      studentId: '${json['studentId'] ?? json['xh'] ?? ''}'.trim(),
      major: '${json['major'] ?? json['zy'] ?? ''}'.trim(),
      className:
          '${json['className'] ?? json['xzb'] ?? json['bj'] ?? ''}'.trim(),
      college: '${json['college'] ?? json['xy'] ?? ''}'.trim(),
      gradeTerm: '${json['gradeTerm'] ?? json['xnq'] ?? ''}'.trim(),
      enrollmentYear: _parseInt(json['enrollmentYear'] ?? json['nj']),
      email: '${json['email'] ?? ''}'.trim(),
      scoreText: cj is Map
          ? '${json['scoreText'] ?? ''}'.trim()
          : '${json['scoreText'] ?? cj ?? ''}'.trim(),
      rank: _parseInt(json['rank'] ?? json['zcpm']),
      serverQualified: _parseNullableBool(
        json['serverQualified'] ?? json['db'],
      ),
      serverWarningComment:
          '${json['serverWarningComment'] ?? json['wdbcomment'] ?? ''}'.trim(),
      baseHours: baseHours,
      developmentHours: devHours,
      categoryBreakdown: Map<String, SecondClassCategoryBreakdown>.unmodifiable(
        breakdown,
      ),
      orgs: [
        for (final item in (json['orgs'] as List? ?? const []))
          if (item is Map)
            SecondClassOrg.fromJson(Map<String, dynamic>.from(item)),
      ],
    );
  }

  final String name;
  final String studentId;
  final String major;
  final String className;
  final String college;
  final String gradeTerm;
  final int? enrollmentYear;
  final String email;
  final String scoreText;
  final int? rank;

  /// 服务端返回的达标标记（`db`: `1` 达标 / `0` 未达标，无字段时为 null）。
  final bool? serverQualified;

  /// 服务端返回的未达标说明（`wdbcomment`）。
  final String serverWarningComment;

  /// 服务端成绩单汇总的基础学时（`cj.xs`）。
  final double? baseHours;

  /// 服务端成绩单汇总的发展学时（`cj.fzxs`）。
  final double? developmentHours;

  /// 五育分项基础/发展学时（`cj.submk`）。
  final Map<String, SecondClassCategoryBreakdown> categoryBreakdown;
  final List<SecondClassOrg> orgs;

  Map<String, dynamic> toJson() => {
    'name': name,
    'studentId': studentId,
    'major': major,
    'className': className,
    'college': college,
    'gradeTerm': gradeTerm,
    'enrollmentYear': enrollmentYear,
    'email': email,
    'scoreText': scoreText,
    'rank': rank,
    'serverQualified': serverQualified,
    'serverWarningComment': serverWarningComment,
    'baseHours': baseHours,
    'developmentHours': developmentHours,
    'categoryBreakdown': {
      for (final e in categoryBreakdown.entries) e.key: e.value.toJson(),
    },
    'orgs': [for (final o in orgs) o.toJson()],
  };
}

/// 单条第二课堂学分/学时明细（来自 `/wxController/getXf`）。
class SecondClassCreditItem {
  const SecondClassCreditItem({
    required this.id,
    required this.title,
    required this.category,
    required this.hours,
    this.activityName = '',
    this.term = '',
    this.organizer = '',
    this.recordedAt = '',
    this.score = 0,
    this.developmentHours = 0,
    this.sixSpecialModule = '',
  });

  factory SecondClassCreditItem.fromJson(Map<String, dynamic> json) =>
      SecondClassCreditItem(
        id: '${json['id'] ?? ''}'.trim(),
        title: '${json['title'] ?? json['name'] ?? ''}'.trim(),
        category: normalizeSecondClassCategory(
          '${json['category'] ?? json['submk'] ?? json['ekey'] ?? ''}',
        ),
        hours: _parseDouble(json['hours'] ?? json['allxs']) ?? 0,
        activityName: '${json['activityName'] ?? json['hdmc'] ?? ''}'.trim(),
        term: '${json['term'] ?? json['xnxq'] ?? ''}'.trim(),
        organizer: '${json['organizer'] ?? json['jbdw'] ?? ''}'.trim(),
        recordedAt: '${json['recordedAt'] ?? json['czsj'] ?? ''}'.trim(),
        score: _parseDouble(json['score'] ?? json['xfscore']) ?? 0,
        developmentHours:
            (_parseDouble(json['developmentHours'] ?? json['fzxs']) ?? 0)
                .clamp(0.0, 9999.0),
        sixSpecialModule: '${json['sixSpecialModule'] ?? json['ekey'] ?? ''}'
            .trim(),
      );

  final String id;
  final String title;
  final String category;
  final double hours;
  final String activityName;
  final String term;
  final String organizer;
  final String recordedAt;
  final double score;
  final double developmentHours;
  final String sixSpecialModule;

  /// 该条明细中的基础学时（总学时扣除发展学时）。
  double get baseHours =>
      hours > developmentHours ? hours - developmentHours : 0;

  String get displayTitle => activityName.isNotEmpty ? activityName : title;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'category': category,
    'hours': hours,
    'activityName': activityName,
    'term': term,
    'organizer': organizer,
    'recordedAt': recordedAt,
    'score': score,
    'developmentHours': developmentHours,
    'sixSpecialModule': sixSpecialModule,
  };
}

/// 五育学分汇总与明细。
class SecondClassCreditSummary {
  const SecondClassCreditSummary({
    required this.totalHours,
    required this.categoryHours,
    required this.items,
    this.qualityScoreTotal = 0,
  });

  factory SecondClassCreditSummary.fromItems(
    List<SecondClassCreditItem> items, {
    double qualityScoreTotal = 0,
  }) {
    final buckets = <String, double>{
      for (final c in kSecondClassCategories) c: 0,
    };
    var total = 0.0;
    for (final item in items) {
      total += item.hours;
      final key = buckets.containsKey(item.category) ? item.category : '其他';
      buckets[key] = (buckets[key] ?? 0) + item.hours;
    }
    return SecondClassCreditSummary(
      totalHours: total,
      categoryHours: Map<String, double>.unmodifiable(buckets),
      items: List<SecondClassCreditItem>.unmodifiable(items),
      qualityScoreTotal: qualityScoreTotal,
    );
  }

  factory SecondClassCreditSummary.fromJson(Map<String, dynamic> json) {
    final items = [
      for (final item in (json['items'] as List? ?? const []))
        if (item is Map)
          SecondClassCreditItem.fromJson(Map<String, dynamic>.from(item)),
    ];
    final quality = _parseDouble(json['qualityScoreTotal']) ?? 0;
    if (items.isNotEmpty) {
      return SecondClassCreditSummary.fromItems(
        items,
        qualityScoreTotal: quality,
      );
    }
    final rawMap = json['categoryHours'] as Map? ?? const {};
    return SecondClassCreditSummary(
      totalHours: _parseDouble(json['totalHours']) ?? 0,
      categoryHours: {
        for (final c in kSecondClassCategories)
          c: _parseDouble(rawMap[c]) ?? 0,
      },
      items: const [],
      qualityScoreTotal: quality,
    );
  }

  final double totalHours;
  final Map<String, double> categoryHours;
  final List<SecondClassCreditItem> items;
  final double qualityScoreTotal;

  /// 累计基础学时（按明细汇总）。
  double get totalBaseHours =>
      items.fold<double>(0, (sum, item) => sum + item.baseHours);

  /// 累计发展学时（按明细汇总）。
  double get totalDevelopmentHours =>
      items.fold<double>(0, (sum, item) => sum + item.developmentHours);

  /// 按五育分类汇总基础/发展学时（优先使用 [profile] 服务端 `cj.submk`，缺失时按明细折算）。
  Map<String, SecondClassCategoryBreakdown> breakdownWith(
    SecondClassProfile? profile,
  ) {
    final fromProfile = profile?.categoryBreakdown;
    if (fromProfile != null && fromProfile.isNotEmpty) {
      return {
        for (final cat in kSecondClassCategories)
          cat: fromProfile[cat] ?? const SecondClassCategoryBreakdown(),
      };
    }
    final baseMap = <String, double>{for (final c in kSecondClassCategories) c: 0};
    final devMap = <String, double>{for (final c in kSecondClassCategories) c: 0};
    for (final item in items) {
      if (!baseMap.containsKey(item.category)) continue;
      baseMap[item.category] = (baseMap[item.category] ?? 0) + item.baseHours;
      devMap[item.category] =
          (devMap[item.category] ?? 0) + item.developmentHours;
    }
    return {
      for (final cat in kSecondClassCategories)
        cat: SecondClassCategoryBreakdown(
          baseHours: baseMap[cat] ?? 0,
          developmentHours: devMap[cat] ?? 0,
        ),
    };
  }

  /// 按学年学期倒序排列的唯一学期选项。
  List<String> get terms {
    final set = <String>{};
    for (final item in items) {
      if (item.term.isNotEmpty) set.add(item.term);
    }
    final list = set.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  Map<String, dynamic> toJson() => {
    'totalHours': totalHours,
    'categoryHours': categoryHours,
    'items': [for (final item in items) item.toJson()],
    'qualityScoreTotal': qualityScoreTotal,
  };
}

/// 第二课堂活动条目（兼容本周活动、活动广场、搜索与我的活动列表，及活动详情）。
class SecondClassActivity {
  const SecondClassActivity({
    required this.id,
    required this.name,
    this.category = '',
    this.organizer = '',
    this.location = '',
    this.startTime = '',
    this.endTime = '',
    this.enrolStartTime = '',
    this.enrolEndTime = '',
    this.coverUrl = '',
    this.creditsText = '',
    this.description = '',
    this.contact = '',
    this.levelText = '',
    this.audience = '',
    this.topicLabel = '',
    this.canEnrollMessage = '',
    this.signInMode = '',
    this.requiresMaterial = false,
    this.statusCode,
    this.enrolledCount,
    this.maxCount,
    this.enrolled = false,
    this.collected = false,
    this.enrolStatusText = '',
    this.needsApproval = false,
    this.creditTiers = const [],
    this.activityForm = '',
    this.courseTypeText = '',
    this.campus = '',
    this.contactPhone = '',
    this.signInLimit,
    this.expectedOutcome = '',
    this.requiredPoints = '',
    this.advisors = const [],
    this.initiators = const [],
    this.orgCode = '',
    this.activityFormCode,
    this.starRating = 0,
    this.canEvaluate = false,
  });

  factory SecondClassActivity.fromJson(Map<String, dynamic> json) {
    // getActivity 的 data.ac 中 ACIDS 为明文活动 ID，ACID 为加密串，优先取明文 ID。
    final id = _firstNonEmpty(
      json,
      const ['ACIDS', 'acids', 'ACID', 'acid', '_id', 'id', 'ID', 'hdbh'],
    );
    final name = _firstNonEmpty(json, const ['NAME', 'name', 'hdmc', 'HDMC']);
    final cover = _firstNonEmpty(
      json,
      const ['HB', 'hb', 'LOGO', 'logo', 'coverUrl'],
    );
    final canEnrollRaw = _firstNonEmpty(
      json,
      const ['canEnrollMessage', 'canEnroll'],
    );
    final canEnrollNormalized =
        canEnrollRaw == '报名参加' || canEnrollRaw == '立即报名'
        ? ''
        : canEnrollRaw;
    final enrolState = _firstNonEmpty(json, const [
      'enrolStatusText',
      'bmzt',
      'BMZT',
      'ztmc',
    ]);
    final effectiveEnrolState = enrolState.isNotEmpty
        ? enrolState
        : (canEnrollNormalized.contains('通过') ||
              canEnrollNormalized.contains('审核') ||
              canEnrollNormalized.contains('已报名'))
        ? canEnrollNormalized
        : '';
    final isBm = json['enrolled'] == true ||
        json['isbm'] == true ||
        json['isbm'] == 1 ||
        json['bmFlag'] == true ||
        effectiveEnrolState.contains('通过') ||
        effectiveEnrolState.contains('审核') ||
        effectiveEnrolState.contains('已报名');
    final targetList = [
      for (final item in (json['target'] as List? ?? const []))
        if ('$item'.trim().isNotEmpty && '$item'.trim() != 'null')
          '$item'.trim(),
    ];
    final audience = targetList.isNotEmpty
        ? targetList.join('、')
        : _firstNonEmpty(json, const ['audience', 'mxdx', 'MXDX']);
    final bmclinfo = json['bmclinfo'];
    final requiresMaterial =
        json['requiresMaterial'] == true ||
        (bmclinfo is List &&
            bmclinfo.any(
              (item) => item is Map && '${item['clly'] ?? ''}' == '0',
            ));
    final rawTiers = json['creditTiers'] ?? json['credit'];
    final creditTiers = <SecondClassCreditTier>[
      if (rawTiers is List)
        for (final entry in rawTiers)
          if (entry is Map)
            SecondClassCreditTier.fromJson(Map<String, dynamic>.from(entry)),
    ];
    List<String> parsePeople(Object? raw) {
      if (raw is! List) return const [];
      final out = <String>[];
      for (final item in raw) {
        final text = item is Map
            ? _firstNonEmpty(Map<String, dynamic>.from(item), const [
                'NAME',
                'name',
                'XM',
                'xm',
              ])
            : '$item'.trim();
        if (text.isNotEmpty && text != 'null' && !out.contains(text)) {
          out.add(text);
        }
      }
      return out;
    }

    final advisors = parsePeople(json['advisors'] ?? json['zdls']);
    final initiators = parsePeople(json['initiators'] ?? json['fqr']);
    return SecondClassActivity(
      id: id,
      name: name.isEmpty ? '未命名活动' : name,
      category: normalizeSecondClassCategory(
        _firstNonEmpty(
          json,
          const [
            'category',
            'SUBHDLXMC',
            'subhdlxmc',
            'submk',
            'SUBMK',
            'EKEY',
            'ekey',
            'HDLXMC',
            'hdlxmc',
            'MK',
            'mk',
            'HDLX',
            'hdlx',
          ],
        ),
      ),
      organizer: _firstNonEmpty(
        json,
        const ['ZZMC', 'zzmc', 'JBDW', 'jbdw', 'SQDW', 'sqdw', 'organizer'],
      ),
      location: _firstNonEmpty(
        json,
        const ['LOCATION', 'location', 'hddz', 'HDDZ', 'address'],
      ),
      startTime: _firstNonEmpty(
        json,
        const ['STARTDATETIME', 'startdatetime', 'startTime', 'hdkssj'],
      ),
      endTime: _firstNonEmpty(
        json,
        const ['ENDDATETIME', 'enddatetime', 'endTime', 'hdjssj'],
      ),
      enrolStartTime: _firstNonEmpty(
        json,
        const ['ENROLSTARTDATETIME', 'enrolstartdatetime', 'enrolStartTime', 'bmkssj'],
      ),
      enrolEndTime: _firstNonEmpty(
        json,
        const ['ENROLENDDATETIME', 'enrolenddatetime', 'enrolEndTime', 'bmjssj'],
      ),
      coverUrl: _normalizeAssetUrl(cover),
      creditsText: _firstNonEmpty(
        json,
        const [
          'creditsText',
          'XFXS',
          'xfxs',
          'allxs',
          'ALLXS',
          'xs',
          'XS',
          'xf',
          'XF',
        ],
      ),
      description: _firstNonEmpty(
        json,
        const ['description', 'body', 'BODY', 'hdjj', 'HDJJ', 'content', 'CONTENT', 'bz', 'BZ'],
      ),
      contact: _firstNonEmpty(
        json,
        const ['contact', 'fzr', 'FZR', 'lxr', 'LXR'],
      ),
      levelText: _firstNonEmpty(
        json,
        const ['levelText', 'HDJB', 'hdjb', 'hdjbmc', 'HDJBMC'],
      ),
      audience: audience,
      topicLabel: _firstNonEmpty(
        json,
        const ['topicLabel', 'HDBQ', 'hdbq', 'hdlx', 'HDLX'],
      ),
      canEnrollMessage: canEnrollNormalized,
      signInMode: _firstNonEmpty(
        json,
        const ['signInMode', 'MARKGPS', 'markgps'],
      ),
      requiresMaterial: requiresMaterial,
      statusCode: _parseInt(
        json['ACSTATUS'] ?? json['acstatus'] ?? json['statusCode'],
      ),
      enrolledCount: _parseInt(
        json['enrolledCount'] ??
            json['BMCOUNT'] ??
            json['bmcount'] ??
            json['bmrs'] ??
            json['BMRS'] ??
            json['ybrs'],
      ),
      maxCount: _parseInt(
        json['maxCount'] ??
            json['RS'] ??
            json['rs'] ??
            json['zdrs'] ??
            json['ZDRS'] ??
            json['rsxz'] ??
            json['RSXZ'],
      ),
      enrolled: isBm,
      collected:
          json['collected'] == true ||
          json['isCollect'] == 1 ||
          json['isCollect'] == true ||
          json['SUBSCRIBE'] == 1 ||
          json['SUBSCRIBE'] == true ||
          json['subscribe'] == 1 ||
          json['subscribe'] == true,
      enrolStatusText: effectiveEnrolState,
      needsApproval: json['needsApproval'] == true ||
          '${json['BMSP'] ?? json['bmsp'] ?? ''}' == '0',
      creditTiers: creditTiers,
      activityForm: _firstNonEmpty(
        json,
        const ['activityForm', 'HDXSMC', 'hdxsmc'],
      ),
      courseTypeText: _firstNonEmpty(
        json,
        const ['courseTypeText', 'HDLX', 'hdlx'],
      ),
      campus: _firstNonEmpty(json, const ['campus', 'XQ', 'xq']),
      contactPhone: _firstNonEmpty(
        json,
        const ['contactPhone', 'LXDH', 'lxdh'],
      ),
      signInLimit: _parseInt(
        json['signInLimit'] ?? json['QDNUM'] ?? json['qdnum'],
      ),
      expectedOutcome: _firstNonEmpty(
        json,
        const ['expectedOutcome', 'YJCG', 'yjcg'],
      ),
      requiredPoints: _firstNonEmpty(
        json,
        const ['requiredPoints', 'JFXZ', 'jfxz'],
      ),
      advisors: advisors,
      initiators: initiators,
      orgCode: _firstNonEmpty(
        json,
        const ['orgCode', 'SQDW', 'sqdw', 'zzbh', 'ZZBH'],
      ),
      activityFormCode: _parseInt(
        json['activityFormCode'] ?? json['HDXS'] ?? json['hdxs'],
      ),
      starRating: _parseDouble(json['starRating'] ?? json['star']) ?? 0,
      canEvaluate: json['canEvaluate'] == true,
    );
  }

  final String id;
  final String name;
  final String category;
  final String organizer;
  final String location;
  final String startTime;
  final String endTime;
  final String enrolStartTime;
  final String enrolEndTime;
  final String coverUrl;
  final String creditsText;
  final String description;
  final String contact;
  final String levelText;
  final String audience;
  final String topicLabel;
  final String canEnrollMessage;
  final String signInMode;
  final bool requiresMaterial;
  final int? statusCode;
  final int? enrolledCount;
  final int? maxCount;
  final bool enrolled;
  final bool collected;
  final String enrolStatusText;
  final bool needsApproval;

  /// 多重学时认定档位（来自 `getActivity` 的 `data.credit`）。
  final List<SecondClassCreditTier> creditTiers;
  final String activityForm;
  final String courseTypeText;
  final String campus;
  final String contactPhone;

  /// 签到次数要求（`0` 表示无限制，`null` 表示接口未返回）。
  final int? signInLimit;
  final String expectedOutcome;
  final String requiredPoints;
  final List<String> advisors;
  final List<String> initiators;
  final String orgCode;
  final int? activityFormCode;

  /// 活动当前评价星级（满分 10 分，0 表示暂无评分）。
  final double starRating;

  /// 当前用户是否已报名通过并具备评价资格（对齐官方 `SPZTM == '1'` 规则）。
  final bool canEvaluate;

  /// 官方规则：`HDXS != 0` 时展示成绩公示入口（字段缺失时默认展示）。
  bool get showGradePublicity => activityFormCode == null || activityFormCode != 0;

  /// 顶部标签使用的学时认定摘要：多档时标明档数与最高学时，单档时拆明基础/发展学时。
  String get creditSummaryBadge {
    if (creditTiers.length > 1) {
      var maxHours = 0.0;
      for (final tier in creditTiers) {
        if (tier.totalHours > maxHours) maxHours = tier.totalHours;
      }
      if (maxHours > 0) {
        return '${creditTiers.length} 档认定 · 最高 ${formatSecondClassHours(maxHours)} 学时';
      }
      return '${creditTiers.length} 档认定';
    }
    if (creditTiers.length == 1) {
      final t = creditTiers.first;
      if (t.baseHours > 0 && t.developmentHours > 0) {
        return '基础 ${formatSecondClassHours(t.baseHours)} + 发展 ${formatSecondClassHours(t.developmentHours)} 学时';
      }
      if (t.developmentHours > 0) {
        return '发展 ${formatSecondClassHours(t.developmentHours)} 学时';
      }
      if (t.baseHours > 0) {
        return '基础 ${formatSecondClassHours(t.baseHours)} 学时';
      }
    }
    return creditsText.isNotEmpty ? '$creditsText 学时' : '';
  }

  /// 自动同步到课表网格的最大单场活动时长；超过该时长或跨天视为长期活动。
  static const Duration maxAutoSyncDuration = Duration(hours: 6);

  /// 活动开始时间（解析失败返回 null）。
  DateTime? get startDateTime => parseSecondClassDateTime(startTime);

  /// 活动结束时间（解析失败返回 null）。
  DateTime? get endDateTime => parseSecondClassDateTime(endTime);

  /// 活动有效持续时长；起止时间缺失或非法返回 null。
  Duration? get duration {
    final start = startDateTime;
    final end = endDateTime;
    if (start == null || end == null || !end.isAfter(start)) return null;
    return end.difference(start);
  }

  /// 是否跨越两个及以上自然日。
  bool get spansMultipleDays {
    final start = startDateTime;
    final end = endDateTime;
    if (start == null || end == null || !end.isAfter(start)) return false;
    return start.year != end.year ||
        start.month != end.month ||
        start.day != end.day;
  }

  /// 跨越自然日数量（同日返回 1，无效时间返回 0）。
  int get spanDays {
    final start = startDateTime;
    final end = endDateTime;
    if (start == null || end == null || !end.isAfter(start)) return 0;
    final startDay = DateTime.utc(start.year, start.month, start.day);
    final endDay = DateTime.utc(end.year, end.month, end.day);
    return endDay.difference(startDay).inDays + 1;
  }

  /// 是否属于长期/打卡类或超长时段活动（跨天或时长超过 6 小时）。
  bool get isLongTerm {
    final d = duration;
    if (d == null) return false;
    return spansMultipleDays || d > maxAutoSyncDuration;
  }

  /// 长期活动展示标签（例如「长期 · 共 109 天」），短时活动返回 null。
  String? get longTermBadgeLabel {
    if (!isLongTerm) return null;
    final days = spanDays;
    if (days >= 2) return '长期 · 共 $days 天';
    final d = duration!;
    final hours = d.inMinutes / 60;
    final text = d.inMinutes % 60 == 0
        ? '${hours.round()}'
        : hours.toStringAsFixed(1);
    return '长时段 · ${text}h';
  }

  /// 服务端返回的不可报名原因（例如「限内部成员」「报名对象不符」）；为空表示允许尝试报名。
  String get enrolBlockReason {
    final msg = canEnrollMessage.trim();
    if (msg.isEmpty ||
        enrolled ||
        msg == '报名参加' ||
        msg == '立即报名' ||
        msg == '已取消报名') {
      return '';
    }
    return msg;
  }

  /// 根据当前时间推断活动状态。
  SecondClassActivityStatus statusAt([DateTime? now]) {
    final clock = now ?? DateTime.now();
    final start = parseSecondClassDateTime(startTime);
    final end = parseSecondClassDateTime(endTime);
    final enrolStart = parseSecondClassDateTime(enrolStartTime);
    final enrolEnd = parseSecondClassDateTime(enrolEndTime);
    if (end != null && end.isBefore(clock)) {
      return SecondClassActivityStatus.ended;
    }
    if (start != null && !start.isAfter(clock) && (end == null || end.isAfter(clock))) {
      return SecondClassActivityStatus.ongoing;
    }
    if (enrolStart != null &&
        enrolEnd != null &&
        !clock.isBefore(enrolStart) &&
        !clock.isAfter(enrolEnd)) {
      return SecondClassActivityStatus.enrolling;
    }
    return SecondClassActivityStatus.upcoming;
  }

  /// 稳定的整型 ID，用于接入课表日程联动（`PuCalendarEntry`）。
  int get stableCalendarId {
    var hash = 0x811c9dc5;
    for (final unit in id.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  SecondClassActivity copyWith({
    bool? enrolled,
    bool? collected,
    String? enrolStatusText,
    int? enrolledCount,
    String? description,
    String? creditsText,
    String? contact,
    String? levelText,
    String? audience,
    String? topicLabel,
    String? canEnrollMessage,
    String? signInMode,
    bool? requiresMaterial,
    int? maxCount,
    bool? needsApproval,
    List<SecondClassCreditTier>? creditTiers,
    String? activityForm,
    String? courseTypeText,
    String? campus,
    String? contactPhone,
    int? signInLimit,
    String? expectedOutcome,
    String? requiredPoints,
    List<String>? advisors,
    List<String>? initiators,
    String? orgCode,
    int? activityFormCode,
    double? starRating,
    bool? canEvaluate,
  }) => SecondClassActivity(
    id: id,
    name: name,
    category: category,
    organizer: organizer,
    location: location,
    startTime: startTime,
    endTime: endTime,
    enrolStartTime: enrolStartTime,
    enrolEndTime: enrolEndTime,
    coverUrl: coverUrl,
    creditsText: creditsText ?? this.creditsText,
    description: description ?? this.description,
    contact: contact ?? this.contact,
    levelText: levelText ?? this.levelText,
    audience: audience ?? this.audience,
    topicLabel: topicLabel ?? this.topicLabel,
    canEnrollMessage: canEnrollMessage ?? this.canEnrollMessage,
    signInMode: signInMode ?? this.signInMode,
    requiresMaterial: requiresMaterial ?? this.requiresMaterial,
    statusCode: statusCode,
    enrolledCount: enrolledCount ?? this.enrolledCount,
    maxCount: maxCount ?? this.maxCount,
    enrolled: enrolled ?? this.enrolled,
    collected: collected ?? this.collected,
    enrolStatusText: enrolStatusText ?? this.enrolStatusText,
    needsApproval: needsApproval ?? this.needsApproval,
    creditTiers: creditTiers ?? this.creditTiers,
    activityForm: activityForm ?? this.activityForm,
    courseTypeText: courseTypeText ?? this.courseTypeText,
    campus: campus ?? this.campus,
    contactPhone: contactPhone ?? this.contactPhone,
    signInLimit: signInLimit ?? this.signInLimit,
    expectedOutcome: expectedOutcome ?? this.expectedOutcome,
    requiredPoints: requiredPoints ?? this.requiredPoints,
    advisors: advisors ?? this.advisors,
    initiators: initiators ?? this.initiators,
    orgCode: orgCode ?? this.orgCode,
    activityFormCode: activityFormCode ?? this.activityFormCode,
    starRating: starRating ?? this.starRating,
    canEvaluate: canEvaluate ?? this.canEvaluate,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'organizer': organizer,
    'location': location,
    'startTime': startTime,
    'endTime': endTime,
    'enrolStartTime': enrolStartTime,
    'enrolEndTime': enrolEndTime,
    'coverUrl': coverUrl,
    'creditsText': creditsText,
    'description': description,
    'contact': contact,
    'levelText': levelText,
    'audience': audience,
    'topicLabel': topicLabel,
    'canEnrollMessage': canEnrollMessage,
    'signInMode': signInMode,
    'requiresMaterial': requiresMaterial,
    'statusCode': statusCode,
    'enrolledCount': enrolledCount,
    'maxCount': maxCount,
    'enrolled': enrolled,
    'collected': collected,
    'enrolStatusText': enrolStatusText,
    'needsApproval': needsApproval,
    if (creditTiers.isNotEmpty)
      'creditTiers': [for (final t in creditTiers) t.toJson()],
    if (activityForm.isNotEmpty) 'activityForm': activityForm,
    if (courseTypeText.isNotEmpty) 'courseTypeText': courseTypeText,
    if (campus.isNotEmpty) 'campus': campus,
    if (contactPhone.isNotEmpty) 'contactPhone': contactPhone,
    if (signInLimit != null) 'signInLimit': signInLimit,
    if (expectedOutcome.isNotEmpty) 'expectedOutcome': expectedOutcome,
    if (requiredPoints.isNotEmpty) 'requiredPoints': requiredPoints,
    if (advisors.isNotEmpty) 'advisors': advisors,
    if (initiators.isNotEmpty) 'initiators': initiators,
    if (orgCode.isNotEmpty) 'orgCode': orgCode,
    if (activityFormCode != null) 'activityFormCode': activityFormCode,
    if (starRating > 0) 'starRating': starRating,
    if (canEvaluate) 'canEvaluate': canEvaluate,
  };
}

/// 第二课堂系统通知公告。
class SecondClassNotice {
  const SecondClassNotice({
    required this.id,
    required this.title,
    this.publisher = '',
    this.publishedAt = '',
  });

  factory SecondClassNotice.fromJson(Map<String, dynamic> json) =>
      SecondClassNotice(
        id: _firstNonEmpty(json, const ['ID', 'id']),
        title: _firstNonEmpty(json, const ['TITLE', 'title']),
        publisher: _firstNonEmpty(json, const ['ZZMC', 'zzmc', 'publisher']),
        publishedAt: _firstNonEmpty(json, const ['NEWSDATE', 'newsdate', 'publishedAt']),
      );

  final String id;
  final String title;
  final String publisher;
  final String publishedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'publisher': publisher,
    'publishedAt': publishedAt,
  };
}

/// 第二课堂首页与学分总览快照（用于持久化缓存与控制器状态）。
class SecondClassOverview {
  const SecondClassOverview({
    required this.profile,
    required this.credits,
    required this.weekActivities,
    required this.notices,
    this.weekActivityCount = 0,
    this.weekEnrolCount = 0,
    this.pendingApprovalCount = 0,
    this.serverWarnings = const [],
    this.fetchedAt,
  });

  factory SecondClassOverview.fromJson(Map<String, dynamic> json) =>
      SecondClassOverview(
        profile: SecondClassProfile.fromJson(
          Map<String, dynamic>.from(json['profile'] as Map? ?? const {}),
        ),
        credits: SecondClassCreditSummary.fromJson(
          Map<String, dynamic>.from(json['credits'] as Map? ?? const {}),
        ),
        weekActivities: [
          for (final item in (json['weekActivities'] as List? ?? const []))
            if (item is Map)
              SecondClassActivity.fromJson(Map<String, dynamic>.from(item)),
        ],
        notices: [
          for (final item in (json['notices'] as List? ?? const []))
            if (item is Map)
              SecondClassNotice.fromJson(Map<String, dynamic>.from(item)),
        ],
        weekActivityCount: _parseInt(json['weekActivityCount']) ?? 0,
        weekEnrolCount: _parseInt(json['weekEnrolCount']) ?? 0,
        pendingApprovalCount: _parseInt(json['pendingApprovalCount']) ?? 0,
        serverWarnings: [
          for (final item in (json['serverWarnings'] as List? ?? const []))
            if (item is Map)
              SecondClassServerWarning.fromJson(
                Map<String, dynamic>.from(item),
              ),
        ],
        fetchedAt: DateTime.tryParse('${json['fetchedAt'] ?? ''}'),
      );

  final SecondClassProfile profile;
  final SecondClassCreditSummary credits;
  final List<SecondClassActivity> weekActivities;
  final List<SecondClassNotice> notices;
  final int weekActivityCount;
  final int weekEnrolCount;
  final int pendingApprovalCount;
  final List<SecondClassServerWarning> serverWarnings;
  final DateTime? fetchedAt;

  SecondClassOverview copyWith({
    int? pendingApprovalCount,
    List<SecondClassServerWarning>? serverWarnings,
  }) => SecondClassOverview(
    profile: profile,
    credits: credits,
    weekActivities: weekActivities,
    notices: notices,
    weekActivityCount: weekActivityCount,
    weekEnrolCount: weekEnrolCount,
    pendingApprovalCount: pendingApprovalCount ?? this.pendingApprovalCount,
    serverWarnings: serverWarnings ?? this.serverWarnings,
    fetchedAt: fetchedAt,
  );

  Map<String, dynamic> toJson() => {
    'profile': profile.toJson(),
    'credits': credits.toJson(),
    'weekActivities': [for (final a in weekActivities) a.toJson()],
    'notices': [for (final n in notices) n.toJson()],
    'weekActivityCount': weekActivityCount,
    'weekEnrolCount': weekEnrolCount,
    'pendingApprovalCount': pendingApprovalCount,
    'serverWarnings': [for (final w in serverWarnings) w.toJson()],
    'fetchedAt': fetchedAt?.toIso8601String(),
  };
}

/// 第二课堂毕业预警等级。
enum SecondClassWarningLevel {
  /// 已达到毕业学时与模块要求。
  qualified('已达标'),

  /// 尚有缺口但进度与当前年级匹配。
  onTrack('进度正常'),

  /// 进度偏慢或存在模块短板，建议加快修读。
  attention('建议加快'),

  /// 临近毕业仍有较大缺口或严重落后应有进度。
  urgent('毕业预警');

  const SecondClassWarningLevel(this.label);
  final String label;
}

/// 第二课堂毕业与学年预警标准（默认采用《2023 实施办法》官方标准，支持按学院细则自定义）。
///
/// 官方标准：
/// - 第五条：总计 160 学时（4 学分），其中德 40 / 智 40 / 体 25 / 美 25 / 劳 30；
/// - 第八条：基础学时（活动学时）原则上不少于 80 学时；
/// - 第十一条：一年级不足 64 学时、二年级不足 48 学时、三年级不足 32 学时进行学年预警。
class SecondClassGraduationTarget {
  const SecondClassGraduationTarget({
    this.totalHours = defaultTotalHours,
    this.minBaseHours = defaultMinBaseHours,
    this.studyYears = defaultStudyYears,
    this.categoryMinHours = defaultCategoryMinHours,
    this.yearlyMinHours = defaultYearlyMinHours,
  });

  factory SecondClassGraduationTarget.fromJson(Map<String, dynamic> json) {
    final total = _parseDouble(json['totalHours']) ?? defaultTotalHours;
    final base = _parseDouble(json['minBaseHours']);
    final years = _parseInt(json['studyYears']) ?? defaultStudyYears;
    final rawMap = json['categoryMinHours'];
    final hasRawMap = rawMap is Map && rawMap.isNotEmpty;
    final rawYearly = json['yearlyMinHours'];
    final parsedYearly = <double>[
      for (var i = 0; i < defaultYearlyMinHours.length; i++)
        rawYearly is List && i < rawYearly.length
            ? (_parseDouble(rawYearly[i]) ?? defaultYearlyMinHours[i])
                .clamp(0.0, 999.0)
            : defaultYearlyMinHours[i],
    ];
    return SecondClassGraduationTarget(
      totalHours: total > 0 ? total : defaultTotalHours,
      minBaseHours: (base ?? defaultMinBaseHours).clamp(0.0, 999.0),
      studyYears: years.clamp(2, 6),
      categoryMinHours: Map<String, double>.unmodifiable({
        for (final cat in kSecondClassCategories)
          cat: hasRawMap
              ? (_parseDouble(rawMap[cat]) ?? 0).clamp(0.0, 999.0)
              : (defaultCategoryMinHours[cat] ?? 0),
      }),
      yearlyMinHours: List<double>.unmodifiable(parsedYearly),
    );
  }

  /// 安徽工程大学《2023 实施办法》官方默认毕业总学时（4 学分对应 160 学时）。
  static const double defaultTotalHours = 160;

  /// 《2023 实施办法》第八条默认最低基础学时要求。
  static const double defaultMinBaseHours = 80;

  /// 默认本科学制（4 学年）。
  static const int defaultStudyYears = 4;

  /// 《2023 实施办法》第五条默认五育最低学时（合计 160 学时）。
  static const Map<String, double> defaultCategoryMinHours = {
    '德': 40,
    '智': 40,
    '体': 25,
    '美': 25,
    '劳': 30,
  };

  /// 《2023 实施办法》第十一条默认分学年预警线（大一 64 / 大二 48 / 大三 32 / 大四补齐 16）。
  static const List<double> defaultYearlyMinHours = [64, 48, 32, 16];

  final double totalHours;
  final double minBaseHours;
  final int studyYears;
  final Map<String, double> categoryMinHours;
  final List<double> yearlyMinHours;

  bool get hasCategoryTargets => categoryMinHours.values.any((v) => v > 0);

  double minHoursFor(String category) => categoryMinHours[category] ?? 0;

  /// 指定年级（1=大一，2=大二，3=大三，4=大四）的学年预警学时线。
  double minHoursForGrade(int gradeNumber) {
    final idx = gradeNumber - 1;
    if (idx < 0) return yearlyMinHours.first;
    if (idx < yearlyMinHours.length) return yearlyMinHours[idx];
    return 0;
  }

  SecondClassGraduationTarget copyWith({
    double? totalHours,
    double? minBaseHours,
    int? studyYears,
    Map<String, double>? categoryMinHours,
    List<double>? yearlyMinHours,
  }) => SecondClassGraduationTarget(
    totalHours: totalHours ?? this.totalHours,
    minBaseHours: minBaseHours ?? this.minBaseHours,
    studyYears: studyYears ?? this.studyYears,
    categoryMinHours: categoryMinHours ?? this.categoryMinHours,
    yearlyMinHours: yearlyMinHours ?? this.yearlyMinHours,
  );

  Map<String, dynamic> toJson() => {
    'totalHours': totalHours,
    'minBaseHours': minBaseHours,
    'studyYears': studyYears,
    'categoryMinHours': categoryMinHours,
    'yearlyMinHours': yearlyMinHours,
  };
}

/// 按《2023 实施办法》第五条计算第二课堂五级制成绩等级。
String secondClassGradeRating(
  double totalHours, {
  double passHours = SecondClassGraduationTarget.defaultTotalHours,
}) {
  if (totalHours < passHours) return '不及格';
  if (totalHours > 220) return '优秀';
  if (totalHours >= 190) return '良好';
  if (totalHours > passHours) return '中等';
  return '及格';
}

/// 单个五育模块的毕业学时缺口。
class SecondClassCategoryGap {
  const SecondClassCategoryGap({
    required this.category,
    required this.earnedHours,
    required this.requiredHours,
  });

  final String category;
  final double earnedHours;
  final double requiredHours;

  double get missingHours =>
      requiredHours > earnedHours ? requiredHours - earnedHours : 0;
}

/// 单个学年的二课学时汇总与预警状态（大一 / 大二 / 大三 / 大四）。
class SecondClassAcademicYearStatus {
  const SecondClassAcademicYearStatus({
    required this.gradeNumber,
    required this.academicYear,
    required this.requiredHours,
    required this.earnedHours,
    required this.fallHours,
    required this.springHours,
    required this.baseHours,
    required this.developmentHours,
    required this.isCurrentYear,
    required this.isCompletedYear,
  });

  final int gradeNumber;
  final String academicYear;
  final double requiredHours;
  final double earnedHours;
  final double fallHours;
  final double springHours;
  final double baseHours;
  final double developmentHours;
  final bool isCurrentYear;
  final bool isCompletedYear;

  double get missingHours =>
      requiredHours > earnedHours ? requiredHours - earnedHours : 0;

  bool get isSatisfied => requiredHours <= 0 || earnedHours >= requiredHours;

  /// 已结束学年未达标，判定触发年度预警。
  bool get isWarned => isCompletedYear && !isSatisfied;

  String get gradeLabel => switch (gradeNumber) {
    1 => '一年级（大一）',
    2 => '二年级（大二）',
    3 => '三年级（大三）',
    4 => '四年级（大四）',
    _ => '第 $gradeNumber 学年',
  };

  String get shortGradeLabel => switch (gradeNumber) {
    1 => '大一',
    2 => '大二',
    3 => '大三',
    4 => '大四',
    _ => '第$gradeNumber学年',
  };
}

/// 当前学年与当前学期的实时预警评估（依据第十一条 64/48/32 机制与第十条综测挂钩规则）。
class SecondClassTermWarning {
  const SecondClassTermWarning({
    required this.gradeNumber,
    required this.academicYear,
    required this.semesterTerm,
    required this.semesterIndex,
    required this.yearTargetHours,
    required this.yearEarnedHours,
    required this.semesterTargetHours,
    required this.semesterEarnedHours,
    required this.level,
    required this.headline,
    required this.detail,
    required this.affectsComprehensiveEval,
    required this.yearlyHistory,
  });

  final int gradeNumber;
  final String academicYear;
  final String semesterTerm;

  /// 1 = 秋季（第 1 学期），2 = 春季（第 2 学期）。
  final int semesterIndex;
  final double yearTargetHours;
  final double yearEarnedHours;
  final double semesterTargetHours;
  final double semesterEarnedHours;
  final SecondClassWarningLevel level;
  final String headline;
  final String detail;

  /// 是否存在触发第十条「学年预警导致综测二课记 0 分」的风险。
  final bool affectsComprehensiveEval;
  final List<SecondClassAcademicYearStatus> yearlyHistory;

  double get yearMissingHours =>
      yearTargetHours > yearEarnedHours ? yearTargetHours - yearEarnedHours : 0;

  double get semesterMissingHours => semesterTargetHours > semesterEarnedHours
      ? semesterTargetHours - semesterEarnedHours
      : 0;

  double get yearProgress => yearTargetHours <= 0
      ? 1.0
      : (yearEarnedHours / yearTargetHours).clamp(0.0, 1.0);

  String get shortGradeLabel => switch (gradeNumber) {
    1 => '大一',
    2 => '大二',
    3 => '大三',
    4 => '大四',
    _ => '第$gradeNumber学年',
  };

  String get semesterLabel =>
      '$shortGradeLabel${semesterIndex == 1 ? '上学期' : '下学期'}';
}

/// 服务端 `/userService/getStuYjsh` 返回的汇总/毕业/实时预警分项。
class SecondClassServerWarningItem {
  const SecondClassServerWarningItem({
    required this.category,
    required this.requiredHours,
    required this.earnedHours,
  });

  factory SecondClassServerWarningItem.fromJson(Map<String, dynamic> json) =>
      SecondClassServerWarningItem(
        category: '${json['category'] ?? json['submk'] ?? ''}'.trim(),
        requiredHours: _parseDouble(json['requiredHours'] ?? json['zxs']) ?? 0,
        earnedHours: _parseDouble(json['earnedHours'] ?? json['sjzxs']) ?? 0,
      );

  final String category;
  final double requiredHours;
  final double earnedHours;

  double get missingHours =>
      requiredHours > earnedHours ? requiredHours - earnedHours : 0;

  Map<String, dynamic> toJson() => {
    'category': category,
    'requiredHours': requiredHours,
    'earnedHours': earnedHours,
  };
}

/// 服务端 `/userService/getStuYjsh` 按模块（总/基础/发展学时）预警维度。
class SecondClassServerWarningDimension {
  const SecondClassServerWarningDimension({
    required this.category,
    required this.totalActual,
    required this.totalStd,
    required this.baseActual,
    required this.baseStd,
    required this.devActual,
    required this.devStd,
  });

  factory SecondClassServerWarningDimension.fromJson(
    Map<String, dynamic> json,
  ) => SecondClassServerWarningDimension(
    category: '${json['category'] ?? json['submk'] ?? ''}'.trim(),
    totalActual: _parseDouble(json['totalActual']) ?? 0,
    totalStd: _parseDouble(json['totalStd']) ?? -1,
    baseActual: _parseDouble(json['baseActual']) ?? 0,
    baseStd: _parseDouble(json['baseStd']) ?? -1,
    devActual: _parseDouble(json['devActual']) ?? 0,
    devStd: _parseDouble(json['devStd']) ?? -1,
  );

  final String category;
  final double totalActual;
  final double totalStd;
  final double baseActual;
  final double baseStd;
  final double devActual;
  final double devStd;

  bool get totalNotReached => totalStd > 0 && totalActual < totalStd;
  bool get baseNotReached => baseStd > 0 && baseActual < baseStd;
  bool get devNotReached => devStd > 0 && devActual < devStd;
  bool get isCompleted =>
      !totalNotReached && !baseNotReached && !devNotReached;

  double get diffTotal => totalNotReached ? totalStd - totalActual : 0;
  double get diffBase => baseNotReached ? baseStd - baseActual : 0;
  double get diffDev => devNotReached ? devStd - devActual : 0;

  Map<String, dynamic> toJson() => {
    'category': category,
    'totalActual': totalActual,
    'totalStd': totalStd,
    'baseActual': baseActual,
    'baseStd': baseStd,
    'devActual': devActual,
    'devStd': devStd,
  };
}

/// 服务端 `/userService/getStuYjsh` 返回的一条官方预警记录。
class SecondClassServerWarning {
  const SecondClassServerWarning({
    required this.id,
    this.term = '',
    this.academicYear = '',
    this.remark = '',
    this.type = 0,
    this.isRealtime = false,
    this.isGraduation = false,
    this.items = const [],
    this.dimensions = const [],
  });

  factory SecondClassServerWarning.fromJson(Map<String, dynamic> json) {
    final normalized = <String, dynamic>{
      for (final e in json.entries) e.key.toLowerCase(): e.value,
    };
    final id = '${normalized['id'] ?? ''}'.trim();
    final term = '${normalized['term'] ?? normalized['xnq'] ?? ''}'.trim();
    var academicYear = '${normalized['academicyear'] ?? normalized['xn'] ?? ''}'
        .trim();
    if (academicYear.isEmpty && term.isNotEmpty) {
      final parts = term.split('-');
      if (parts.length >= 2) {
        academicYear = '${parts[0]}-${parts[1]}';
      }
    }
    final remark = '${normalized['remark'] ?? ''}'.trim();
    final type = _parseInt(normalized['type']) ?? 0;
    final isRealtime =
        normalized['isrealtime'] == true || id.toUpperCase().contains('_SSYJ');
    final isGraduation =
        normalized['isgraduation'] == true ||
        id.toUpperCase().contains('_BYYJ');

    // 先支持已序列化好的 items / dimensions
    var items = <SecondClassServerWarningItem>[
      for (final it in (normalized['items'] as List? ?? const []))
        if (it is Map)
          SecondClassServerWarningItem.fromJson(Map<String, dynamic>.from(it)),
    ];
    var dimensions = <SecondClassServerWarningDimension>[
      for (final d in (normalized['dimensions'] as List? ?? const []))
        if (d is Map)
          SecondClassServerWarningDimension.fromJson(
            Map<String, dynamic>.from(d),
          ),
    ];

    // 再解析服务端原始 JSON 字符串 detail 字段
    final rawDetail = normalized['detail'];
    Object? decodedDetail = rawDetail;
    if (rawDetail is String && rawDetail.trim().isNotEmpty) {
      try {
        decodedDetail = jsonDecode(rawDetail);
      } catch (_) {
        decodedDetail = null;
      }
    }
    if (decodedDetail is List && decodedDetail.isNotEmpty) {
      final first = decodedDetail.first;
      final isMkItem =
          first is Map &&
          first.keys.any((k) => RegExp(r'^mkitem_\d+_', caseSensitive: false)
              .hasMatch('$k'));
      if (isMkItem) {
        final groups = <String, Map<String, Object?>>{};
        for (final entry in first.entries) {
          final m = RegExp(
            r'^mkitem_(\d+)_(.+)$',
            caseSensitive: false,
          ).firstMatch('${entry.key}');
          if (m == null) continue;
          final idx = m.group(1)!;
          final field = m.group(2)!.toLowerCase();
          groups.putIfAbsent(idx, () => <String, Object?>{})[field] =
              entry.value;
        }
        final sortedKeys = groups.keys.toList()
          ..sort((a, b) => (int.tryParse(a) ?? 0).compareTo(int.tryParse(b) ?? 0));
        dimensions = [
          for (final key in sortedKeys)
            if ('${groups[key]!['submknames'] ?? ''}'.trim().isNotEmpty)
              SecondClassServerWarningDimension(
                category: '${groups[key]!['submknames']}'.trim(),
                totalActual: _parseDouble(groups[key]!['yjallxs_actual']) ?? 0,
                totalStd: _parseDouble(groups[key]!['yjallxs_std']) ?? -1,
                baseActual: _parseDouble(groups[key]!['yjxs_actual']) ?? 0,
                baseStd: _parseDouble(groups[key]!['yjxs_std']) ?? -1,
                devActual: _parseDouble(groups[key]!['yjfzxs_actual']) ?? 0,
                devStd: _parseDouble(groups[key]!['yjfzxs_std']) ?? -1,
              ),
        ];
      } else if (items.isEmpty) {
        items = [
          for (final entry in decodedDetail)
            if (entry is Map)
              SecondClassServerWarningItem.fromJson({
                for (final e in entry.entries) e.key.toLowerCase(): e.value,
              }),
        ];
      }
    }

    return SecondClassServerWarning(
      id: id,
      term: term,
      academicYear: academicYear,
      remark: remark,
      type: type,
      isRealtime: isRealtime,
      isGraduation: isGraduation,
      items: List.unmodifiable(items),
      dimensions: List.unmodifiable(dimensions),
    );
  }

  final String id;
  final String term;
  final String academicYear;
  final String remark;
  final int type;
  final bool isRealtime;
  final bool isGraduation;
  final List<SecondClassServerWarningItem> items;
  final List<SecondClassServerWarningDimension> dimensions;

  bool get isModuleWarning => dimensions.isNotEmpty;
  bool get isHistorical => !isRealtime && !isGraduation && !isModuleWarning;

  String get title {
    if (isModuleWarning) {
      return '${term.isNotEmpty ? term : academicYear} 按模块成绩预警'.trim();
    }
    if (isGraduation) return '毕业成绩预警';
    if (isRealtime) return '实时成绩预警';
    return '${academicYear.isNotEmpty ? academicYear : term} 学年汇总成绩预警'.trim();
  }

  double get totalRequired {
    if (dimensions.isNotEmpty) {
      return dimensions
          .where((d) => d.totalStd > 0)
          .fold<double>(0, (s, d) => s + d.totalStd);
    }
    return items.fold<double>(0, (s, it) => s + it.requiredHours);
  }

  double get totalMissing {
    if (dimensions.isNotEmpty) {
      return dimensions.fold<double>(0, (s, d) => s + d.diffTotal);
    }
    return items.fold<double>(0, (s, it) => s + it.missingHours);
  }

  bool get hasUnmet => dimensions.isNotEmpty
      ? dimensions.any((d) => !d.isCompleted)
      : items.any((it) => it.missingHours > 0);

  Map<String, dynamic> toJson() => {
    'id': id,
    'term': term,
    'academicYear': academicYear,
    'remark': remark,
    'type': type,
    'isRealtime': isRealtime,
    'isGraduation': isGraduation,
    'items': [for (final it in items) it.toJson()],
    'dimensions': [for (final d in dimensions) d.toJson()],
  };
}

/// 第二课堂毕业与学年/学期预警评估结果。
class SecondClassGraduationReport {
  const SecondClassGraduationReport({
    required this.level,
    required this.earnedTotalHours,
    required this.targetTotalHours,
    required this.totalMissingHours,
    required this.progress,
    required this.headline,
    required this.detail,
    this.earnedBaseHours = 0,
    this.targetBaseHours = SecondClassGraduationTarget.defaultMinBaseHours,
    this.earnedDevelopmentHours = 0,
    this.gradeRatingLabel = '不及格',
    this.enrollmentYear,
    this.currentSemester,
    this.totalSemesters,
    this.remainingSemesters,
    this.expectedHoursByNow,
    this.suggestedHoursPerSemester,
    this.serverQualified,
    this.serverWarningComment = '',
    this.categoryDeficits = const [],
    this.zeroCategories = const [],
    this.termWarning,
    this.serverWarnings = const [],
  });

  final SecondClassWarningLevel level;
  final double earnedTotalHours;
  final double targetTotalHours;
  final double totalMissingHours;
  final double progress;
  final String headline;
  final String detail;
  final double earnedBaseHours;
  final double targetBaseHours;
  final double earnedDevelopmentHours;
  final String gradeRatingLabel;
  final int? enrollmentYear;
  final int? currentSemester;
  final int? totalSemesters;
  final int? remainingSemesters;
  final double? expectedHoursByNow;
  final double? suggestedHoursPerSemester;
  final bool? serverQualified;
  final String serverWarningComment;
  final List<SecondClassCategoryGap> categoryDeficits;
  final List<String> zeroCategories;
  final SecondClassTermWarning? termWarning;
  final List<SecondClassServerWarning> serverWarnings;

  double get baseMissingHours =>
      targetBaseHours > earnedBaseHours ? targetBaseHours - earnedBaseHours : 0;

  /// 综合严重等级（取毕业预警与当前学年/学期预警中的更高等级）。
  SecondClassWarningLevel get effectiveLevel {
    final tw = termWarning;
    if (tw == null) return level;
    return tw.level.index > level.index ? tw.level : level;
  }

  /// 年级与剩余学期摘要（例如「2024 级 · 距毕业约 3 学期」）。
  String? get gradeProgressLabel {
    if (enrollmentYear == null || remainingSemesters == null) return null;
    if (remainingSemesters == 0) return '$enrollmentYear 级 · 毕业学期';
    return '$enrollmentYear 级 · 距毕业约 $remainingSemesters 学期';
  }
}

/// 解析 `YYYY-YYYY-N` 格式的学年学期（如 `2025-2026-1` -> `(2025, 1)`）。
({int startYear, int semester})? parseSecondClassTerm(String raw) {
  final m = RegExp(r'^(\d{4})-(\d{4})-([12])$').firstMatch(raw.trim());
  if (m == null) return null;
  final start = int.tryParse(m.group(1)!);
  final sem = int.tryParse(m.group(3)!);
  if (start == null || sem == null) return null;
  return (startYear: start, semester: sem);
}

/// 按《2023 实施办法》第十一条（大一 64 / 大二 48 / 大三 32）实时测算当前学年与学期预警。
SecondClassTermWarning? evaluateSecondClassTermWarning({
  required SecondClassCreditSummary credits,
  required SecondClassProfile profile,
  required SecondClassGraduationTarget target,
  required double totalMissingHours,
  DateTime? now,
}) {
  final year = _resolveEnrollmentYear(profile);
  if (year == null) return null;

  final clock = now ?? DateTime.now();
  // 学年按 9 月起算（9~1 月为第 1 学期/秋，2~8 月为第 2 学期/春）。
  final currentFallYear = clock.month >= 9 ? clock.year : clock.year - 1;
  final currentSemIdx = (clock.month >= 2 && clock.month <= 8) ? 2 : 1;
  final rawGrade = currentFallYear - year + 1;
  final studyYears = target.studyYears.clamp(2, 6);
  final gradeNumber = rawGrade.clamp(1, studyYears);
  final activeFallYear = year + gradeNumber - 1;
  final academicYear = '$activeFallYear-${activeFallYear + 1}';
  final semesterTerm = '$academicYear-$currentSemIdx';

  // 若已有明细但全量缺少学期标签 xnxq，不误判本学年为 0 学时。
  final hasAnyTerm = credits.items.any(
    (item) => parseSecondClassTerm(item.term) != null,
  );
  if (credits.items.isNotEmpty && !hasAnyTerm) return null;

  final fallHoursByYear = <int, double>{};
  final springHoursByYear = <int, double>{};
  final baseHoursByYear = <int, double>{};
  final devHoursByYear = <int, double>{};
  for (final item in credits.items) {
    final parsed = parseSecondClassTerm(item.term);
    if (parsed == null) continue;
    final y = parsed.startYear;
    if (parsed.semester == 1) {
      fallHoursByYear[y] = (fallHoursByYear[y] ?? 0) + item.hours;
    } else {
      springHoursByYear[y] = (springHoursByYear[y] ?? 0) + item.hours;
    }
    baseHoursByYear[y] = (baseHoursByYear[y] ?? 0) + item.baseHours;
    devHoursByYear[y] = (devHoursByYear[y] ?? 0) + item.developmentHours;
  }

  final history = <SecondClassAcademicYearStatus>[];
  for (var g = 1; g <= gradeNumber; g++) {
    final y = year + g - 1;
    final fallH = fallHoursByYear[y] ?? 0;
    final springH = springHoursByYear[y] ?? 0;
    final earned = fallH + springH;
    final isCurrent = g == gradeNumber;
    final isCompleted = g < gradeNumber;
    final req = g >= studyYears
        ? (totalMissingHours <= 0
              ? 0.0
              : (totalMissingHours > target.minHoursForGrade(g)
                    ? totalMissingHours
                    : target.minHoursForGrade(g)))
        : target.minHoursForGrade(g);
    history.add(
      SecondClassAcademicYearStatus(
        gradeNumber: g,
        academicYear: '$y-${y + 1}',
        requiredHours: req,
        earnedHours: earned,
        fallHours: fallH,
        springHours: springH,
        baseHours: baseHoursByYear[y] ?? 0,
        developmentHours: devHoursByYear[y] ?? 0,
        isCurrentYear: isCurrent,
        isCompletedYear: isCompleted,
      ),
    );
  }

  final currentYearStatus = history.last;
  final yearTarget = currentYearStatus.requiredHours;
  final yearEarned = currentYearStatus.earnedHours;
  final semEarned = currentSemIdx == 1
      ? currentYearStatus.fallHours
      : currentYearStatus.springHours;
  // 上学期建议完成学年目标一半；下学期则以学年累计达标为目标（需补齐余下差额）。
  final semTarget = yearTarget <= 0
      ? 0.0
      : (currentSemIdx == 1
            ? yearTarget / 2
            : (yearTarget > currentYearStatus.fallHours
                  ? yearTarget - currentYearStatus.fallHours
                  : 0.0));
  final yearMissing = yearTarget > yearEarned ? yearTarget - yearEarned : 0.0;
  final isLateSpring =
      currentSemIdx == 2 && (clock.month >= 5 && clock.month <= 8);
  final isLateFall =
      currentSemIdx == 1 && (clock.month == 12 || clock.month == 1);

  SecondClassWarningLevel level;
  String headline;
  String detail;
  var affectsZongce = false;

  if (yearTarget <= 0 || yearMissing <= 0) {
    level = SecondClassWarningLevel.qualified;
    headline = '本学年学时已达标';
    detail = yearTarget <= 0
        ? '累计学时已满足毕业总要求，无需额外补齐学年学时'
        : '${currentYearStatus.shortGradeLabel}已修 ${formatSecondClassHours(yearEarned)} / ${formatSecondClassHours(yearTarget)} 学时，通过年度预警线';
  } else if (currentSemIdx == 2 && isLateSpring) {
    level = SecondClassWarningLevel.urgent;
    affectsZongce = true;
    headline = '本学年学时告急，临近 9 月学院汇总预警';
    detail =
        '${currentYearStatus.shortGradeLabel}要求 ${formatSecondClassHours(yearTarget)} 学时，目前还差 ${formatSecondClassHours(yearMissing)} 学时（受到学年预警时，综测二课成绩将计 0 分）';
  } else if (currentSemIdx == 2 && yearEarned < yearTarget * 0.6) {
    level = SecondClassWarningLevel.urgent;
    affectsZongce = true;
    headline = '下学期缺口偏大，存在学年预警风险';
    detail =
        '${currentYearStatus.shortGradeLabel}已修 ${formatSecondClassHours(yearEarned)} / ${formatSecondClassHours(yearTarget)} 学时，本学期需再修 ${formatSecondClassHours(yearMissing)} 学时（受到预警将影响学年综测）';
  } else if (currentSemIdx == 2) {
    level = SecondClassWarningLevel.attention;
    affectsZongce = true;
    headline = '本学期还差 ${formatSecondClassHours(yearMissing)} 学时达学年线';
    detail =
        '${currentYearStatus.shortGradeLabel}学年预警线为 ${formatSecondClassHours(yearTarget)} 学时，当前累计 ${formatSecondClassHours(yearEarned)} 学时，建议 9 月汇总前补齐';
  } else if (semEarned >= semTarget) {
    level = SecondClassWarningLevel.onTrack;
    headline = '本学期进度已达半程目标';
    detail =
        '${currentYearStatus.shortGradeLabel}上学期已修 ${formatSecondClassHours(semEarned)} 学时（参考半程 ${formatSecondClassHours(semTarget)} 学时），全学年还需 ${formatSecondClassHours(yearMissing)} 学时';
  } else if (isLateFall && semEarned < semTarget * 0.5) {
    level = SecondClassWarningLevel.urgent;
    affectsZongce = true;
    headline = '上学期末学时严重偏低，下学期压力较大';
    detail =
        '${currentYearStatus.shortGradeLabel}上学期仅修 ${formatSecondClassHours(semEarned)} 学时，距半程 ${formatSecondClassHours(semTarget)} 学时差距较大（全学年需 ${formatSecondClassHours(yearTarget)} 学时）';
  } else {
    level = SecondClassWarningLevel.attention;
    affectsZongce = true;
    headline = '本学期进度略低于半程建议';
    detail =
        '${currentYearStatus.shortGradeLabel}上学期已修 ${formatSecondClassHours(semEarned)} / 参考 ${formatSecondClassHours(semTarget)} 学时，全学年目标 ${formatSecondClassHours(yearTarget)} 学时';
  }

  return SecondClassTermWarning(
    gradeNumber: gradeNumber,
    academicYear: academicYear,
    semesterTerm: semesterTerm,
    semesterIndex: currentSemIdx,
    yearTargetHours: yearTarget,
    yearEarnedHours: yearEarned,
    semesterTargetHours: semTarget,
    semesterEarnedHours: semEarned,
    level: level,
    headline: headline,
    detail: detail,
    affectsComprehensiveEval: affectsZongce,
    yearlyHistory: List.unmodifiable(history),
  );
}

/// 按「服务端状态 + 年级/学期进度 + 五育短板 + 基础学时」综合评估第二课堂预警状态。
SecondClassGraduationReport evaluateSecondClassGraduation({
  required SecondClassCreditSummary credits,
  required SecondClassProfile profile,
  required SecondClassGraduationTarget target,
  List<SecondClassServerWarning> serverWarnings = const [],
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final safeTarget = target.totalHours > 0
      ? target.totalHours
      : SecondClassGraduationTarget.defaultTotalHours;
  final earnedTotal = credits.totalHours;
  final totalMissing = safeTarget > earnedTotal ? safeTarget - earnedTotal : 0.0;
  final progress = (earnedTotal / safeTarget).clamp(0.0, 1.0);

  final earnedBase = profile.baseHours ?? credits.totalBaseHours;
  final earnedDev = profile.developmentHours ?? credits.totalDevelopmentHours;
  final targetBase = target.minBaseHours;
  final baseMissing = targetBase > earnedBase ? targetBase - earnedBase : 0.0;
  final gradeRating = secondClassGradeRating(earnedTotal, passHours: safeTarget);

  final deficits = <SecondClassCategoryGap>[];
  final zeroCats = <String>[];
  for (final cat in kSecondClassCategories) {
    final earned = credits.categoryHours[cat] ?? 0.0;
    final required = target.minHoursFor(cat);
    if (required > 0 && earned < required) {
      deficits.add(
        SecondClassCategoryGap(
          category: cat,
          earnedHours: earned,
          requiredHours: required,
        ),
      );
    }
    if (earned <= 0) {
      zeroCats.add(cat);
    }
  }

  final year = _resolveEnrollmentYear(profile);
  final totalSemesters = target.studyYears.clamp(2, 6) * 2;
  int? currentSemester;
  int? remainingSemesters;
  double? expectedByNow;
  if (year != null) {
    final fallStartYear = clock.month >= 9 ? clock.year : clock.year - 1;
    final isSpring = clock.month >= 2 && clock.month <= 8;
    final rawSem = (fallStartYear - year) * 2 + (isSpring ? 2 : 1);
    currentSemester = rawSem.clamp(1, totalSemesters);
    remainingSemesters = (totalSemesters - currentSemester).clamp(
      0,
      totalSemesters,
    );
    expectedByNow = safeTarget * (currentSemester / totalSemesters);
  }
  final activeSemestersLeft = remainingSemesters == null
      ? null
      : (remainingSemesters <= 0 ? 1 : remainingSemesters);
  final perSemester = totalMissing > 0 && activeSemestersLeft != null
      ? totalMissing / activeSemestersLeft
      : null;

  final termWarning = evaluateSecondClassTermWarning(
    credits: credits,
    profile: profile,
    target: target,
    totalMissingHours: totalMissing,
    now: clock,
  );

  final serverComment = profile.serverWarningComment.trim();
  final localSatisfied =
      totalMissing <= 0 && deficits.isEmpty && baseMissing <= 0;

  SecondClassWarningLevel level;
  String headline;
  String detail;

  if (serverComment.isNotEmpty) {
    level = (remainingSemesters != null && remainingSemesters <= 2)
        ? SecondClassWarningLevel.urgent
        : SecondClassWarningLevel.attention;
    headline = '系统提示未达标，请尽快补齐';
    detail = '官方说明：$serverComment';
  } else if (profile.serverQualified == true && localSatisfied) {
    level = SecondClassWarningLevel.qualified;
    headline = '已达到毕业要求（预测：$gradeRating）';
    detail =
        '系统已标记达标，累计 ${formatSecondClassHours(earnedTotal)} / ${formatSecondClassHours(safeTarget)} 学时';
  } else if (profile.serverQualified == true && !localSatisfied) {
    level = SecondClassWarningLevel.attention;
    headline = '系统已达标，距当前设置标准仍有缺口';
    detail = _buildGapDetail(
      totalMissing: totalMissing,
      baseMissing: baseMissing,
      deficits: deficits,
      perSemester: perSemester,
      zeroCats: zeroCats,
      progress: progress,
    );
  } else if (localSatisfied) {
    level = SecondClassWarningLevel.qualified;
    headline = '已达 ${formatSecondClassHours(safeTarget)} 学时毕业标准（预测：$gradeRating）';
    detail = profile.serverQualified == false
        ? '已满足总学时、基础学时及五育下限（系统毕业终审暂未标记达标，请留意学院细则）'
        : '累计 ${formatSecondClassHours(earnedTotal)} 学时，可继续冲击更高五级制等级';
  } else {
    final isSeniorUrgent = remainingSemesters != null && remainingSemesters <= 1;
    final isJuniorHeavyGap =
        remainingSemesters != null &&
        remainingSemesters <= 2 &&
        (totalMissing >= 40 || deficits.isNotEmpty || baseMissing >= 20);
    final isSeverelyBehind =
        expectedByNow != null && earnedTotal < expectedByNow * 0.55;
    final isModeratelyBehind =
        expectedByNow != null && earnedTotal < expectedByNow * 0.85;
    // 总学时已满或进入高年级/进度过半后仍有明显分项/基础学时短板时才升为「建议加快」，避免大一正常修读被误报。
    final hasActionableDeficit =
        (totalMissing <= 0 && (deficits.isNotEmpty || baseMissing > 0)) ||
        (progress >= 0.65 && deficits.isNotEmpty) ||
        (expectedByNow == null && deficits.isNotEmpty && totalMissing <= 0);

    if (isSeniorUrgent || isJuniorHeavyGap || isSeverelyBehind) {
      level = SecondClassWarningLevel.urgent;
      headline = isSeniorUrgent
          ? '临近毕业仍有学时缺口，需优先补齐'
          : '进度明显落后，存在毕业风险';
    } else if (isModeratelyBehind ||
        hasActionableDeficit ||
        (expectedByNow == null && progress < 0.6)) {
      level = SecondClassWarningLevel.attention;
      headline = totalMissing <= 0 && deficits.isNotEmpty
          ? '总学时已满，但五育分项存在缺口'
          : totalMissing <= 0 && baseMissing > 0
          ? '总学时已满，基础学时尚未达 80 学时'
          : '当前进度略慢，建议加快修读';
    } else {
      level = SecondClassWarningLevel.onTrack;
      headline = '毕业学时稳步推进中';
    }
    detail = _buildGapDetail(
      totalMissing: totalMissing,
      baseMissing: baseMissing,
      deficits: deficits,
      perSemester: perSemester,
      zeroCats: zeroCats,
      progress: progress,
    );
  }

  return SecondClassGraduationReport(
    level: level,
    earnedTotalHours: earnedTotal,
    targetTotalHours: safeTarget,
    totalMissingHours: totalMissing,
    progress: progress,
    headline: headline,
    detail: detail,
    earnedBaseHours: earnedBase,
    targetBaseHours: targetBase,
    earnedDevelopmentHours: earnedDev,
    gradeRatingLabel: gradeRating,
    enrollmentYear: year,
    currentSemester: currentSemester,
    totalSemesters: year != null ? totalSemesters : null,
    remainingSemesters: remainingSemesters,
    expectedHoursByNow: expectedByNow,
    suggestedHoursPerSemester: perSemester,
    serverQualified: profile.serverQualified,
    serverWarningComment: serverComment,
    categoryDeficits: List.unmodifiable(deficits),
    zeroCategories: List.unmodifiable(zeroCats),
    termWarning: termWarning,
    serverWarnings: List.unmodifiable(serverWarnings),
  );
}

int? _resolveEnrollmentYear(SecondClassProfile profile) {
  final nj = profile.enrollmentYear;
  if (nj != null && nj >= 2015 && nj <= 2040) return nj;
  final m = RegExp(r'^(20\d{2})').firstMatch(profile.studentId.trim());
  if (m != null) {
    final parsed = int.tryParse(m.group(1)!);
    if (parsed != null && parsed >= 2015 && parsed <= 2040) return parsed;
  }
  return null;
}

String _buildGapDetail({
  required double totalMissing,
  required double baseMissing,
  required List<SecondClassCategoryGap> deficits,
  required double? perSemester,
  required List<String> zeroCats,
  required double progress,
}) {
  final parts = <String>[];
  if (totalMissing > 0) {
    parts.add('总学时还差 ${formatSecondClassHours(totalMissing)} 学时');
  }
  if (perSemester != null && totalMissing > 0) {
    parts.add('后续每学期建议修 ${formatSecondClassHours(perSemester)} 学时');
  }
  if (baseMissing > 0 && (totalMissing <= 0 || progress >= 0.5)) {
    parts.add('基础学时还差 ${formatSecondClassHours(baseMissing)} 学时');
  }
  if (deficits.isNotEmpty && (totalMissing <= 0 || progress >= 0.5)) {
    final gapText = deficits
        .map((g) => '${g.category}育差 ${formatSecondClassHours(g.missingHours)}')
        .join('、');
    parts.add('分项缺口：$gapText');
  } else if (zeroCats.isNotEmpty && progress >= 0.4) {
    parts.add('${zeroCats.map((c) => '$c育').join('、')}暂为 0 学时，建议均衡修读');
  }
  return parts.join('；');
}

// ────────────────────────── 二课审批模型 ──────────────────────────

/// 审批状态（对应 `/wxController/flow` 的 `spzt` 参数）。
enum SecondClassApprovalStatus {
  /// 待审核（`spzt=0`）。
  pending(0, '待办', '待审核'),

  /// 已通过（`spzt=1`）。
  approved(1, '已通过', '已通过'),

  /// 未通过 / 已拒绝（`spzt=2`）。
  rejected(2, '未通过', '已拒绝');

  const SecondClassApprovalStatus(this.code, this.tabLabel, this.badgeLabel);
  final int code;
  final String tabLabel;
  final String badgeLabel;

  static SecondClassApprovalStatus fromCode(int? code) => switch (code) {
    1 => SecondClassApprovalStatus.approved,
    2 => SecondClassApprovalStatus.rejected,
    _ => SecondClassApprovalStatus.pending,
  };
}

/// 审批类型元信息（对齐官方 `page_sy/approve/approve` 的 33 种 `APTYPE`）。
class SecondClassApprovalTypeMeta {
  const SecondClassApprovalTypeMeta(this.label, this.webPath);
  final String label;
  final String webPath;
}

/// 官方审批 `APTYPE` 到中文名称和网页详情路由的映射表。
const Map<int, SecondClassApprovalTypeMeta> kSecondClassApprovalTypes = {
  0: SecondClassApprovalTypeMeta('活动申请', '/ActivitySp'),
  1: SecondClassApprovalTypeMeta('招新名单确认', '/OrgSp'),
  2: SecondClassApprovalTypeMeta('活动结果认定申请', '/ActivityResultSp'),
  3: SecondClassApprovalTypeMeta('成员异动', '/OrgSp'),
  4: SecondClassApprovalTypeMeta('结果认定申请', '/XfApplySp'),
  5: SecondClassApprovalTypeMeta('新增组织审批', '/OrgAddSp'),
  6: SecondClassApprovalTypeMeta('管理人审批', '/OrgActionSp'),
  7: SecondClassApprovalTypeMeta('干部竞选', '/OrgSp'),
  8: SecondClassApprovalTypeMeta('换届', '/OrgSp'),
  9: SecondClassApprovalTypeMeta('删除组织', '/OrgActionSp'),
  10: SecondClassApprovalTypeMeta('评奖评优', '/PjpySp'),
  11: SecondClassApprovalTypeMeta('组织冻结', '/OrgActionSp'),
  12: SecondClassApprovalTypeMeta('组织解冻', '/OrgActionSp'),
  13: SecondClassApprovalTypeMeta('学生请假', '/XsqjSp'),
  14: SecondClassApprovalTypeMeta('入团申请', ''),
  15: SecondClassApprovalTypeMeta('其他', '/kcsbsp'),
  16: SecondClassApprovalTypeMeta('任职认定申请', '/XfApplySp'),
  17: SecondClassApprovalTypeMeta('教师工作量申报', '/WorkloadApplySp'),
  18: SecondClassApprovalTypeMeta('组织年审', '/ZznszcSp'),
  19: SecondClassApprovalTypeMeta('组织信息变更', '/ZzBgSp'),
  20: SecondClassApprovalTypeMeta('自主注册组织', '/OrgAddSp'),
  21: SecondClassApprovalTypeMeta('组织注销', '/OrgActionSp'),
  22: SecondClassApprovalTypeMeta('组织合并', '/OrghbSp'),
  23: SecondClassApprovalTypeMeta('社团先进个人', '/OrgStpySp'),
  24: SecondClassApprovalTypeMeta('社团优秀干部', '/OrgStpySp'),
  25: SecondClassApprovalTypeMeta('社团活动奖学金', '/OrgStpySp'),
  26: SecondClassApprovalTypeMeta('学分制社团', '/OrgXfzstSp'),
  27: SecondClassApprovalTypeMeta('社团学分课程', '/OrgSbkcSp'),
  28: SecondClassApprovalTypeMeta('场地申请', '/OrgCdsqSp'),
  29: SecondClassApprovalTypeMeta('免修申请', '/MkmxSp'),
  30: SecondClassApprovalTypeMeta('课程发布', '/ActivitySp'),
  31: SecondClassApprovalTypeMeta('成绩补录', '/cjblSp'),
  32: SecondClassApprovalTypeMeta('活动补录认定', '/ActivityResultSp'),
};

/// 单条二课审批列表项（来自 `GET /wxController/flow`）。
class SecondClassApprovalItem {
  const SecondClassApprovalItem({
    required this.nodeId,
    required this.relativeId,
    required this.apType,
    required this.title,
    required this.status,
    this.orgName = '',
    this.orgId = '',
    this.createdAt = '',
    this.advice = '',
    this.rawRecordStatus,
  });

  factory SecondClassApprovalItem.fromJson(Map<String, dynamic> json) {
    final apType = _parseInt(json['APTYPE'] ?? json['apType']) ?? -1;
    final spzt = _parseInt(json['SPZT'] ?? json['spzt']) ?? 0;
    return SecondClassApprovalItem(
      nodeId: _firstNonEmpty(json, const ['ID', 'id', 'nodeId']),
      relativeId: _firstNonEmpty(json, const ['RELATIVEID', 'relativeId']),
      apType: apType,
      title: _firstNonEmpty(json, const ['TITLE', 'title']).isEmpty
          ? '未命名审批'
          : _firstNonEmpty(json, const ['TITLE', 'title']),
      status: SecondClassApprovalStatus.fromCode(spzt),
      orgName: apType == 20
          ? '个人申请'
          : _firstNonEmpty(json, const ['ZZMC', 'zzmc', 'orgName']),
      orgId: _firstNonEmpty(json, const ['ZZBH', 'zzbh', 'orgId']),
      createdAt: _firstNonEmpty(json, const ['CREATETIME', 'createdAt']),
      advice: _firstNonEmpty(json, const ['SPYJ', 'spyj', 'advice']),
      rawRecordStatus: _parseInt(json['STATUS'] ?? json['status']),
    );
  }

  final String nodeId;
  final String relativeId;
  final int apType;
  final String title;
  final SecondClassApprovalStatus status;
  final String orgName;
  final String orgId;
  final String createdAt;
  final String advice;
  final int? rawRecordStatus;

  String get typeLabel => kSecondClassApprovalTypes[apType]?.label ?? '其他';

  String get webPath => kSecondClassApprovalTypes[apType]?.webPath ?? '';

  /// 是否已失效（官方前端判断 `STATUS == -1` 或无对应路由）。
  bool get isInvalid => rawRecordStatus == -1 || webPath.isEmpty;

  /// 活动申请 / 课程发布在官方网页端可能需要手写电子签名。
  bool get mayNeedSignature => apType == 0 || apType == 30;
}

/// 审批流程历史节点（来自 `GET /wxController/processInfo`）。
class SecondClassApprovalProcessNode {
  const SecondClassApprovalProcessNode({
    required this.role,
    required this.statusText,
    this.time = '',
    this.advice = '',
  });

  factory SecondClassApprovalProcessNode.fromJson(Map<String, dynamic> json) =>
      SecondClassApprovalProcessNode(
        role: _firstNonEmpty(json, const ['JS', 'js', 'role']),
        statusText: _firstNonEmpty(json, const ['SPZT', 'spzt', 'statusText']),
        time: _firstNonEmpty(json, const ['SPTIME', 'sptime', 'time']),
        advice: _firstNonEmpty(json, const ['SPYJ', 'spyj', 'advice']),
      );

  final String role;
  final String statusText;
  final String time;
  final String advice;
}

/// 组织审批中的人员变动项（来自 `GET /wxController/actionDetail`）。
class SecondClassApprovalMemberChange {
  const SecondClassApprovalMemberChange({
    required this.name,
    required this.studentId,
    required this.roleName,
  });

  factory SecondClassApprovalMemberChange.fromJson(
    Map<String, dynamic> json,
  ) => SecondClassApprovalMemberChange(
    name: _firstNonEmpty(json, const ['XM', 'xm', 'name']),
    studentId: _firstNonEmpty(json, const ['XH', 'xh', 'studentId']),
    roleName: _firstNonEmpty(json, const ['JSMC', 'jsmc', 'roleName']),
  );

  final String name;
  final String studentId;
  final String roleName;
}

/// 审批详情聚合数据（支持活动申请/结果认定/自主申报/组织事务 + 通用流程进度）。
class SecondClassApprovalDetail {
  const SecondClassApprovalDetail({
    required this.item,
    this.summaryFields = const [],
    this.description = '',
    this.imageUrls = const [],
    this.processNodes = const [],
    this.memberChanges = const [],
    this.activity,
  });

  final SecondClassApprovalItem item;
  final List<({String label, String value})> summaryFields;
  final String description;
  final List<String> imageUrls;
  final List<SecondClassApprovalProcessNode> processNodes;
  final List<SecondClassApprovalMemberChange> memberChanges;
  final SecondClassActivity? activity;
}

// ────────────────────────── 自选成绩单模型 ──────────────────────────

/// 自选成绩单候选记录（来自 `GET /wxController/getGrcjList`，支持竞赛与任职最多各选 5 条）。
class SecondClassTranscriptRecord {
  const SecondClassTranscriptRecord({
    required this.id,
    required this.activityName,
    this.award = '',
    this.baseHours = 0,
    this.developmentHours = 0,
    this.selectedType = '',
  });

  factory SecondClassTranscriptRecord.fromJson(Map<String, dynamic> json) =>
      SecondClassTranscriptRecord(
        id: _firstNonEmpty(json, const ['id', 'ID']),
        activityName: _firstNonEmpty(json, const ['hdmc', 'HDMC', 'name']),
        award: _firstNonEmpty(json, const ['jx', 'JX', 'award']),
        baseHours: _parseDouble(json['xs'] ?? json['XS']) ?? 0,
        developmentHours: _parseDouble(json['fzxs'] ?? json['FZXS']) ?? 0,
        selectedType: _firstNonEmpty(json, const ['zxlx', 'ZXLX']),
      );

  final String id;
  final String activityName;
  final String award;
  final double baseHours;
  final double developmentHours;

  /// 已归属自选类别：`'竞赛'`、`'任职'` 或空串。
  final String selectedType;

  String get displayLabel {
    final title = award.isNotEmpty ? '$activityName - $award' : activityName;
    return '$title（基础 ${formatSecondClassHours(baseHours)} / 发展 ${formatSecondClassHours(developmentHours)} 学时）';
  }
}

// ────────────────── 多重认定、课程记录、评价与系统通知详情 ──────────────────

/// 活动单个学时认定档位（来自 `GET /wxController/getActivity` 的 `data.credit`）。
class SecondClassCreditTier {
  const SecondClassCreditTier({
    this.id = '',
    required this.label,
    this.baseHours = 0,
    this.developmentHours = 0,
  });

  factory SecondClassCreditTier.fromJson(Map<String, dynamic> json) =>
      SecondClassCreditTier(
        id: _firstNonEmpty(json, const ['id', 'ID']),
        label: _firstNonEmpty(json, const [
          'description',
          'DESCRIPTION',
          'label',
          'jx',
          'JX',
        ]),
        baseHours:
            _parseDouble(json['score'] ?? json['SCORE'] ?? json['baseHours']) ??
            0,
        developmentHours:
            _parseDouble(
              json['fzxs'] ?? json['FZXS'] ?? json['developmentHours'],
            ) ??
            0,
      );

  final String id;
  final String label;
  final double baseHours;
  final double developmentHours;

  double get totalHours => baseHours + developmentHours;

  Map<String, dynamic> toJson() => {
    if (id.isNotEmpty) 'id': id,
    'label': label,
    'baseHours': baseHours,
    'developmentHours': developmentHours,
  };
}

/// 课程记录：单条报名记录（来自 `POST /acinfoService/getActivityEnrol`）。
class SecondClassEnrolRecord {
  const SecondClassEnrolRecord({required this.label, this.statusText = ''});

  factory SecondClassEnrolRecord.fromJson(Map<String, dynamic> json) =>
      SecondClassEnrolRecord(
        label: _firstNonEmpty(json, const ['VALUE', 'value', 'XM', 'xm']),
        statusText: _firstNonEmpty(json, const ['SPZT', 'spzt', 'status']),
      );

  final String label;
  final String statusText;
}

/// 课程记录：单条签到记录（来自 `POST /acinfoService/getPersonQdJl` 的 `qddata`）。
class SecondClassSignInRecord {
  const SecondClassSignInRecord({required this.name, this.time = ''});

  factory SecondClassSignInRecord.fromJson(Map<String, dynamic> json) =>
      SecondClassSignInRecord(
        name: _firstNonEmpty(json, const ['CYRXM', 'cyrxm', 'XM', 'xm']),
        time: _firstNonEmpty(json, const ['CYSJ', 'cysj', 'time']),
      );

  final String name;
  final String time;
}

/// 课程记录：签到记录分页结果（含本人累计签到次数 `qdcs`）。
class SecondClassSignInPage {
  const SecondClassSignInPage({
    this.mySignInCount = 0,
    this.records = const [],
  });

  final int mySignInCount;
  final List<SecondClassSignInRecord> records;
}

/// 课程记录：单条成绩公示记录（来自 `POST /acinfoService/getAcCj`）。
class SecondClassGradeRecord {
  const SecondClassGradeRecord({
    required this.name,
    this.award = '',
    this.baseHours = 0,
    this.developmentHours = 0,
  });

  factory SecondClassGradeRecord.fromJson(Map<String, dynamic> json) =>
      SecondClassGradeRecord(
        name: _firstNonEmpty(json, const ['XM', 'xm', 'name']),
        award: _firstNonEmpty(json, const ['JX', 'jx', 'award']),
        baseHours: _parseDouble(json['XS'] ?? json['xs']) ?? 0,
        developmentHours: _parseDouble(json['FZXS'] ?? json['fzxs']) ?? 0,
      );

  final String name;
  final String award;
  final double baseHours;
  final double developmentHours;
}

/// 课程评价：单条评价记录（来自 `POST /wxController/getAEvaluate`）。
class SecondClassEvaluationItem {
  const SecondClassEvaluationItem({
    required this.content,
    this.createdAt = '',
    this.star,
  });

  factory SecondClassEvaluationItem.fromJson(Map<String, dynamic> json) =>
      SecondClassEvaluationItem(
        content: _firstNonEmpty(json, const ['name', 'NAME', 'evaluate']),
        createdAt: _firstNonEmpty(json, const [
          'createdatetime',
          'CREATEDATETIME',
          'createdAt',
        ]),
        star: _parseDouble(json['star'] ?? json['STAR']),
      );

  final String content;
  final String createdAt;
  final double? star;
}

/// 课程评价候选标签（评价标签 `getPjBq` / 课程标签 `getKcBq`）。
class SecondClassEvalTag {
  const SecondClassEvalTag({required this.key, required this.label});

  factory SecondClassEvalTag.fromJson(Map<String, dynamic> json) =>
      SecondClassEvalTag(
        key: _firstNonEmpty(json, const ['key', 'KEY', 'id', 'ID']),
        label: _firstNonEmpty(json, const ['value', 'VALUE', 'name', 'NAME']),
      );

  final String key;
  final String label;
}

/// 通知富文本结构化段落块，便于在浅深色原生界面干净排版展示。
enum SecondClassContentBlockType { heading, paragraph, image }

class SecondClassContentBlock {
  const SecondClassContentBlock({
    required this.type,
    required this.text,
  });

  final SecondClassContentBlockType type;
  final String text;
}

/// 系统通知完整详情（来自 `GET /wxController/getMessageById`）。
class SecondClassNoticeDetail {
  const SecondClassNoticeDetail({
    required this.id,
    required this.title,
    this.publisher = '',
    this.publishedAt = '',
    this.htmlContent = '',
  });

  factory SecondClassNoticeDetail.fromJson(
    Map<String, dynamic> json, {
    String fallbackId = '',
  }) => SecondClassNoticeDetail(
    id: _firstNonEmpty(json, const ['ID', 'id']).isNotEmpty
        ? _firstNonEmpty(json, const ['ID', 'id'])
        : fallbackId,
    title: _firstNonEmpty(json, const ['TITLE', 'title']),
    publisher: _firstNonEmpty(json, const ['ZZMC', 'zzmc', 'depart']),
    publishedAt: _firstNonEmpty(json, const ['NEWSDATE', 'newsdate']),
    htmlContent: _firstNonEmpty(json, const [
      'NEWSCONTENT',
      'newscontent',
      'content',
      'CONTENT',
    ]),
  );

  final String id;
  final String title;
  final String publisher;
  final String publishedAt;
  final String htmlContent;

  List<SecondClassContentBlock> get blocks =>
      parseSecondClassHtmlBlocks(htmlContent);
}

/// 将第二课堂系统通知的 HTML 正文解析为段落、标题与图片块，并解码常见 HTML 实体。
List<SecondClassContentBlock> parseSecondClassHtmlBlocks(
  String rawHtml, {
  String Function(String src)? resolveImageUrl,
}) {
  final source = rawHtml.trim();
  if (source.isEmpty) return const [];
  // 移除 script/style 块避免源码泄入正文。
  var cleaned = source
      .replaceAll(
        RegExp(r'<(script|style)\b[^>]*>[\s\S]*?</\1>', caseSensitive: false),
        '',
      )
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');

  // 将 <img> 转为独立占位标记，便于保留图文顺序。
  final imgPattern = RegExp(
    r'''<img\b[^>]*\bsrc\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s>]+))[^>]*>''',
    caseSensitive: false,
  );
  cleaned = cleaned.replaceAllMapped(imgPattern, (m) {
    final rawSrc = (m.group(1) ?? m.group(2) ?? m.group(3) ?? '').trim();
    if (rawSrc.isEmpty || rawSrc.startsWith('data:')) return '\n';
    final resolved = resolveImageUrl != null ? resolveImageUrl(rawSrc) : rawSrc;
    return '\n[[IMG:$resolved]]\n';
  });

  // 标题标签转占位标记，段落与换行转双换行/单换行。
  cleaned = cleaned.replaceAllMapped(
    RegExp(r'<h[1-6]\b[^>]*>([\s\S]*?)</h[1-6]>', caseSensitive: false),
    (m) => '\n[[H:${m.group(1) ?? ''}]]\n',
  );
  cleaned = cleaned
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</(p|div|li|tr|section|article)>', caseSensitive: false), '\n\n')
      .replaceAll(RegExp(r'<li\b[^>]*>', caseSensitive: false), '• ')
      .replaceAll(RegExp(r'</(td|th)>', caseSensitive: false), '  ')
      .replaceAll(RegExp(r'<[^>]+>'), '');

  cleaned = _decodeHtmlEntities(cleaned);

  final blocks = <SecondClassContentBlock>[];
  for (final rawPart in cleaned.split(RegExp(r'\n{2,}'))) {
    for (final line in rawPart.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.startsWith('[[IMG:') && trimmed.endsWith(']]')) {
        final url = trimmed.substring(6, trimmed.length - 2).trim();
        if (url.isNotEmpty) {
          blocks.add(
            SecondClassContentBlock(
              type: SecondClassContentBlockType.image,
              text: url,
            ),
          );
        }
        continue;
      }
      if (trimmed.startsWith('[[H:') && trimmed.endsWith(']]')) {
        final heading = _decodeHtmlEntities(
          trimmed.substring(4, trimmed.length - 2).replaceAll(RegExp(r'<[^>]+>'), ''),
        ).trim();
        if (heading.isNotEmpty) {
          blocks.add(
            SecondClassContentBlock(
              type: SecondClassContentBlockType.heading,
              text: heading,
            ),
          );
        }
        continue;
      }
      blocks.add(
        SecondClassContentBlock(
          type: SecondClassContentBlockType.paragraph,
          text: trimmed,
        ),
      );
    }
  }
  return blocks;
}

String _decodeHtmlEntities(String input) {
  var text = input
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&ensp;', ' ')
      .replaceAll('&emsp;', '　')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&ldquo;', '“')
      .replaceAll('&rdquo;', '”')
      .replaceAll('&lsquo;', '‘')
      .replaceAll('&rsquo;', '’')
      .replaceAll('&mdash;', '—')
      .replaceAll('&ndash;', '–')
      .replaceAll('&hellip;', '…')
      .replaceAll('&middot;', '·');
  text = text.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
    final code = int.tryParse(m.group(1) ?? '');
    return code != null && code > 0 ? String.fromCharCode(code) : m.group(0)!;
  });
  text = text.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
    final code = int.tryParse(m.group(1) ?? '', radix: 16);
    return code != null && code > 0 ? String.fromCharCode(code) : m.group(0)!;
  });
  return text;
}

/// 归类「德/智/体/美/劳」五育标签，兼容「德育/思想政治」及安工程「三全六专」（正/学/壮/乐/勤/和）命名。
String normalizeSecondClassCategory(String raw) {
  final cleaned = raw.trim().replaceFirst(RegExp(r'^活动类型[-—:\s]+'), '');
  if (cleaned.isEmpty) return '';
  for (final key in kSecondClassCategories) {
    if (cleaned == key || cleaned.startsWith(key)) return key;
  }
  if (cleaned.contains('思政') || cleaned.contains('思想') || cleaned.startsWith('正')) {
    return '德';
  }
  if (cleaned.contains('创新') ||
      cleaned.contains('学术') ||
      cleaned.contains('科技') ||
      cleaned.startsWith('学')) {
    return '智';
  }
  if (cleaned.contains('体育') ||
      cleaned.contains('运动') ||
      cleaned.startsWith('壮')) {
    return '体';
  }
  if (cleaned.contains('艺术') ||
      cleaned.contains('文化') ||
      cleaned.contains('美育') ||
      cleaned.startsWith('乐') ||
      cleaned.startsWith('和')) {
    return '美';
  }
  if (cleaned.contains('劳动') ||
      cleaned.contains('实践') ||
      cleaned.contains('志愿') ||
      cleaned.startsWith('勤')) {
    return '劳';
  }
  return cleaned;
}

/// 解析第二课堂接口常见时间格式（`yyyy-MM-dd HH:mm:ss` / `yyyy-MM-dd HH:mm` / ISO）。
DateTime? parseSecondClassDateTime(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final normalized = text.contains(' ') ? text.replaceFirst(' ', 'T') : text;
  return DateTime.tryParse(normalized);
}

/// 格式化第二课堂学分/学时数值（去掉无意义尾零）。
String formatSecondClassHours(double value) {
  final fixed = value.toStringAsFixed(2);
  return fixed.contains('.')
      ? fixed.replaceFirst(RegExp(r'\.?0+$'), '')
      : fixed;
}

/// 格式化「即将开始」榜单所需的 `edt` 时间参数（`yyyy-MM-dd HH:mm`）。
String formatSecondClassEdt(DateTime time) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}';
}

String _firstNonEmpty(Map<String, dynamic> json, List<String> keys) {
  for (final key in keys) {
    final value = json[key];
    if (value == null) continue;
    final text = '$value'.trim();
    if (text.isNotEmpty && text != 'null') return text;
  }
  return '';
}

String _normalizeAssetUrl(String raw) {
  final text = raw.trim();
  if (text.isEmpty || text == 'null') return '';
  // 服务端空图片常返回仅含域名的裸根地址，视为无封面图。
  final uri = Uri.tryParse(text);
  if (uri != null && (uri.path.isEmpty || uri.path == '/')) return '';
  return text;
}

int? _parseInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

bool? _parseNullableBool(Object? value) {
  if (value == null) return null;
  if (value is bool) return value;
  if (value is num) return value != 0;
  final text = '$value'.trim().toLowerCase();
  if (text.isEmpty || text == 'null') return null;
  if (text == '1' || text == 'true' || text == 'yes') return true;
  if (text == '0' || text == 'false' || text == 'no') return false;
  return null;
}

double? _parseDouble(Object? value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}
