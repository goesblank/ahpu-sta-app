/// 安徽工程大学第二课堂（`2ndc`）原生数据模型。
library;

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
    this.scoreText = '',
    this.rank,
    this.serverQualified,
    this.serverWarningComment = '',
    this.orgs = const [],
  });

  factory SecondClassProfile.fromJson(Map<String, dynamic> json) =>
      SecondClassProfile(
        name: '${json['name'] ?? json['xm'] ?? ''}'.trim(),
        studentId: '${json['studentId'] ?? json['xh'] ?? ''}'.trim(),
        major: '${json['major'] ?? json['zy'] ?? ''}'.trim(),
        className:
            '${json['className'] ?? json['xzb'] ?? json['bj'] ?? ''}'.trim(),
        college: '${json['college'] ?? json['xy'] ?? ''}'.trim(),
        gradeTerm: '${json['gradeTerm'] ?? json['xnq'] ?? ''}'.trim(),
        enrollmentYear: _parseInt(json['enrollmentYear'] ?? json['nj']),
        scoreText: '${json['scoreText'] ?? json['cj'] ?? ''}'.trim(),
        rank: _parseInt(json['rank'] ?? json['zcpm']),
        serverQualified: _parseNullableBool(
          json['serverQualified'] ?? json['db'],
        ),
        serverWarningComment:
            '${json['serverWarningComment'] ?? json['wdbcomment'] ?? ''}'
                .trim(),
        orgs: [
          for (final item in (json['orgs'] as List? ?? const []))
            if (item is Map)
              SecondClassOrg.fromJson(Map<String, dynamic>.from(item)),
        ],
      );

  final String name;
  final String studentId;
  final String major;
  final String className;
  final String college;
  final String gradeTerm;
  final int? enrollmentYear;
  final String scoreText;
  final int? rank;

  /// 服务端返回的达标标记（`db`: `1` 达标 / `0` 未达标，无字段时为 null）。
  final bool? serverQualified;

  /// 服务端返回的未达标说明（`wdbcomment`）。
  final String serverWarningComment;
  final List<SecondClassOrg> orgs;

  Map<String, dynamic> toJson() => {
    'name': name,
    'studentId': studentId,
    'major': major,
    'className': className,
    'college': college,
    'gradeTerm': gradeTerm,
    'enrollmentYear': enrollmentYear,
    'scoreText': scoreText,
    'rank': rank,
    'serverQualified': serverQualified,
    'serverWarningComment': serverWarningComment,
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
        fetchedAt: DateTime.tryParse('${json['fetchedAt'] ?? ''}'),
      );

  final SecondClassProfile profile;
  final SecondClassCreditSummary credits;
  final List<SecondClassActivity> weekActivities;
  final List<SecondClassNotice> notices;
  final int weekActivityCount;
  final int weekEnrolCount;
  final DateTime? fetchedAt;

  Map<String, dynamic> toJson() => {
    'profile': profile.toJson(),
    'credits': credits.toJson(),
    'weekActivities': [for (final a in weekActivities) a.toJson()],
    'notices': [for (final n in notices) n.toJson()],
    'weekActivityCount': weekActivityCount,
    'weekEnrolCount': weekEnrolCount,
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

/// 第二课堂毕业要求标准（内置安工程 160 学时/4 学年默认标准，支持按学院细则自定义）。
class SecondClassGraduationTarget {
  const SecondClassGraduationTarget({
    this.totalHours = defaultTotalHours,
    this.studyYears = defaultStudyYears,
    this.categoryMinHours = const {
      '德': 0,
      '智': 0,
      '体': 0,
      '美': 0,
      '劳': 0,
    },
  });

  factory SecondClassGraduationTarget.fromJson(Map<String, dynamic> json) {
    final total = _parseDouble(json['totalHours']) ?? defaultTotalHours;
    final years = _parseInt(json['studyYears']) ?? defaultStudyYears;
    final rawMap = json['categoryMinHours'] as Map? ?? const {};
    return SecondClassGraduationTarget(
      totalHours: total > 0 ? total : defaultTotalHours,
      studyYears: years.clamp(2, 6),
      categoryMinHours: Map<String, double>.unmodifiable({
        for (final cat in kSecondClassCategories)
          cat: (_parseDouble(rawMap[cat]) ?? 0).clamp(0.0, 999.0),
      }),
    );
  }

  /// 安徽工程大学本科第二课堂默认总学时要求（4 学分对应 160 学时）。
  static const double defaultTotalHours = 160;
  static const int defaultStudyYears = 4;

  final double totalHours;
  final int studyYears;
  final Map<String, double> categoryMinHours;

  bool get hasCategoryTargets => categoryMinHours.values.any((v) => v > 0);

  double minHoursFor(String category) => categoryMinHours[category] ?? 0;

  SecondClassGraduationTarget copyWith({
    double? totalHours,
    int? studyYears,
    Map<String, double>? categoryMinHours,
  }) => SecondClassGraduationTarget(
    totalHours: totalHours ?? this.totalHours,
    studyYears: studyYears ?? this.studyYears,
    categoryMinHours: categoryMinHours ?? this.categoryMinHours,
  );

  Map<String, dynamic> toJson() => {
    'totalHours': totalHours,
    'studyYears': studyYears,
    'categoryMinHours': categoryMinHours,
  };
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

/// 第二课堂毕业预警评估结果（融合服务端 `nj/db/wdbcomment` 与本地进度/五育短板）。
class SecondClassGraduationReport {
  const SecondClassGraduationReport({
    required this.level,
    required this.earnedTotalHours,
    required this.targetTotalHours,
    required this.totalMissingHours,
    required this.progress,
    required this.headline,
    required this.detail,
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
  });

  final SecondClassWarningLevel level;
  final double earnedTotalHours;
  final double targetTotalHours;
  final double totalMissingHours;
  final double progress;
  final String headline;
  final String detail;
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

  /// 年级与剩余学期摘要（例如「2024 级 · 距毕业约 3 学期」）。
  String? get gradeProgressLabel {
    if (enrollmentYear == null || remainingSemesters == null) return null;
    if (remainingSemesters == 0) return '$enrollmentYear 级 · 毕业学期';
    return '$enrollmentYear 级 · 距毕业约 $remainingSemesters 学期';
  }
}

/// 按「服务端状态 + 年级进度 + 五育短板」双维度评估第二课堂毕业预警状态。
SecondClassGraduationReport evaluateSecondClassGraduation({
  required SecondClassCreditSummary credits,
  required SecondClassProfile profile,
  required SecondClassGraduationTarget target,
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final safeTarget = target.totalHours > 0
      ? target.totalHours
      : SecondClassGraduationTarget.defaultTotalHours;
  final earnedTotal = credits.totalHours;
  final totalMissing = safeTarget > earnedTotal ? safeTarget - earnedTotal : 0.0;
  final progress = (earnedTotal / safeTarget).clamp(0.0, 1.0);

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

  final serverComment = profile.serverWarningComment.trim();
  final localSatisfied = totalMissing <= 0 && deficits.isEmpty;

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
    headline = '已达到毕业要求';
    detail =
        '系统已标记达标，累计 ${formatSecondClassHours(earnedTotal)} / ${formatSecondClassHours(safeTarget)} 学时';
  } else if (profile.serverQualified == true && !localSatisfied) {
    level = SecondClassWarningLevel.attention;
    headline = '系统已达标，距自定义目标仍有缺口';
    detail = _buildGapDetail(
      totalMissing: totalMissing,
      deficits: deficits,
      perSemester: perSemester,
      zeroCats: zeroCats,
      progress: progress,
    );
  } else if (localSatisfied) {
    level = SecondClassWarningLevel.qualified;
    headline = '已达 ${formatSecondClassHours(safeTarget)} 学时毕业标准';
    detail = profile.serverQualified == false
        ? '已满足当前设置的总学时${target.hasCategoryTargets ? '及五育下限' : ''}（系统毕业终审暂未标记达标，请留意学院分项细则）'
        : '累计 ${formatSecondClassHours(earnedTotal)} 学时，可继续按兴趣参与高质量活动';
  } else {
    final isSeniorUrgent = remainingSemesters != null && remainingSemesters <= 1;
    final isJuniorHeavyGap =
        remainingSemesters != null &&
        remainingSemesters <= 2 &&
        (totalMissing >= 40 || deficits.isNotEmpty);
    final isSeverelyBehind =
        expectedByNow != null && earnedTotal < expectedByNow * 0.55;
    final isModeratelyBehind =
        expectedByNow != null && earnedTotal < expectedByNow * 0.85;

    if (isSeniorUrgent || isJuniorHeavyGap || isSeverelyBehind) {
      level = SecondClassWarningLevel.urgent;
      headline = isSeniorUrgent
          ? '临近毕业仍有学时缺口，需优先补齐'
          : '进度明显落后，存在毕业风险';
    } else if (isModeratelyBehind ||
        deficits.isNotEmpty ||
        (expectedByNow == null && progress < 0.6)) {
      level = SecondClassWarningLevel.attention;
      headline = deficits.isNotEmpty ? '存在五育模块缺口，建议定向补齐' : '当前进度略慢，建议加快修读';
    } else {
      level = SecondClassWarningLevel.onTrack;
      headline = '学时积累稳步推进中';
    }
    detail = _buildGapDetail(
      totalMissing: totalMissing,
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
  if (deficits.isNotEmpty) {
    final gapText = deficits
        .map((g) => '${g.category}育差 ${formatSecondClassHours(g.missingHours)}')
        .join('、');
    parts.add('分项缺口：$gapText');
  } else if (zeroCats.isNotEmpty && progress >= 0.4) {
    parts.add('${zeroCats.map((c) => '${c}育').join('、')}暂为 0 学时，建议均衡修读');
  }
  return parts.join('；');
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
