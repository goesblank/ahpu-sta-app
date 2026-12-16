import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/auth/passkey_store.dart';
import '../../core/auth/portal_exceptions.dart';
import '../../core/logging/app_log.dart';
import '../../core/refresh/silent_refresh.dart';
import '../../core/schedule/pu_calendar.dart';
import 'second_class_api.dart';
import 'second_class_models.dart';
import 'second_class_store.dart';

/// 第二课堂全局状态控制器（学习页卡片与原生详情页共用单例）。
///
/// 吸收了串行写盘、静默冷却刷新与课表日程推送（[applyPuCalendarEntries]）模式。
class SecondClassController extends ChangeNotifier {
  SecondClassController._({
    Future<bool> Function()? bindingCheck,
    Future<SecondClassOverview?> Function()? readOverview,
    Future<void> Function(SecondClassOverview overview)? saveOverview,
    Future<List<SecondClassActivity>> Function()? readMyActivities,
    Future<void> Function(List<SecondClassActivity> list)? saveMyActivities,
    this._readSyncToTimetable,
    this._saveSyncToTimetable,
    Future<SecondClassSyncPrefs> Function()? readSyncPrefs,
    Future<void> Function(SecondClassSyncPrefs prefs)? saveSyncPrefs,
    Future<SecondClassGraduationTarget> Function()? readGraduationTarget,
    Future<void> Function(SecondClassGraduationTarget target)?
    saveGraduationTarget,
    Future<void> Function()? clearStore,
    Future<SecondClassOverview> Function()? fetchOverview,
    Future<List<SecondClassActivity>> Function({int pageIndex, String type})?
    fetchSquare,
    Future<List<SecondClassTopic>> Function()? fetchTopics,
    Future<List<SecondClassActivity>> Function(String kcnr, {int page})?
    fetchByTopic,
    Future<List<SecondClassActivity>> Function(String keyword)? searchActivities,
    Future<List<SecondClassActivity>> Function({int pageIndex, bool isTeam})?
    fetchMyActivities,
    Future<SecondClassActivity> Function(
      String acid, {
      SecondClassActivity? fallback,
      String? studentId,
    })?
    fetchDetail,
    Future<String> Function(String acid, {bool needsApproval})? enrol,
    Future<String> Function(String acid)? cancelEnrol,
    Future<void> Function(String acid, {bool collect})? toggleCollect,
    Future<void> Function()? recountCredits,
    Future<List<SecondClassApprovalItem>> Function({int pageIndex, int spzt})?
    fetchApprovals,
    Future<SecondClassApprovalDetail> Function(SecondClassApprovalItem item)?
    fetchApprovalDetail,
    Future<String> Function({
      required String nodeId,
      required int status,
      required String advice,
      required int type,
      String? signature,
    })?
    submitApproval,
    Future<String> Function({String email})? requestOfficialTranscriptUrl,
    Future<List<SecondClassTranscriptRecord>> Function({
      required bool isPosition,
    })?
    fetchOptionalTranscriptItems,
    Future<void> Function({
      required List<String> ids,
      required bool isPosition,
    })?
    saveOptionalTranscriptSelection,
    Future<String> Function()? requestOptionalTranscriptUrl,
    Future<File> Function(String url, {String fileName})? downloadTranscriptPdf,
    Future<List<SecondClassEnrolRecord>> Function({
      required String acid,
      int pageIndex,
      String keyword,
    })?
    fetchEnrolRecords,
    Future<SecondClassSignInPage> Function({
      required String acid,
      String orgCode,
      int page,
    })?
    fetchSignInRecords,
    Future<List<SecondClassGradeRecord>> Function({
      required String acid,
      int pageIndex,
      String keyword,
    })?
    fetchGradePublicity,
    Future<List<SecondClassEvaluationItem>> Function({
      required String acid,
      required bool mineOnly,
    })?
    fetchEvaluations,
    Future<
      ({List<SecondClassEvalTag> evalTags, List<SecondClassEvalTag> courseTags})
    >
    Function({required String acid})?
    fetchEvaluationTags,
    Future<String> Function({
      required String acid,
      required int star,
      required String content,
      required List<String> evalTagKeys,
      List<String> courseTagKeys,
    })?
    submitEvaluation,
    Future<List<SecondClassNotice>> Function({int page, int rows})?
    fetchNotices,
    Future<SecondClassNoticeDetail> Function(
      String noticeId, {
      SecondClassNotice? fallback,
    })?
    fetchNoticeDetail,
    DateTime Function()? now,
  }) : _bindingCheck = bindingCheck ?? _readPortalBound,
       _readOverview = readOverview ?? SecondClassStore.readOverview,
       _saveOverview = saveOverview ?? SecondClassStore.saveOverview,
       _readMyActivities = readMyActivities ?? SecondClassStore.readMyActivities,
       _saveMyActivities = saveMyActivities ?? SecondClassStore.saveMyActivities,
       _readSyncPrefs = readSyncPrefs ?? SecondClassStore.readSyncPrefs,
       _saveSyncPrefs = saveSyncPrefs ?? SecondClassStore.saveSyncPrefs,
       _readGraduationTarget =
           readGraduationTarget ?? SecondClassStore.readGraduationTarget,
       _saveGraduationTarget =
           saveGraduationTarget ?? SecondClassStore.saveGraduationTarget,
       _clearStore = clearStore ?? SecondClassStore.clear,
       _fetchOverview = fetchOverview ?? SecondClassApi.fetchOverview,
       _fetchSquare = fetchSquare ?? _defaultFetchSquare,
       _fetchTopics = fetchTopics ?? SecondClassApi.fetchSquareTopics,
       _fetchByTopic = fetchByTopic ?? _defaultFetchByTopic,
       _searchActivities = searchActivities ?? SecondClassApi.searchActivities,
       _fetchMyActivities = fetchMyActivities ?? _defaultFetchMyActivities,
       _fetchDetail = fetchDetail ?? _defaultFetchDetail,
       _enrol = enrol ?? _defaultEnrol,
       _cancelEnrol = cancelEnrol ?? SecondClassApi.cancelEnrol,
       _toggleCollect = toggleCollect ?? _defaultToggleCollect,
       _recountCredits = recountCredits ?? SecondClassApi.triggerScoreRecount,
       _fetchApprovals = fetchApprovals ?? _defaultFetchApprovals,
       _fetchApprovalDetail =
           fetchApprovalDetail ?? _defaultFetchApprovalDetail,
       _submitApproval = submitApproval ?? _defaultSubmitApproval,
       _requestOfficialTranscriptUrl =
           requestOfficialTranscriptUrl ?? _defaultRequestOfficialTranscriptUrl,
       _fetchOptionalTranscriptItems =
           fetchOptionalTranscriptItems ?? _defaultFetchOptionalTranscriptItems,
       _saveOptionalTranscriptSelection =
           saveOptionalTranscriptSelection ??
           _defaultSaveOptionalTranscriptSelection,
       _requestOptionalTranscriptUrl =
           requestOptionalTranscriptUrl ?? _defaultRequestOptionalTranscriptUrl,
       _downloadTranscriptPdf =
           downloadTranscriptPdf ?? _defaultDownloadTranscriptPdf,
       _fetchEnrolRecords = fetchEnrolRecords ?? _defaultFetchEnrolRecords,
       _fetchSignInRecords = fetchSignInRecords ?? _defaultFetchSignInRecords,
       _fetchGradePublicity =
           fetchGradePublicity ?? _defaultFetchGradePublicity,
       _fetchEvaluations = fetchEvaluations ?? _defaultFetchEvaluations,
       _fetchEvaluationTags =
           fetchEvaluationTags ?? _defaultFetchEvaluationTags,
       _submitEvaluation = submitEvaluation ?? _defaultSubmitEvaluation,
       _fetchNotices = fetchNotices ?? _defaultFetchNotices,
       _fetchNoticeDetail = fetchNoticeDetail ?? _defaultFetchNoticeDetail,
       _now = now ?? DateTime.now;

  /// 测试用构造，支持完整注入数据层与本地缓存。
  @visibleForTesting
  factory SecondClassController.forTesting({
    required Future<bool> Function() bindingCheck,
    Future<SecondClassOverview?> Function()? readOverview,
    Future<void> Function(SecondClassOverview overview)? saveOverview,
    Future<List<SecondClassActivity>> Function()? readMyActivities,
    Future<void> Function(List<SecondClassActivity> list)? saveMyActivities,
    Future<bool> Function()? readSyncToTimetable,
    Future<void> Function(bool enabled)? saveSyncToTimetable,
    Future<SecondClassSyncPrefs> Function()? readSyncPrefs,
    Future<void> Function(SecondClassSyncPrefs prefs)? saveSyncPrefs,
    Future<SecondClassGraduationTarget> Function()? readGraduationTarget,
    Future<void> Function(SecondClassGraduationTarget target)?
    saveGraduationTarget,
    Future<void> Function()? clearStore,
    Future<SecondClassOverview> Function()? fetchOverview,
    Future<List<SecondClassActivity>> Function({int pageIndex, String type})?
    fetchSquare,
    Future<List<SecondClassTopic>> Function()? fetchTopics,
    Future<List<SecondClassActivity>> Function(String kcnr, {int page})?
    fetchByTopic,
    Future<List<SecondClassActivity>> Function(String keyword)? searchActivities,
    Future<List<SecondClassActivity>> Function({int pageIndex, bool isTeam})?
    fetchMyActivities,
    Future<SecondClassActivity> Function(
      String acid, {
      SecondClassActivity? fallback,
      String? studentId,
    })?
    fetchDetail,
    Future<String> Function(String acid, {bool needsApproval})? enrol,
    Future<String> Function(String acid)? cancelEnrol,
    Future<void> Function(String acid, {bool collect})? toggleCollect,
    Future<void> Function()? recountCredits,
    Future<List<SecondClassApprovalItem>> Function({int pageIndex, int spzt})?
    fetchApprovals,
    Future<SecondClassApprovalDetail> Function(SecondClassApprovalItem item)?
    fetchApprovalDetail,
    Future<String> Function({
      required String nodeId,
      required int status,
      required String advice,
      required int type,
      String? signature,
    })?
    submitApproval,
    Future<String> Function({String email})? requestOfficialTranscriptUrl,
    Future<List<SecondClassTranscriptRecord>> Function({
      required bool isPosition,
    })?
    fetchOptionalTranscriptItems,
    Future<void> Function({
      required List<String> ids,
      required bool isPosition,
    })?
    saveOptionalTranscriptSelection,
    Future<String> Function()? requestOptionalTranscriptUrl,
    Future<File> Function(String url, {String fileName})? downloadTranscriptPdf,
    Future<List<SecondClassEnrolRecord>> Function({
      required String acid,
      int pageIndex,
      String keyword,
    })?
    fetchEnrolRecords,
    Future<SecondClassSignInPage> Function({
      required String acid,
      String orgCode,
      int page,
    })?
    fetchSignInRecords,
    Future<List<SecondClassGradeRecord>> Function({
      required String acid,
      int pageIndex,
      String keyword,
    })?
    fetchGradePublicity,
    Future<List<SecondClassEvaluationItem>> Function({
      required String acid,
      required bool mineOnly,
    })?
    fetchEvaluations,
    Future<
      ({List<SecondClassEvalTag> evalTags, List<SecondClassEvalTag> courseTags})
    >
    Function({required String acid})?
    fetchEvaluationTags,
    Future<String> Function({
      required String acid,
      required int star,
      required String content,
      required List<String> evalTagKeys,
      List<String> courseTagKeys,
    })?
    submitEvaluation,
    Future<List<SecondClassNotice>> Function({int page, int rows})?
    fetchNotices,
    Future<SecondClassNoticeDetail> Function(
      String noticeId, {
      SecondClassNotice? fallback,
    })?
    fetchNoticeDetail,
    DateTime Function()? now,
  }) => SecondClassController._(
    bindingCheck: bindingCheck,
    readOverview: readOverview ?? () async => null,
    saveOverview: saveOverview ?? (_) async {},
    readMyActivities: readMyActivities ?? () async => const [],
    saveMyActivities: saveMyActivities ?? (_) async {},
    readSyncToTimetable: readSyncToTimetable,
    saveSyncToTimetable: saveSyncToTimetable,
    readSyncPrefs:
        readSyncPrefs ??
        () async => SecondClassSyncPrefs(
          syncToTimetable: readSyncToTimetable != null
              ? await readSyncToTimetable()
              : false,
        ),
    saveSyncPrefs: saveSyncPrefs ?? (_) async {},
    readGraduationTarget:
        readGraduationTarget ?? () async => const SecondClassGraduationTarget(),
    saveGraduationTarget: saveGraduationTarget ?? (_) async {},
    clearStore: clearStore ?? () async {},
    fetchOverview: fetchOverview,
    fetchSquare: fetchSquare,
    fetchTopics: fetchTopics ?? () async => const [],
    fetchByTopic: fetchByTopic ?? (_, {page = 1}) async => const [],
    searchActivities: searchActivities,
    fetchMyActivities: fetchMyActivities,
    fetchDetail: fetchDetail,
    enrol: enrol,
    cancelEnrol: cancelEnrol,
    toggleCollect: toggleCollect,
    recountCredits: recountCredits,
    fetchApprovals: fetchApprovals ?? ({pageIndex = 0, spzt = 0}) async => const [],
    fetchApprovalDetail: fetchApprovalDetail,
    submitApproval: submitApproval,
    requestOfficialTranscriptUrl: requestOfficialTranscriptUrl,
    fetchOptionalTranscriptItems:
        fetchOptionalTranscriptItems ?? ({required isPosition}) async => const [],
    saveOptionalTranscriptSelection: saveOptionalTranscriptSelection,
    requestOptionalTranscriptUrl: requestOptionalTranscriptUrl,
    downloadTranscriptPdf: downloadTranscriptPdf,
    fetchEnrolRecords:
        fetchEnrolRecords ??
        ({required acid, pageIndex = 0, keyword = ''}) async => const [],
    fetchSignInRecords:
        fetchSignInRecords ??
        ({required acid, orgCode = '', page = 1}) async =>
            const SecondClassSignInPage(),
    fetchGradePublicity:
        fetchGradePublicity ??
        ({required acid, pageIndex = 0, keyword = ''}) async => const [],
    fetchEvaluations:
        fetchEvaluations ??
        ({required acid, required mineOnly}) async => const [],
    fetchEvaluationTags:
        fetchEvaluationTags ??
        ({required acid}) async => (
          evalTags: const <SecondClassEvalTag>[],
          courseTags: const <SecondClassEvalTag>[],
        ),
    submitEvaluation: submitEvaluation,
    fetchNotices: fetchNotices ?? ({page = 0, rows = 20}) async => const [],
    fetchNoticeDetail: fetchNoticeDetail,
    now: now,
  );

  static final SecondClassController instance = SecondClassController._();
  static final _log = AppLog.logger('second_class.controller');

  static const Duration autoSyncCooldown = Duration(minutes: 90);

  static Future<bool> _readPortalBound() async =>
      await PasskeyStore.read() != null;

  static Future<List<SecondClassActivity>> _defaultFetchSquare({
    int pageIndex = 0,
    String type = '0',
  }) => SecondClassApi.fetchSquareActivities(pageIndex: pageIndex, type: type);

  static Future<List<SecondClassActivity>> _defaultFetchByTopic(
    String kcnr, {
    int page = 1,
  }) => SecondClassApi.fetchActivitiesByTopic(kcnr, page: page);

  static Future<List<SecondClassActivity>> _defaultFetchMyActivities({
    int pageIndex = 0,
    bool isTeam = false,
  }) => SecondClassApi.fetchMyActivities(
    pageIndex: pageIndex,
    isTeam: isTeam,
  );

  static Future<SecondClassActivity> _defaultFetchDetail(
    String acid, {
    SecondClassActivity? fallback,
    String? studentId,
  }) => SecondClassApi.fetchActivityDetail(
    acid,
    fallback: fallback,
    studentId: studentId,
  );

  static Future<String> _defaultEnrol(
    String acid, {
    bool needsApproval = false,
  }) => SecondClassApi.enrolActivity(acid, needsApproval: needsApproval);

  static Future<void> _defaultToggleCollect(
    String acid, {
    bool collect = true,
  }) => SecondClassApi.toggleCollect(acid, collect: collect);

  static Future<List<SecondClassApprovalItem>> _defaultFetchApprovals({
    int pageIndex = 0,
    int spzt = 0,
  }) => SecondClassApi.fetchApprovals(pageIndex: pageIndex, spzt: spzt);

  static Future<SecondClassApprovalDetail> _defaultFetchApprovalDetail(
    SecondClassApprovalItem item,
  ) => SecondClassApi.fetchApprovalDetail(item);

  static Future<String> _defaultSubmitApproval({
    required String nodeId,
    required int status,
    required String advice,
    required int type,
    String? signature,
  }) => SecondClassApi.submitApproval(
    nodeId: nodeId,
    status: status,
    advice: advice,
    type: type,
    signature: signature,
  );

  static Future<String> _defaultRequestOfficialTranscriptUrl({
    String email = '',
  }) => SecondClassApi.requestOfficialTranscriptUrl(email: email);

  static Future<List<SecondClassTranscriptRecord>>
  _defaultFetchOptionalTranscriptItems({required bool isPosition}) =>
      SecondClassApi.fetchOptionalTranscriptItems(isPosition: isPosition);

  static Future<void> _defaultSaveOptionalTranscriptSelection({
    required List<String> ids,
    required bool isPosition,
  }) => SecondClassApi.saveOptionalTranscriptSelection(
    ids: ids,
    isPosition: isPosition,
  );

  static Future<String> _defaultRequestOptionalTranscriptUrl() =>
      SecondClassApi.requestOptionalTranscriptUrl();

  static Future<File> _defaultDownloadTranscriptPdf(
    String url, {
    String fileName = 'ahpu-second-class-transcript.pdf',
  }) => SecondClassApi.downloadTranscriptPdf(url, fileName: fileName);

  static Future<List<SecondClassEnrolRecord>> _defaultFetchEnrolRecords({
    required String acid,
    int pageIndex = 0,
    String keyword = '',
  }) => SecondClassApi.fetchEnrolRecords(
    acid: acid,
    pageIndex: pageIndex,
    keyword: keyword,
  );

  static Future<SecondClassSignInPage> _defaultFetchSignInRecords({
    required String acid,
    String orgCode = '',
    int page = 1,
  }) => SecondClassApi.fetchSignInRecords(
    acid: acid,
    orgCode: orgCode,
    page: page,
  );

  static Future<List<SecondClassGradeRecord>> _defaultFetchGradePublicity({
    required String acid,
    int pageIndex = 0,
    String keyword = '',
  }) => SecondClassApi.fetchGradePublicity(
    acid: acid,
    pageIndex: pageIndex,
    keyword: keyword,
  );

  static Future<List<SecondClassEvaluationItem>> _defaultFetchEvaluations({
    required String acid,
    required bool mineOnly,
  }) => SecondClassApi.fetchEvaluations(acid: acid, mineOnly: mineOnly);

  static Future<
    ({List<SecondClassEvalTag> evalTags, List<SecondClassEvalTag> courseTags})
  >
  _defaultFetchEvaluationTags({required String acid}) =>
      SecondClassApi.fetchEvaluationTags(acid: acid);

  static Future<String> _defaultSubmitEvaluation({
    required String acid,
    required int star,
    required String content,
    required List<String> evalTagKeys,
    List<String> courseTagKeys = const [],
  }) => SecondClassApi.submitEvaluation(
    acid: acid,
    star: star,
    content: content,
    evalTagKeys: evalTagKeys,
    courseTagKeys: courseTagKeys,
  );

  static Future<List<SecondClassNotice>> _defaultFetchNotices({
    int page = 0,
    int rows = 20,
  }) => SecondClassApi.fetchNotices(page: page, rows: rows);

  static Future<SecondClassNoticeDetail> _defaultFetchNoticeDetail(
    String noticeId, {
    SecondClassNotice? fallback,
  }) => SecondClassApi.fetchNoticeDetail(noticeId, fallback: fallback);

  final Future<bool> Function() _bindingCheck;
  final Future<SecondClassOverview?> Function() _readOverview;
  final Future<void> Function(SecondClassOverview overview) _saveOverview;
  final Future<List<SecondClassActivity>> Function() _readMyActivities;
  final Future<void> Function(List<SecondClassActivity> list) _saveMyActivities;
  final Future<bool> Function()? _readSyncToTimetable;
  final Future<void> Function(bool enabled)? _saveSyncToTimetable;
  final Future<SecondClassSyncPrefs> Function() _readSyncPrefs;
  final Future<void> Function(SecondClassSyncPrefs prefs) _saveSyncPrefs;
  final Future<SecondClassGraduationTarget> Function() _readGraduationTarget;
  final Future<void> Function(SecondClassGraduationTarget target)
  _saveGraduationTarget;
  final Future<void> Function() _clearStore;
  final Future<SecondClassOverview> Function() _fetchOverview;
  final Future<List<SecondClassActivity>> Function({int pageIndex, String type})
  _fetchSquare;
  final Future<List<SecondClassTopic>> Function() _fetchTopics;
  final Future<List<SecondClassActivity>> Function(String kcnr, {int page})
  _fetchByTopic;
  final Future<List<SecondClassActivity>> Function(String keyword)
  _searchActivities;
  final Future<List<SecondClassActivity>> Function({int pageIndex, bool isTeam})
  _fetchMyActivities;
  final Future<SecondClassActivity> Function(
    String acid, {
    SecondClassActivity? fallback,
    String? studentId,
  })
  _fetchDetail;
  final Future<String> Function(String acid, {bool needsApproval}) _enrol;
  final Future<String> Function(String acid) _cancelEnrol;
  final Future<void> Function(String acid, {bool collect}) _toggleCollect;
  final Future<void> Function() _recountCredits;
  final Future<List<SecondClassApprovalItem>> Function({
    int pageIndex,
    int spzt,
  })
  _fetchApprovals;
  final Future<SecondClassApprovalDetail> Function(SecondClassApprovalItem item)
  _fetchApprovalDetail;
  final Future<String> Function({
    required String nodeId,
    required int status,
    required String advice,
    required int type,
    String? signature,
  })
  _submitApproval;
  final Future<String> Function({String email}) _requestOfficialTranscriptUrl;
  final Future<List<SecondClassTranscriptRecord>> Function({
    required bool isPosition,
  })
  _fetchOptionalTranscriptItems;
  final Future<void> Function({
    required List<String> ids,
    required bool isPosition,
  })
  _saveOptionalTranscriptSelection;
  final Future<String> Function() _requestOptionalTranscriptUrl;
  final Future<File> Function(String url, {String fileName})
  _downloadTranscriptPdf;
  final Future<List<SecondClassEnrolRecord>> Function({
    required String acid,
    int pageIndex,
    String keyword,
  })
  _fetchEnrolRecords;
  final Future<SecondClassSignInPage> Function({
    required String acid,
    String orgCode,
    int page,
  })
  _fetchSignInRecords;
  final Future<List<SecondClassGradeRecord>> Function({
    required String acid,
    int pageIndex,
    String keyword,
  })
  _fetchGradePublicity;
  final Future<List<SecondClassEvaluationItem>> Function({
    required String acid,
    required bool mineOnly,
  })
  _fetchEvaluations;
  final Future<
    ({List<SecondClassEvalTag> evalTags, List<SecondClassEvalTag> courseTags})
  >
  Function({required String acid})
  _fetchEvaluationTags;
  final Future<String> Function({
    required String acid,
    required int star,
    required String content,
    required List<String> evalTagKeys,
    List<String> courseTagKeys,
  })
  _submitEvaluation;
  final Future<List<SecondClassNotice>> Function({int page, int rows})
  _fetchNotices;
  final Future<SecondClassNoticeDetail> Function(
    String noticeId, {
    SecondClassNotice? fallback,
  })
  _fetchNoticeDetail;
  final DateTime Function() _now;

  SecondClassOverview? _overview;
  List<SecondClassActivity> _squareActivities = const [];
  List<SecondClassTopic> _squareTopics = const [];
  SecondClassChannel _squareChannel = SecondClassChannel.latest;
  String? _selectedTopicValue;
  List<SecondClassActivity> _myActivities = const [];
  List<SecondClassActivity> _personalActivities = const [];
  bool _myActivitiesIsTeam = false;
  bool _syncToTimetable = false;
  List<SecondClassActivity> _manualIncluded = const [];
  Set<String> _manualExcludedIds = const <String>{};
  SecondClassGraduationTarget _graduationTarget =
      const SecondClassGraduationTarget();
  List<SecondClassActivity>? _searchResults;
  String _searchKeyword = '';
  int _squarePage = 0;
  bool _squareHasMore = true;
  bool _loadingSquare = false;
  bool _loadingSquareMore = false;
  int _myPage = 0;
  bool _myHasMore = false;
  bool _loadingMyActivities = false;
  bool _loadingMyMore = false;
  bool _loading = false;
  bool _searching = false;
  bool _recounting = false;
  bool _portalBound = true;
  String? _error;
  DateTime? _lastSyncedAt;
  int _bindingRevision = 0;
  int _squareQueryRevision = 0;
  int _myQueryRevision = 0;
  Future<void>? _starting;
  Future<void>? _localLoading;
  Future<void>? _refreshing;
  Future<void> _writeQueue = Future<void>.value();

  SecondClassOverview? get overview => _overview;
  SecondClassCreditSummary? get credits => _overview?.credits;
  SecondClassProfile? get profile => _overview?.profile;
  SecondClassGraduationTarget get graduationTarget => _graduationTarget;

  /// 当前毕业与学年/学期预警综合评估报告（无学分快照时返回 null）。
  SecondClassGraduationReport? get graduationReport {
    final ov = _overview;
    if (ov == null) return null;
    return evaluateSecondClassGraduation(
      credits: ov.credits,
      profile: ov.profile,
      target: _graduationTarget,
      serverWarnings: ov.serverWarnings,
      now: _now(),
    );
  }

  /// 当前待审批事项数量（用于学分总览入口红点提示）。
  int get pendingApprovalCount => _overview?.pendingApprovalCount ?? 0;

  /// 服务端下发的官方预警记录列表。
  List<SecondClassServerWarning> get serverWarnings =>
      _overview?.serverWarnings ?? const [];
  List<SecondClassNotice> get notices => _overview?.notices ?? const [];
  SecondClassChannel get squareChannel => _squareChannel;
  List<SecondClassTopic> get squareTopics => _squareTopics;
  String? get selectedTopicValue => _selectedTopicValue;
  List<SecondClassActivity> get squareActivities {
    if (_searchResults != null) return _searchResults!;
    if (_squareActivities.isNotEmpty) return _squareActivities;
    if (_selectedTopicValue == null &&
        _squareChannel == SecondClassChannel.latest &&
        !_loadingSquare) {
      return _overview?.weekActivities ?? const [];
    }
    return const [];
  }
  List<SecondClassActivity> get myActivities => _myActivities;
  bool get myActivitiesIsTeam => _myActivitiesIsTeam;
  bool get syncToTimetable => _syncToTimetable;
  List<SecondClassActivity> get manualIncludedActivities => _manualIncluded;
  Set<String> get manualExcludedIds => _manualExcludedIds;
  String get searchKeyword => _searchKeyword;
  bool get isSearching => _searching;
  bool get hasActiveSearch => _searchKeyword.trim().isNotEmpty;
  bool get squareHasMore => _squareHasMore && !hasActiveSearch;
  bool get loadingSquare => _loadingSquare;
  bool get loadingSquareMore => _loadingSquareMore;
  bool get myHasMore => _myHasMore;
  bool get loadingMyActivities => _loadingMyActivities;
  bool get loadingMyMore => _loadingMyMore;
  bool get loading => _loading;
  bool get recounting => _recounting;
  bool get portalBound => _portalBound;
  String? get error => _error;

  /// 已报名且未结束的单场定时个人活动（同日且时长 ≤ 6 小时，可安全自动落格）。
  List<SecondClassActivity> get timedUpcomingActivities {
    final clock = _now();
    return List.unmodifiable([
      for (final item in _personalActivities)
        if (_isUpcomingValid(item, clock) && !item.isLongTerm) item,
    ]);
  }

  /// 已报名且未结束的跨天或长时段（> 6 小时）个人活动；自动同步默认跳过以免撑爆课表网格。
  List<SecondClassActivity> get longTermUpcomingActivities {
    final clock = _now();
    return List.unmodifiable([
      for (final item in _personalActivities)
        if (_isUpcomingValid(item, clock) && item.isLongTerm) item,
    ]);
  }

  /// 手动加入课表且尚未结束的活动数量。
  int get manualIncludedCount {
    final clock = _now();
    return _manualIncluded.where((a) => _isUpcomingValid(a, clock)).length;
  }

  /// 当前活动是否已纳入课表同步（自动同步命中或用户单条手动加入）。
  bool isInTimetable(SecondClassActivity activity) {
    final clock = _now();
    if (activity.id.isEmpty || !_isUpcomingValid(activity, clock)) return false;
    if (_manualExcludedIds.contains(activity.id)) return false;
    if (_manualIncluded.any((a) => a.id == activity.id)) return true;
    if (!_syncToTimetable || activity.isLongTerm) return false;
    return _personalActivities.any((a) => a.id == activity.id);
  }

  static bool _isUpcomingValid(SecondClassActivity item, DateTime clock) {
    final start = item.startDateTime;
    final end = item.endDateTime;
    return start != null &&
        end != null &&
        end.isAfter(start) &&
        end.isAfter(clock);
  }

  /// 将可同步的第二课堂活动（开启自动同步时的单场定时活动 + 手动单条加入的活动）转换成课表日程条目。
  List<PuCalendarEntry> get upcomingCalendarEntries {
    final clock = _now();
    final seen = <String>{};
    final entries = <PuCalendarEntry>[];
    void addActivity(SecondClassActivity item) {
      if (item.id.isEmpty || !seen.add(item.id)) return;
      if (!_isUpcomingValid(item, clock)) return;
      entries.add((
        id: item.stableCalendarId,
        title: item.name,
        address: item.location,
        start: item.startDateTime!,
        end: item.endDateTime!,
      ));
    }

    if (_syncToTimetable) {
      for (final item in _personalActivities) {
        if (item.isLongTerm || _manualExcludedIds.contains(item.id)) continue;
        addActivity(item);
      }
    }
    for (final item in _manualIncluded) {
      if (_manualExcludedIds.contains(item.id)) continue;
      addActivity(item);
    }
    return List.unmodifiable(entries);
  }

  /// 幂等初始化：先加载本地缓存并核对门户绑定状态。
  Future<void> ensureStarted() => _starting ??= _start();

  Future<void> _start() async {
    await _ensureLocalLoaded();
    final revision = _bindingRevision;
    final bound = await _bindingCheck();
    if (revision != _bindingRevision) return;
    _portalBound = bound;
    notifyListeners();
    if (bound && upcomingCalendarEntries.isNotEmpty) {
      unawaited(applyPuCalendarEntries?.call(upcomingCalendarEntries));
    }
  }

  Future<void> _ensureLocalLoaded() => _localLoading ??= _loadLocal();

  Future<void> _loadLocal() async {
    final overview = await _readOverview();
    final mine = await _readMyActivities();
    final prefs = await _readSyncPrefs();
    final target = await _readGraduationTarget();
    final syncEnabled = _readSyncToTimetable != null
        ? await _readSyncToTimetable()
        : prefs.syncToTimetable;
    _overview = overview;
    _myActivities = List.unmodifiable(mine);
    _personalActivities = List.unmodifiable(mine);
    _syncToTimetable = syncEnabled;
    _manualIncluded = List.unmodifiable(prefs.manualIncluded);
    _manualExcludedIds = Set.unmodifiable(prefs.manualExcludedIds);
    _graduationTarget = target;
    _lastSyncedAt = overview?.fetchedAt;
    notifyListeners();
  }

  /// 更新并持久化毕业预警学时标准（总学时、学制年数与五育各模块下限）。
  Future<void> setGraduationTarget(SecondClassGraduationTarget target) async {
    await _ensureLocalLoaded();
    _graduationTarget = target;
    notifyListeners();
    await _enqueueWrite(() => _saveGraduationTarget(target));
  }

  Future<void> _persistSyncPrefs() {
    final snapshot = SecondClassSyncPrefs(
      syncToTimetable: _syncToTimetable,
      manualIncluded: _manualIncluded,
      manualExcludedIds: _manualExcludedIds,
    );
    return _enqueueWrite(() async {
      await _saveSyncPrefs(snapshot);
      await _saveSyncToTimetable?.call(snapshot.syncToTimetable);
    });
  }

  /// 开关「同步二课活动至课表日程」（默认关闭）。
  ///
  /// 开启后自动将已报名且时长 ≤ 6 小时的单场个人活动推送至课表（自动跳过长期活动）；
  /// 关闭后停止自动同步，仅保留用户单条手动加入的活动（若无则清空课表二课日程）。
  Future<void> setSyncToTimetable(bool enabled) async {
    await _ensureLocalLoaded();
    _syncToTimetable = enabled;
    notifyListeners();
    await _persistSyncPrefs();
    if (!enabled) {
      await applyPuCalendarEntries?.call(upcomingCalendarEntries);
      return;
    }
    if (!_portalBound) return;
    if (_personalActivities.isEmpty) {
      try {
        final mine = await _fetchMyActivities(pageIndex: 0, isTeam: false);
        _personalActivities = List.unmodifiable(mine);
        if (!_myActivitiesIsTeam) {
          _myActivities = _personalActivities;
          _myPage = 0;
          _myHasMore = mine.length >= 10;
        }
        await _enqueueWrite(() => _saveMyActivities(mine));
        notifyListeners();
      } catch (error, stackTrace) {
        _log.warning(
          'sync_timetable.fetch_mine_failed',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    await applyPuCalendarEntries?.call(upcomingCalendarEntries);
  }

  /// 手动将单个活动加入或移出课表日程（独立于全局自动同步开关）。
  ///
  /// 返回切换后该活动是否位于课表中。
  Future<bool> toggleTimetableActivity(SecondClassActivity activity) async {
    await _ensureLocalLoaded();
    final clock = _now();
    if (activity.id.isEmpty || !_isUpcomingValid(activity, clock)) {
      return false;
    }
    final currentlyIn = isInTimetable(activity);
    final nextIncluded = [
      for (final a in _manualIncluded)
        if (a.id != activity.id) a,
    ];
    final nextExcluded = {..._manualExcludedIds};
    if (currentlyIn) {
      final coveredByAuto =
          _syncToTimetable &&
          !activity.isLongTerm &&
          _personalActivities.any((a) => a.id == activity.id);
      if (coveredByAuto) {
        nextExcluded.add(activity.id);
      }
    } else {
      nextExcluded.remove(activity.id);
      final coveredByAuto =
          _syncToTimetable &&
          !activity.isLongTerm &&
          _personalActivities.any((a) => a.id == activity.id);
      if (!coveredByAuto) {
        nextIncluded.add(activity);
      }
    }
    _manualIncluded = List.unmodifiable(nextIncluded);
    _manualExcludedIds = Set.unmodifiable(nextExcluded);
    notifyListeners();
    await _persistSyncPrefs();
    await applyPuCalendarEntries?.call(upcomingCalendarEntries);
    return !currentlyIn;
  }

  /// 门户绑定或解绑时的统一通知回调。
  Future<void> onPortalBindingChanged(bool bound) async {
    final revision = ++_bindingRevision;
    _portalBound = bound;
    _error = null;
    if (!bound) {
      _overview = null;
      _squareActivities = const [];
      _squareTopics = const [];
      _squareChannel = SecondClassChannel.latest;
      _selectedTopicValue = null;
      _myActivities = const [];
      _personalActivities = const [];
      _myActivitiesIsTeam = false;
      _syncToTimetable = false;
      _manualIncluded = const [];
      _manualExcludedIds = const <String>{};
      _graduationTarget = const SecondClassGraduationTarget();
      _myPage = 0;
      _myHasMore = false;
      _searchResults = null;
      _searchKeyword = '';
      _lastSyncedAt = null;
      notifyListeners();
      await _enqueueWrite(_clearStore);
      await applyPuCalendarEntries?.call(const []);
      return;
    }
    notifyListeners();
    await _ensureLocalLoaded();
    if (revision != _bindingRevision) return;
    await refresh(userInitiated: false, trigger: 'binding_changed');
  }

  /// 供课表页面主动拉取已报名未开始的第二课堂日程（带开关与冷却控制）。
  Future<List<PuCalendarEntry>?> fetchUpcomingCalendarEntries({
    bool automatic = false,
  }) async {
    await ensureStarted();
    if (!_syncToTimetable && _manualIncluded.isEmpty) {
      SilentRefresh.skipCurrent(reason: 'sync_disabled');
      return null;
    }
    if (!_portalBound) {
      SilentRefresh.skipCurrent(reason: 'unbound');
      return null;
    }
    if (!_syncToTimetable) {
      return upcomingCalendarEntries;
    }
    final last = _lastSyncedAt;
    if (automatic &&
        last != null &&
        _now().difference(last) < autoSyncCooldown &&
        _myActivities.isNotEmpty) {
      SilentRefresh.skipCurrent(reason: 'fresh_cache');
      return null;
    }
    await refresh(userInitiated: !automatic, trigger: 'timetable_sync');
    return _portalBound ? upcomingCalendarEntries : null;
  }

  /// 刷新总览、活动广场首页与我的活动；并发调用共享同一次刷新。
  Future<void> refresh({
    bool userInitiated = true,
    String? trigger,
  }) {
    if (_refreshing case final pending?) {
      return SilentRefresh.join(pending);
    }
    late final Future<void> future;
    future = SilentRefresh.track(
      () => _refreshCurrent(
        userInitiated: userInitiated,
        trigger: trigger,
      ).whenComplete(() {
        if (identical(_refreshing, future)) _refreshing = null;
      }),
    );
    _refreshing = future;
    return SilentRefresh.join(future);
  }

  Future<void> _refreshCurrent({
    required bool userInitiated,
    String? trigger,
  }) async {
    final revision = _bindingRevision;
    await _ensureLocalLoaded();
    if (revision != _bindingRevision) {
      SilentRefresh.skipCurrent(reason: 'binding_changed');
      return;
    }
    final bound = await _bindingCheck();
    if (revision != _bindingRevision) {
      SilentRefresh.skipCurrent(reason: 'binding_changed');
      return;
    }
    _portalBound = bound;
    if (!bound) {
      SilentRefresh.skipCurrent(reason: 'not_bound');
      notifyListeners();
      return;
    }
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final ok = await SilentRefresh.run(
        'second_class.controller',
        action: () async {
          final overview = await _fetchOverview();
          if (revision != _bindingRevision) return;
          if (_squareTopics.isEmpty) {
            try {
              final topics = await _fetchTopics();
              if (topics.isNotEmpty) {
                _squareTopics = List.unmodifiable(topics);
              }
            } catch (error, stackTrace) {
              _log.warning(
                'topics.fallback',
                error: error,
                stackTrace: stackTrace,
              );
            }
          }
          List<SecondClassActivity> square =
              _selectedTopicValue == null &&
                  _squareChannel == SecondClassChannel.latest
              ? overview.weekActivities
              : _squareActivities;
          var squarePage = _selectedTopicValue == null ? 0 : 1;
          var squareHasMore = false;
          try {
            final fetchedSquare = _selectedTopicValue != null
                ? await _fetchByTopic(_selectedTopicValue!, page: 1)
                : await _fetchSquare(
                    pageIndex: 0,
                    type: _squareChannel.typeCode,
                  );
            if (fetchedSquare.isNotEmpty || _selectedTopicValue != null) {
              square = fetchedSquare;
            }
            squareHasMore = _selectedTopicValue != null
                ? fetchedSquare.length >= 40
                : fetchedSquare.length >= 10;
          } catch (error, stackTrace) {
            _log.warning(
              'square.fallback_to_week',
              error: error,
              stackTrace: stackTrace,
            );
          }
          List<SecondClassActivity> mine = _myActivities;
          var myHasMore = false;
          try {
            mine = await _fetchMyActivities(
              pageIndex: 0,
              isTeam: _myActivitiesIsTeam,
            );
            myHasMore = mine.length >= 10;
          } catch (error, stackTrace) {
            _log.warning(
              'my_activities.fallback',
              error: error,
              stackTrace: stackTrace,
            );
          }
          if (revision != _bindingRevision) return;
          _overview = overview;
          _squareActivities = List.unmodifiable(square);
          _squarePage = squarePage;
          _squareHasMore = squareHasMore;
          _myActivities = List.unmodifiable(mine);
          if (!_myActivitiesIsTeam) {
            _personalActivities = _myActivities;
          }
          _myPage = 0;
          _myHasMore = myHasMore;
          _lastSyncedAt = _now();
          await _enqueueWrite(() async {
            await _saveOverview(overview);
            if (!_myActivitiesIsTeam) {
              await _saveMyActivities(mine);
            }
          });
          if (_syncToTimetable || _manualIncluded.isNotEmpty) {
            await applyPuCalendarEntries?.call(upcomingCalendarEntries);
          }
        },
        userInitiated: userInitiated,
        trigger: trigger,
        fields: {'has_cache': _overview != null},
      );
      if (!ok && userInitiated && revision == _bindingRevision) {
        _error = '加载第二课堂数据失败，请稍后重试';
      }
    } on PortalCredentialError catch (e) {
      SilentRefresh.failCurrent();
      if (revision == _bindingRevision) _error = e.message;
    } on PortalLoginError catch (e) {
      SilentRefresh.failCurrent();
      if (userInitiated && revision == _bindingRevision) _error = e.message;
    } catch (_) {
      SilentRefresh.failCurrent();
      if (userInitiated && revision == _bindingRevision) {
        _error = '加载第二课堂数据失败，请稍后重试';
      }
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// 缓存命中总览时补拉一次活动广场首屏与官方分类，避免仅停留在 3 条本周活动。
  Future<void> ensureSquareLoaded() async {
    if (!_portalBound ||
        _loading ||
        _loadingSquare ||
        _squareActivities.isNotEmpty) {
      return;
    }
    final queryRev = ++_squareQueryRevision;
    _loadingSquare = true;
    notifyListeners();
    try {
      if (_squareTopics.isEmpty) {
        try {
          final topics = await _fetchTopics();
          if (queryRev == _squareQueryRevision && topics.isNotEmpty) {
            _squareTopics = List.unmodifiable(topics);
          }
        } catch (error, stackTrace) {
          _log.warning(
            'topics.preload_failed',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
      final list = _selectedTopicValue != null
          ? await _fetchByTopic(_selectedTopicValue!, page: 1)
          : await _fetchSquare(pageIndex: 0, type: _squareChannel.typeCode);
      if (queryRev != _squareQueryRevision) return;
      _squareActivities = List.unmodifiable(list);
      _squarePage = _selectedTopicValue != null ? 1 : 0;
      _squareHasMore = _selectedTopicValue != null
          ? list.length >= 40
          : list.length >= 10;
    } catch (error, stackTrace) {
      _log.warning(
        'square.preload_failed',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      if (queryRev == _squareQueryRevision) {
        _loadingSquare = false;
        notifyListeners();
      }
    }
  }

  /// 切换活动广场官方榜单（最新 / 热门 / 即将开始 / 推荐 / 关注）。
  Future<void> selectSquareChannel(SecondClassChannel channel) async {
    if (!_portalBound) return;
    final queryRev = ++_squareQueryRevision;
    _squareChannel = channel;
    _selectedTopicValue = null;
    _searchKeyword = '';
    _searchResults = null;
    _loadingSquare = true;
    _squareActivities = const [];
    _squarePage = 0;
    _squareHasMore = false;
    notifyListeners();
    try {
      final list = await _fetchSquare(
        pageIndex: 0,
        type: channel.typeCode,
      );
      if (queryRev != _squareQueryRevision) return;
      _squareActivities = List.unmodifiable(list);
      _squarePage = 0;
      _squareHasMore = list.length >= 10;
    } catch (error, stackTrace) {
      _log.warning(
        'square.channel_failed',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      if (queryRev == _squareQueryRevision) {
        _loadingSquare = false;
        notifyListeners();
      }
    }
  }

  /// 按课程内容分类筛选活动广场；传 `null` 回到当前榜单。
  Future<void> selectSquareTopic(String? topicValue) async {
    if (!_portalBound) return;
    if (topicValue == null || topicValue.trim().isEmpty) {
      await selectSquareChannel(_squareChannel);
      return;
    }
    final queryRev = ++_squareQueryRevision;
    _selectedTopicValue = topicValue;
    _searchKeyword = '';
    _searchResults = null;
    _loadingSquare = true;
    _squareActivities = const [];
    _squarePage = 1;
    _squareHasMore = false;
    notifyListeners();
    try {
      final list = await _fetchByTopic(topicValue, page: 1);
      if (queryRev != _squareQueryRevision) return;
      _squareActivities = List.unmodifiable(list);
      _squarePage = 1;
      _squareHasMore = list.length >= 40;
    } catch (error, stackTrace) {
      _log.warning(
        'square.topic_failed',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      if (queryRev == _squareQueryRevision) {
        _loadingSquare = false;
        notifyListeners();
      }
    }
  }

  /// 活动广场加载下一页。
  Future<void> loadMoreSquare() async {
    if (_loadingSquareMore ||
        _loadingSquare ||
        !_squareHasMore ||
        hasActiveSearch ||
        !_portalBound) {
      return;
    }
    final queryRev = _squareQueryRevision;
    _loadingSquareMore = true;
    notifyListeners();
    try {
      final nextPage = _squarePage + 1;
      final topic = _selectedTopicValue;
      final more = topic != null
          ? await _fetchByTopic(topic, page: nextPage)
          : await _fetchSquare(
              pageIndex: nextPage,
              type: _squareChannel.typeCode,
            );
      if (queryRev != _squareQueryRevision) return;
      if (more.isEmpty) {
        _squareHasMore = false;
      } else {
        final seen = {for (final a in _squareActivities) a.id};
        final merged = [
          ..._squareActivities,
          for (final item in more)
            if (item.id.isEmpty || seen.add(item.id)) item,
        ];
        _squareActivities = List.unmodifiable(merged);
        _squarePage = nextPage;
        _squareHasMore = topic != null ? more.length >= 40 : more.length >= 10;
      }
    } catch (error, stackTrace) {
      _log.warning(
        'square.load_more_failed',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      if (queryRev == _squareQueryRevision) {
        _loadingSquareMore = false;
        notifyListeners();
      }
    }
  }

  /// 切换「我的活动」视图（个人活动 / 团队活动）。
  Future<void> selectMyActivitiesTeam(bool isTeam) async {
    if (!_portalBound || (_myActivitiesIsTeam == isTeam && !_loadingMyActivities && _myActivities.isNotEmpty)) {
      return;
    }
    final queryRev = ++_myQueryRevision;
    _myActivitiesIsTeam = isTeam;
    _loadingMyActivities = true;
    _myActivities = const [];
    _myPage = 0;
    _myHasMore = false;
    notifyListeners();
    try {
      final list = await _fetchMyActivities(pageIndex: 0, isTeam: isTeam);
      if (queryRev != _myQueryRevision) return;
      _myActivities = List.unmodifiable(list);
      _myPage = 0;
      _myHasMore = list.length >= 10;
      if (!isTeam) {
        _personalActivities = _myActivities;
        await _enqueueWrite(() => _saveMyActivities(list));
        if (_syncToTimetable || _manualIncluded.isNotEmpty) {
          await applyPuCalendarEntries?.call(upcomingCalendarEntries);
        }
      }
    } catch (error, stackTrace) {
      _log.warning(
        'my_activities.switch_failed',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      if (queryRev == _myQueryRevision) {
        _loadingMyActivities = false;
        notifyListeners();
      }
    }
  }

  /// 我的活动加载下一页。
  Future<void> loadMoreMyActivities() async {
    if (_loadingMyMore ||
        _loadingMyActivities ||
        !_myHasMore ||
        !_portalBound) {
      return;
    }
    final queryRev = _myQueryRevision;
    _loadingMyMore = true;
    notifyListeners();
    try {
      final nextPage = _myPage + 1;
      final more = await _fetchMyActivities(
        pageIndex: nextPage,
        isTeam: _myActivitiesIsTeam,
      );
      if (queryRev != _myQueryRevision) return;
      if (more.isEmpty) {
        _myHasMore = false;
      } else {
        final seen = {for (final a in _myActivities) a.id};
        final merged = [
          ..._myActivities,
          for (final item in more)
            if (item.id.isEmpty || seen.add(item.id)) item,
        ];
        _myActivities = List.unmodifiable(merged);
        if (!_myActivitiesIsTeam) {
          _personalActivities = _myActivities;
        }
        _myPage = nextPage;
        _myHasMore = more.length >= 10;
      }
    } catch (error, stackTrace) {
      _log.warning(
        'my_activities.load_more_failed',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      if (queryRev == _myQueryRevision) {
        _loadingMyMore = false;
        notifyListeners();
      }
    }
  }

  /// 搜索全校活动；空关键字时还原广场列表。
  Future<void> search(String keyword) async {
    final trimmed = keyword.trim();
    _searchKeyword = trimmed;
    if (trimmed.isEmpty) {
      _searchResults = null;
      _searching = false;
      notifyListeners();
      return;
    }
    _searching = true;
    _error = null;
    notifyListeners();
    try {
      final list = await _searchActivities(trimmed);
      if (_searchKeyword == trimmed) {
        _searchResults = List.unmodifiable(list);
      }
    } catch (error, stackTrace) {
      _log.warning('activities.search_failed', error: error, stackTrace: stackTrace);
      if (_searchKeyword == trimmed) {
        _error = '搜索活动失败，请稍后重试';
      }
    } finally {
      if (_searchKeyword == trimmed) {
        _searching = false;
        notifyListeners();
      }
    }
  }

  /// 触发服务端重算最新学分并重新拉取总览。
  Future<String?> recountCredits() async {
    if (_recounting || !_portalBound) return null;
    _recounting = true;
    notifyListeners();
    try {
      await _recountCredits();
      await refresh(userInitiated: true, trigger: 'recount_credits');
      return null;
    } on PortalException catch (e) {
      return e.message;
    } catch (error, stackTrace) {
      _log.warning('credits.recount_failed', error: error, stackTrace: stackTrace);
      return '重算学分失败，请稍后再试';
    } finally {
      _recounting = false;
      notifyListeners();
    }
  }

  /// 拉取单个活动完整详情。
  Future<SecondClassActivity> fetchDetail(SecondClassActivity activity) =>
      _fetchDetail(
        activity.id,
        fallback: activity,
        studentId: _overview?.profile.studentId,
      );

  /// 报名参加活动并按开关同步局部列表与课表日程。
  Future<String> enrolActivity(SecondClassActivity activity) async {
    final statusText = await _enrol(
      activity.id,
      needsApproval: activity.needsApproval,
    );
    final updated = activity.copyWith(
      enrolled: true,
      enrolStatusText: statusText,
      enrolledCount: activity.enrolledCount == null
          ? null
          : activity.enrolledCount! + 1,
    );
    _patchActivityLocally(updated, addToMine: true);
    await _enqueueWrite(() => _saveMyActivities(_personalActivities));
    if (_syncToTimetable || _manualIncluded.isNotEmpty) {
      await applyPuCalendarEntries?.call(upcomingCalendarEntries);
    }
    return statusText;
  }

  /// 取消报名并按开关同步局部列表与课表日程。
  Future<String> cancelEnrolActivity(SecondClassActivity activity) async {
    final msg = await _cancelEnrol(activity.id);
    final updated = activity.copyWith(
      enrolled: false,
      enrolStatusText: '',
      enrolledCount: activity.enrolledCount == null
          ? null
          : (activity.enrolledCount! > 0 ? activity.enrolledCount! - 1 : 0),
    );
    final hadManual =
        _manualIncluded.any((a) => a.id == activity.id) ||
        _manualExcludedIds.contains(activity.id);
    if (hadManual) {
      _manualIncluded = List.unmodifiable(
        _manualIncluded.where((a) => a.id != activity.id),
      );
      _manualExcludedIds = Set.unmodifiable(
        _manualExcludedIds.where((id) => id != activity.id),
      );
    }
    _patchActivityLocally(updated, removeFromMine: true);
    await _enqueueWrite(() => _saveMyActivities(_personalActivities));
    if (hadManual) {
      await _persistSyncPrefs();
    }
    if (_syncToTimetable || hadManual) {
      await applyPuCalendarEntries?.call(upcomingCalendarEntries);
    }
    return msg;
  }

  /// 切换活动收藏状态。
  Future<void> toggleCollectActivity(SecondClassActivity activity) async {
    final nextCollected = !activity.collected;
    await _toggleCollect(activity.id, collect: nextCollected);
    _patchActivityLocally(activity.copyWith(collected: nextCollected));
  }

  /// 分页查询审批列表（`spzt`: 0 待办 / 1 已通过 / 2 未通过）。
  Future<List<SecondClassApprovalItem>> fetchApprovals({
    int pageIndex = 0,
    int spzt = 0,
  }) async {
    final list = await _fetchApprovals(pageIndex: pageIndex, spzt: spzt);
    if (pageIndex == 0 && spzt == SecondClassApprovalStatus.pending.code) {
      final ov = _overview;
      if (ov != null && ov.pendingApprovalCount != list.length) {
        _overview = ov.copyWith(pendingApprovalCount: list.length);
        notifyListeners();
      }
    }
    return list;
  }

  /// 拉取单条审批的完整业务详情与审批流。
  Future<SecondClassApprovalDetail> fetchApprovalDetail(
    SecondClassApprovalItem item,
  ) => _fetchApprovalDetail(item);

  /// 提交审批意见（`status`: 1 通过 / 2 拒绝）并更新待办计数。
  Future<String> submitApproval({
    required SecondClassApprovalItem item,
    required int status,
    required String advice,
    String? signature,
  }) async {
    final msg = await _submitApproval(
      nodeId: item.nodeId,
      status: status,
      advice: advice,
      type: item.apType,
      signature: signature,
    );
    final ov = _overview;
    if (ov != null &&
        item.status == SecondClassApprovalStatus.pending &&
        ov.pendingApprovalCount > 0) {
      _overview = ov.copyWith(
        pendingApprovalCount: ov.pendingApprovalCount - 1,
      );
      notifyListeners();
      await _enqueueWrite(() => _saveOverview(_overview!));
    }
    return msg;
  }

  /// 获取官方完整版二课成绩单 PDF 链接（`email` 非空时同步发送至该邮箱）。
  Future<String> requestOfficialTranscriptUrl({String email = ''}) =>
      _requestOfficialTranscriptUrl(email: email);

  /// 查询自选成绩单的竞赛（`isPosition=false`）或任职（`isPosition=true`）候选列表。
  Future<List<SecondClassTranscriptRecord>> fetchOptionalTranscriptItems({
    required bool isPosition,
  }) => _fetchOptionalTranscriptItems(isPosition: isPosition);

  /// 保存自选成绩单条目与排序（最多 5 条）。
  Future<void> saveOptionalTranscriptSelection({
    required List<String> ids,
    required bool isPosition,
  }) => _saveOptionalTranscriptSelection(ids: ids, isPosition: isPosition);

  /// 获取官方自选版二课成绩单 PDF 链接。
  Future<String> requestOptionalTranscriptUrl() =>
      _requestOptionalTranscriptUrl();

  /// 下载官方成绩单 PDF 至本地缓存目录，返回可用于分享或保存的文件。
  Future<File> downloadTranscriptPdf(
    String url, {
    String fileName = 'ahpu-second-class-transcript.pdf',
  }) => _downloadTranscriptPdf(url, fileName: fileName);

  /// 分页查询活动报名记录。
  Future<List<SecondClassEnrolRecord>> fetchEnrolRecords({
    required String acid,
    int pageIndex = 0,
    String keyword = '',
  }) => _fetchEnrolRecords(acid: acid, pageIndex: pageIndex, keyword: keyword);

  /// 分页查询活动签到记录与本人签到次数。
  Future<SecondClassSignInPage> fetchSignInRecords({
    required String acid,
    String orgCode = '',
    int page = 1,
  }) => _fetchSignInRecords(acid: acid, orgCode: orgCode, page: page);

  /// 分页查询活动成绩公示。
  Future<List<SecondClassGradeRecord>> fetchGradePublicity({
    required String acid,
    int pageIndex = 0,
    String keyword = '',
  }) =>
      _fetchGradePublicity(acid: acid, pageIndex: pageIndex, keyword: keyword);

  /// 查询活动评价（`mineOnly=true` 为我的评价，否则为所有评价）。
  Future<List<SecondClassEvaluationItem>> fetchEvaluations({
    required String acid,
    required bool mineOnly,
  }) => _fetchEvaluations(acid: acid, mineOnly: mineOnly);

  /// 拉取提交课程评价所需的评价标签与课程标签。
  Future<
    ({List<SecondClassEvalTag> evalTags, List<SecondClassEvalTag> courseTags})
  >
  fetchEvaluationTags({required String acid}) =>
      _fetchEvaluationTags(acid: acid);

  /// 提交课程评价（1–10 星、文字与标签）。
  Future<String> submitEvaluation({
    required String acid,
    required int star,
    required String content,
    required List<String> evalTagKeys,
    List<String> courseTagKeys = const [],
  }) => _submitEvaluation(
    acid: acid,
    star: star,
    content: content,
    evalTagKeys: evalTagKeys,
    courseTagKeys: courseTagKeys,
  );

  /// 分页查询系统通知列表。
  Future<List<SecondClassNotice>> fetchNotices({int page = 0, int rows = 20}) =>
      _fetchNotices(page: page, rows: rows);

  /// 查询单条系统通知正文详情。
  Future<SecondClassNoticeDetail> fetchNoticeDetail(
    String noticeId, {
    SecondClassNotice? fallback,
  }) => _fetchNoticeDetail(noticeId, fallback: fallback);

  void _patchActivityLocally(
    SecondClassActivity updated, {
    bool addToMine = false,
    bool removeFromMine = false,
  }) {
    List<SecondClassActivity> replaceIn(List<SecondClassActivity> source) =>
        List.unmodifiable([
          for (final item in source) item.id == updated.id ? updated : item,
        ]);

    if (_squareActivities.isNotEmpty) {
      _squareActivities = replaceIn(_squareActivities);
    }
    if (_searchResults != null) {
      _searchResults = replaceIn(_searchResults!);
    }
    if (removeFromMine) {
      _personalActivities = List.unmodifiable(
        _personalActivities.where((item) => item.id != updated.id),
      );
      if (!_myActivitiesIsTeam) {
        _myActivities = _personalActivities;
      } else {
        _myActivities = List.unmodifiable(
          _myActivities.where((item) => item.id != updated.id),
        );
      }
    } else if (addToMine) {
      final existsPersonal = _personalActivities.any(
        (item) => item.id == updated.id,
      );
      _personalActivities = existsPersonal
          ? replaceIn(_personalActivities)
          : List.unmodifiable([updated, ..._personalActivities]);
      if (!_myActivitiesIsTeam) {
        _myActivities = _personalActivities;
      }
    } else {
      _personalActivities = replaceIn(_personalActivities);
      _myActivities = replaceIn(_myActivities);
    }
    if (_manualIncluded.any((item) => item.id == updated.id)) {
      _manualIncluded = replaceIn(_manualIncluded);
    }
    notifyListeners();
  }

  Future<void> _enqueueWrite(Future<void> Function() task) {
    final next = _writeQueue.then((_) => task());
    _writeQueue = next.catchError((Object _) {});
    return next;
  }
}
