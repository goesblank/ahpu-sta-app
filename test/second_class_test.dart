import 'dart:convert';
import 'dart:typed_data';

import 'package:ahpu_campus_app/core/auth/campus_transport.dart';
import 'package:ahpu_campus_app/core/auth/cas_session.dart';
import 'package:ahpu_campus_app/core/auth/portal_cookie_store.dart';
import 'package:ahpu_campus_app/core/auth/service_auth_spec.dart';
import 'package:ahpu_campus_app/core/auth/session_executor.dart';
import 'package:ahpu_campus_app/core/config/campus_config.dart';
import 'package:ahpu_campus_app/core/schedule/pu_calendar.dart';
import 'package:ahpu_campus_app/core/theme.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_api.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_controller.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_detail_page.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_models.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_page.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_study_card.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStorage implements Storage {
  final Map<String, String> _values = {};
  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {}
  @override
  Future<String?> read(String key) async => _values[key];
  @override
  Future<void> write(String key, String value) async => _values[key] = value;
  @override
  Future<void> delete(String key) async => _values.remove(key);
  @override
  Future<void> deleteAll(List<String> keys) async {
    for (final k in keys) {
      _values.remove(k);
    }
  }
}

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);
  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  group('AhpuSecondClassSpec & SecondClassApi', () {
    test('extractYbUid 支持从 hash fragment 与 HTML 跳转脚本提取用户标识', () {
      final fromHash = Response<dynamic>(
        requestOptions: RequestOptions(
          path: 'http://${CampusHosts.secondClass}/yb/#/?yb_uid=uid_alpha_123456&ver=6.7',
        ),
        statusCode: 200,
        data: '',
      );
      expect(AhpuSecondClassSpec.extractYbUid(fromHash), 'uid_alpha_123456');

      final fromScript = Response<dynamic>(
        requestOptions: RequestOptions(
          path: 'http://${CampusHosts.secondClass}/login_ahpu.jsp',
        ),
        statusCode: 200,
        data:
            "<script>window.location='http://${CampusHosts.secondClass}/yb/#/?veryfy_request=111&yb_uid=uid_script_987654&ver=6.7.0';</script>",
      );
      expect(AhpuSecondClassSpec.extractYbUid(fromScript), 'uid_script_987654');
    });

    test('login_ahpu.jsp 经中间 JS 跳转与 302 fragment 携带 yb_uid 时可完成建立会话', () async {
      final seenUas = <String>[];
      String? seenBindUserId;
      final cookieStore = PortalCookieStore(storage: _MemoryStorage());
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) {
          seenUas.add('${options.headers['User-Agent'] ?? ''}');
          final path = options.uri.path;
          if (path.endsWith('/login_ahpu.jsp')) {
            return ResponseBody.fromString(
              '''
<script>
\$(function () {
  var url = window.location.href;
  if (url.indexOf("content") >= 0 && true==true){
    window.location = '/wxController/ybBridge?type=' + type;
    return;
  }else {
    if (true==true) {
      window.location = '/wxController/ybBridge';
      return;
    } else {
      window.location = '/home/main';
      return;
    }
  }
  function login(e) {
    window.location.href = '/home/bindUserInfo?xh=' + userCode;
  }
});
</script>
''',
              200,
            );
          }
          if (path.endsWith('/wxController/ybBridge')) {
            return ResponseBody.fromString(
              '',
              302,
              headers: {
                'location': [
                  'http://${CampusHosts.secondClass}/yb/#/?veryfy_request=111&yb_uid=mock_redirect_uid_99&content=null&ver=6.7.0',
                ],
              },
            );
          }
          if (path == '/yb/' || path == '/yb') {
            return ResponseBody.fromString('<html><body>SPA</body></html>', 200);
          }
          if (path.endsWith('/wxController/isUserBind')) {
            seenBindUserId = options.uri.queryParameters['userId'];
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': {
                  'userId': 'mock_redirect_uid_99',
                  'xh': '202512340001',
                  'xm': '测试同学',
                  'unread': 1,
                },
              }),
              200,
            );
          }
          return ResponseBody.fromString(
            jsonEncode({'code': 200, 'msg': 'ok', 'data': const {}}),
            200,
          );
        });
      final transport = CampusTransport.fromDio(dio, cookieStore: cookieStore);
      addTearDown(() => dio.close(force: true));

      const spec = AhpuSecondClassSpec();
      final session = await spec.establish(
        transport,
        Uri.parse('http://${CampusHosts.secondClass}/login_ahpu.jsp'),
      );
      expect(seenBindUserId, 'mock_redirect_uid_99');
      expect(session.userId, 'mock_redirect_uid_99');
      expect(session.studentId, '202512340001');
      expect(seenUas.first, contains('Mobile'));
    });

    test('normalizeSecondClassCategory 兼容安工程三全六专活动类型标签', () {
      expect(normalizeSecondClassCategory('活动类型-正'), '德');
      expect(normalizeSecondClassCategory('活动类型-学'), '智');
      expect(normalizeSecondClassCategory('活动类型-壮'), '体');
      expect(normalizeSecondClassCategory('活动类型-乐'), '美');
      expect(normalizeSecondClassCategory('活动类型-和'), '美');
      expect(normalizeSecondClassCategory('活动类型-勤'), '劳');
    });

    test('SecondClassApi 完整拉取总览、五育学分、活动详情与报名/取消并自动注入 userId', () async {
      final seenAuthParams = <String, String>{};
      final cookieStore = PortalCookieStore(storage: _MemoryStorage());
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) {
          final path = options.uri.path;
          if (path.endsWith('/login_ahpu.jsp')) {
            return ResponseBody.fromString(
              "<script>window.location='/yb/#/?yb_uid=mock_uid_abc12345';</script>",
              200,
            );
          }
          if (path.endsWith('/wxController/isUserBind')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': {
                  'userId': 'mock_uid_abc12345',
                  'xh': '202512340001',
                  'xm': '测试同学',
                  'unread': 2,
                },
              }),
              200,
            );
          }
          if (path.endsWith('/userService/userDetail')) {
            final map = options.data as Map?;
            seenAuthParams['userDetail'] = '${map?['userId'] ?? ''}';
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': {
                  'xm': '测试同学',
                  'xh': '202512340001',
                  'zy': '计算机科学与技术',
                  'bj': '计科251',
                  'zcpm': 12,
                  'orgs': [
                    {'zzbh': 'org1', 'zzmc': '青年志愿者协会', 'lb': '社团', 'isManage': 0},
                  ],
                },
              }),
              200,
            );
          }
          if (path.endsWith('/wxController/getXf')) {
            seenAuthParams['getXf'] = '${options.queryParameters['openid'] ?? ''}';
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': [
                  {
                    'id': 'c1',
                    'name': '志愿服务',
                    'hdmc': '迎新志愿服务',
                    'submk': '劳',
                    'ekey': '劳',
                    'allxs': '6.5',
                    'xnxq': '2026-2027-1',
                    'jbdw': '校团委',
                  },
                  {
                    'id': 'c2',
                    'name': '学科竞赛',
                    'hdmc': '程序设计大赛',
                    'submk': '智育',
                    'ekey': '智',
                    'allxs': '4',
                    'xnxq': '2025-2026-2',
                    'jbdw': '计算机学院',
                  },
                ],
              }),
              200,
            );
          }
          if (path.endsWith('/wxController/getMySzxf')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': [
                  {'COUNT': 2.5},
                  {'COUNT': 1.5},
                ],
              }),
              200,
            );
          }
          if (path.endsWith('/acinfoService/getWeekAcInfo')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': {
                  'acnum': 18,
                  'bmnum': 420,
                  'aclist': [
                    {
                      'ACID': 'ac_101',
                      'NAME': '校园十佳歌手复赛',
                      'LOCATION': '师生活动中心',
                      'ZZMC': '校学生会',
                      'EKEY': '美',
                      'STARTDATETIME': '2026-12-20 18:30:00',
                      'ENDDATETIME': '2026-12-20 21:00:00',
                    },
                  ],
                },
              }),
              200,
            );
          }
          if (path.endsWith('/wxController/messageList')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': {
                  'rows': [
                    {
                      'ID': 'm1',
                      'TITLE': '关于规范第二课堂活动管理的通知',
                      'ZZMC': '校团委',
                      'NEWSDATE': '2026-12-10 10:00:00',
                    },
                  ],
                },
              }),
              200,
            );
          }
          if (path.endsWith('/wxController/forEnrolAc')) {
            return ResponseBody.fromString(
              jsonEncode({'code': 200, 'msg': 'ok', 'data': '报名通过'}),
              200,
            );
          }
          if (path.endsWith('/wxController/cancelEnrol')) {
            return ResponseBody.fromString(
              jsonEncode({'code': 200, 'msg': 'ok', 'data': '取消报名成功'}),
              200,
            );
          }
          if (path.endsWith('/wxController/ActivityForStu')) {
            seenAuthParams['square_page'] =
                '${options.queryParameters['pageIndex'] ?? ''}';
            seenAuthParams['square_type'] =
                '${options.queryParameters['type'] ?? ''}';
            seenAuthParams['square_hdxs'] =
                '${options.queryParameters['hdxs'] ?? ''}';
            seenAuthParams['square_edt'] =
                '${options.queryParameters['edt'] ?? ''}';
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': [
                  {
                    '_id': 'sq_01',
                    'acid': 'sq_01',
                    'name': '青年志愿宣讲会',
                    'zzmc': '校青年志愿者协会',
                    'location': '学术报告厅',
                    'hdjbmc': '校级',
                    'mxdx': '全校本科生',
                    'bmcount': 68,
                    'body': '分享志愿服务经验与活动报名流程。',
                    'ekey': '活动类型-勤',
                    'startdatetime': '2026-12-21 15:00:00',
                    'enddatetime': '2026-12-21 17:00:00',
                  },
                ],
              }),
              200,
            );
          }
          if (path.endsWith('/CylEnumService/getKcnr')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': [
                  {'VALUE': 'k1', 'LABEL': '团学活动'},
                  {'VALUE': 'k2', 'LABEL': '志愿服务'},
                ],
              }),
              200,
            );
          }
          if (path.endsWith('/kcrepoController/getHdByKcnr')) {
            seenAuthParams['topic_kcnr'] =
                '${options.queryParameters['kcnr'] ?? ''}';
            seenAuthParams['topic_rows'] =
                '${options.queryParameters['rows'] ?? ''}';
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': {
                  'rows': [
                    {
                      'ACID': 'tp_01',
                      'NAME': '社区关爱志愿服务',
                      'SUBMK': '劳',
                      'JBDW': '人文学院',
                      'STARTDATETIME': '2026-12-22 09:00:00',
                      'ENDDATETIME': '2026-12-22 11:30:00',
                    },
                  ],
                },
              }),
              200,
            );
          }
          if (path.endsWith('/acinfoService/MyActivity')) {
            final map = options.data as Map?;
            seenAuthParams['mine_page'] = '${map?['pageIndex'] ?? ''}';
            seenAuthParams['mine_team'] = '${map?['isTeam'] ?? ''}';
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': [
                  {
                    'acid': 'my_01',
                    'name': '团队科研训练营',
                    'zzmc': '校科协',
                    'ekey': '智',
                    'startdatetime': '2026-12-23 14:00:00',
                    'enddatetime': '2026-12-23 16:00:00',
                  },
                ],
              }),
              200,
            );
          }
          if (path.endsWith('/userService/countScore')) {
            seenAuthParams['countScore'] =
                '${options.queryParameters['xh'] ?? ''}';
            return ResponseBody.fromString(
              jsonEncode({'code': 200, 'msg': 'ok', 'data': 'ok'}),
              200,
            );
          }
          return ResponseBody.fromString(
            jsonEncode({'code': 200, 'msg': 'ok', 'data': const []}),
            200,
          );
        });
      final transport = CampusTransport.fromDio(
        dio,
        cookieStore: cookieStore,
      );
      final executor = SessionExecutor(
        transport: transport,
        cookieStore: cookieStore,
        authenticate: (service, {forceFreshWebAuthn = false}) async =>
            CasAuthenticationResult(
              landingUri: Uri.parse(service),
              ssoReused: false,
            ),
      );
      SecondClassApi.debugExecutor = executor;
      addTearDown(() {
        SecondClassApi.debugExecutor = null;
        dio.close(force: true);
      });

      final overview = await SecondClassApi.fetchOverview();
      expect(overview.profile.major, '计算机科学与技术');
      expect(overview.profile.rank, 12);
      expect(overview.credits.totalHours, closeTo(10.5, 0.001));
      expect(overview.credits.categoryHours['劳'], closeTo(6.5, 0.001));
      expect(overview.credits.categoryHours['智'], closeTo(4.0, 0.001));
      expect(overview.credits.qualityScoreTotal, closeTo(4.0, 0.001));
      expect(overview.weekActivityCount, 18);
      expect(overview.weekActivities.single.name, '校园十佳歌手复赛');
      expect(overview.notices.single.title, contains('规范第二课堂'));
      expect(seenAuthParams['userDetail'], 'mock_uid_abc12345');
      expect(seenAuthParams['getXf'], 'mock_uid_abc12345');

      expect(await SecondClassApi.enrolActivity('ac_101'), '报名通过');
      expect(await SecondClassApi.cancelEnrol('ac_101'), '取消报名成功');
      await SecondClassApi.triggerScoreRecount();
      expect(seenAuthParams['countScore'], '202512340001');

      final upcoming = await SecondClassApi.fetchSquareActivities(
        type: SecondClassChannel.upcoming.typeCode,
      );
      expect(seenAuthParams['square_page'], '0');
      expect(seenAuthParams['square_type'], '2');
      expect(seenAuthParams['square_hdxs'], '10');
      expect(
        seenAuthParams['square_edt'],
        matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$')),
      );
      expect(upcoming.single.id, 'sq_01');
      expect(upcoming.single.levelText, '校级');
      expect(upcoming.single.audience, '全校本科生');
      expect(upcoming.single.enrolledCount, 68);
      expect(upcoming.single.category, '劳');

      final topics = await SecondClassApi.fetchSquareTopics();
      expect(topics.map((t) => t.label), ['团学活动', '志愿服务']);

      final byTopic = await SecondClassApi.fetchActivitiesByTopic('k2');
      expect(seenAuthParams['topic_kcnr'], 'k2');
      expect(seenAuthParams['topic_rows'], '40');
      expect(byTopic.single.id, 'tp_01');
      expect(byTopic.single.organizer, '人文学院');

      final teamMine = await SecondClassApi.fetchMyActivities(isTeam: true);
      expect(seenAuthParams['mine_page'], '0');
      expect(seenAuthParams['mine_team'], '1');
      expect(teamMine.single.id, 'my_01');
    });

    test('SecondClassController 报名与取消同步课表日程，解绑时清空缓存与日程', () async {
      final pushedEntries = <List<PuCalendarEntry>>[];
      final prevApply = applyPuCalendarEntries;
      applyPuCalendarEntries = (entries) async {
        pushedEntries.add(List.of(entries));
      };
      addTearDown(() => applyPuCalendarEntries = prevApply);

      var cleared = false;
      const activity = SecondClassActivity(
        id: 'ac_future',
        name: '人工智能前沿讲座',
        category: '智',
        organizer: '人工智能学院',
        location: '学术报告厅',
        startTime: '2026-12-20 14:00:00',
        endTime: '2026-12-20 16:00:00',
      );
      final controller = SecondClassController.forTesting(
        bindingCheck: () async => true,
        clearStore: () async => cleared = true,
        fetchOverview: () async => SecondClassOverview(
          profile: const SecondClassProfile(major: '计算机科学与技术'),
          credits: SecondClassCreditSummary.fromItems(const []),
          weekActivities: [activity],
          notices: const [],
          fetchedAt: DateTime(2026, 12, 15, 10, 0),
        ),
        fetchSquare: ({pageIndex = 0, type = '0'}) async => [activity],
        fetchMyActivities: ({pageIndex = 0, isTeam = false}) async => const [],
        enrol: (_) async => '报名通过',
        cancelEnrol: (_) async => '已取消报名',
        now: () => DateTime(2026, 12, 15, 12, 0),
      );
      addTearDown(controller.dispose);

      await controller.refresh(userInitiated: true);
      expect(controller.myActivities, isEmpty);

      final result = await controller.enrolActivity(activity);
      expect(result, '报名通过');
      expect(controller.myActivities, hasLength(1));
      expect(pushedEntries.last, hasLength(1));
      expect(pushedEntries.last.first.title, '人工智能前沿讲座');

      await controller.cancelEnrolActivity(activity);
      expect(controller.myActivities, isEmpty);
      expect(pushedEntries.last, isEmpty);

      await controller.onPortalBindingChanged(false);
      expect(cleared, isTrue);
      expect(controller.portalBound, isFalse);
      expect(controller.overview, isNull);
    });

    test('SecondClassController 支持切换榜单、课程分类及个人/团队我的活动', () async {
      final seenCalls = <String>[];
      const hotActivity = SecondClassActivity(
        id: 'ac_hot',
        name: '校级辩论赛决赛',
        category: '德',
        levelText: '校级',
      );
      const topicActivity = SecondClassActivity(
        id: 'ac_topic',
        name: '社区助老志愿行',
        category: '劳',
      );
      const teamActivity = SecondClassActivity(
        id: 'ac_team',
        name: '数学建模团队集训',
        category: '智',
      );
      final controller = SecondClassController.forTesting(
        bindingCheck: () async => true,
        fetchOverview: () async => SecondClassOverview(
          profile: const SecondClassProfile(),
          credits: SecondClassCreditSummary.fromItems(const []),
          weekActivities: const [],
          notices: const [],
          fetchedAt: DateTime(2026, 12, 15, 10, 0),
        ),
        fetchTopics: () async => const [
          SecondClassTopic(value: 'v1', label: '志愿服务'),
        ],
        fetchSquare: ({pageIndex = 0, type = '0'}) async {
          seenCalls.add('square:$type:$pageIndex');
          return type == SecondClassChannel.hot.typeCode
              ? [hotActivity]
              : const [];
        },
        fetchByTopic: (kcnr, {page = 1}) async {
          seenCalls.add('topic:$kcnr:$page');
          return [topicActivity];
        },
        fetchMyActivities: ({pageIndex = 0, isTeam = false}) async {
          seenCalls.add('mine:$isTeam:$pageIndex');
          return isTeam ? [teamActivity] : const [];
        },
      );
      addTearDown(controller.dispose);

      await controller.refresh(userInitiated: true);
      expect(controller.squareTopics.single.label, '志愿服务');

      await controller.selectSquareChannel(SecondClassChannel.hot);
      expect(controller.squareChannel, SecondClassChannel.hot);
      expect(controller.squareActivities.single.id, 'ac_hot');

      await controller.selectSquareTopic('v1');
      expect(controller.selectedTopicValue, 'v1');
      expect(controller.squareActivities.single.id, 'ac_topic');

      await controller.selectMyActivitiesTeam(true);
      expect(controller.myActivitiesIsTeam, isTrue);
      expect(controller.myActivities.single.id, 'ac_team');
      expect(
        seenCalls,
        containsAll(['square:1:0', 'topic:v1:1', 'mine:true:0']),
      );
    });
  });

  group('SecondClass 原生 UI 交互与窄屏冒烟', () {
    testWidgets('学分总览五育筛选、学期切换、活动广场搜索及详情报名正常流转', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const futureActivity = SecondClassActivity(
        id: 'ac_202',
        name: '创新创业沙龙',
        category: '智',
        organizer: '创新创业学院',
        location: '双创楼201',
        startTime: '2026-12-22 14:00:00',
        endTime: '2026-12-22 16:00:00',
        creditsText: '2',
      );
      final overview = SecondClassOverview(
        profile: const SecondClassProfile(major: '软件工程', className: '软工251'),
        credits: SecondClassCreditSummary.fromItems(const [
          SecondClassCreditItem(
            id: '1',
            title: '志愿活动',
            activityName: '图书馆志愿整理',
            category: '劳',
            hours: 5,
            term: '2026-2027-1',
          ),
          SecondClassCreditItem(
            id: '2',
            title: '科创比赛',
            activityName: '蓝桥杯校赛',
            category: '智',
            hours: 3,
            term: '2025-2026-2',
          ),
        ], qualityScoreTotal: 2),
        weekActivities: [futureActivity],
        notices: const [
          SecondClassNotice(
            id: 'n1',
            title: '第二课堂学分核对通知',
            publisher: '校团委',
            publishedAt: '2026-12-14',
          ),
        ],
        weekActivityCount: 12,
        weekEnrolCount: 300,
        fetchedAt: DateTime(2026, 12, 15, 10, 0),
      );

      final controller = SecondClassController.forTesting(
        bindingCheck: () async => true,
        readOverview: () async => overview,
        fetchOverview: () async => overview,
        fetchSquare: ({pageIndex = 0, type = '0'}) async => [futureActivity],
        fetchTopics: () async => const [
          SecondClassTopic(value: 'k1', label: '团学活动'),
        ],
        fetchByTopic: (kcnr, {page = 1}) async => [futureActivity],
        searchActivities: (kw) async => kw == '沙龙' ? [futureActivity] : const [],
        fetchMyActivities: ({pageIndex = 0, isTeam = false}) async => const [],
        fetchDetail: (id, {fallback}) async =>
            (fallback ?? futureActivity).copyWith(description: '聚焦项目打磨与路演辅导'),
        enrol: (_) async => '报名通过',
        now: () => DateTime(2026, 12, 15, 12, 0),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: appDarkTheme(),
          home: SecondClassPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      final creditListScrollable = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('图书馆志愿整理'),
        180,
        scrollable: creditListScrollable,
      );
      expect(find.text('图书馆志愿整理'), findsOneWidget);
      expect(find.text('蓝桥杯校赛'), findsOneWidget);

      // 点选五育「智」筛选明细
      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_cat_智')),
        -180,
        scrollable: creditListScrollable,
      );
      await tester.tap(find.byKey(const Key('second_class_cat_智')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('蓝桥杯校赛'),
        180,
        scrollable: creditListScrollable,
      );
      expect(find.text('蓝桥杯校赛'), findsOneWidget);
      expect(find.text('图书馆志愿整理'), findsNothing);

      // 切到活动广场并搜索后进入详情报名
      await tester.tap(find.text('活动广场'));
      await tester.pumpAndSettle();
      expect(find.text('创新创业沙龙'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('second_class_search_input')),
        '沙龙',
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('创新创业沙龙'), findsOneWidget);

      await tester.tap(find.text('创新创业沙龙'));
      await tester.pumpAndSettle();
      expect(find.byType(SecondClassDetailPage), findsOneWidget);
      expect(find.text('聚焦项目打磨与路演辅导'), findsOneWidget);

      await tester.tap(find.byKey(const Key('second_class_enrol_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('second_class_cancel_enrol_btn')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('SecondClassStudyCard 未绑定与已加载状态渲染正常', (tester) async {
      final unbound = SecondClassController.forTesting(
        bindingCheck: () async => false,
      );
      addTearDown(unbound.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: Scaffold(body: SecondClassStudyCard(controller: unbound)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('第二课堂学分'), findsOneWidget);
      expect(find.textContaining('绑定统一门户'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
