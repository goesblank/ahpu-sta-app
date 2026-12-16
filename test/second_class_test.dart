import 'dart:convert';
import 'dart:io';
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
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_approval_page.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_controller.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_detail_page.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_models.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_notice_page.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_page.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_records_page.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_store.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_study_card.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_transcript_page.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_warning_page.dart';
import 'package:ahpu_campus_app/mini_apps/second_class/second_class_web_page.dart';
import 'package:ahpu_campus_app/mini_apps/timetable/timetable_controller.dart';
import 'package:ahpu_campus_app/mini_apps/timetable/timetable_schedule_event.dart';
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
  TestWidgetsFlutterBinding.ensureInitialized();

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
            final map = options.data as Map?;
            seenAuthParams['enrol_userno'] = '${map?['userno'] ?? ''}';
            seenAuthParams['enrol_relativeID'] = '${map?['relativeID'] ?? ''}';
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
          if (path.endsWith('/hdinfo/subcribeHd')) {
            final map = options.data as Map?;
            seenAuthParams['collect_openid'] = '${map?['openid'] ?? ''}';
            seenAuthParams['collect_hdbh'] = '${map?['hdbh'] ?? ''}';
            seenAuthParams['collect_optype'] = '${map?['optype'] ?? ''}';
            return ResponseBody.fromString(
              jsonEncode({'code': 200, 'msg': 'ok', 'data': 'ok'}),
              200,
            );
          }
          if (path.endsWith('/wxController/getActivity')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': {
                  'SUBSCRIBE': 1,
                  'canEnroll': '限内部成员',
                  'target': ['2025级计算机学院'],
                  'member': [
                    {'XH': '202512340001', 'SPZTM': '0', 'SPZT': '待审'},
                  ],
                  'ac': {
                    'ACIDS': 'plain_ac_101',
                    'ACID': 'en_encrypted_token_should_not_replace_plain_id',
                    'NAME': '校级志愿服务宣讲',
                    'HDJB': '校级',
                    'SUBHDLXMC': '劳',
                    'XFXS': 2,
                    'RS': 50,
                    'BMCOUNT': 18,
                    'BODY': '完整活动详情介绍文本',
                    'LOCATION': '学术报告厅',
                    'ZZMC': '校团委',
                    'MARKGPS': '二维码签到',
                    'STARTDATETIME': '2026-12-20 14:00:00',
                    'ENDDATETIME': '2026-12-20 16:00:00',
                    'BMSP': 0,
                  },
                },
              }),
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
      expect(seenAuthParams['enrol_userno'], 'mock_uid_abc12345');
      expect(seenAuthParams['enrol_relativeID'], 'ac_101');
      expect(await SecondClassApi.cancelEnrol('ac_101'), '取消报名成功');
      await SecondClassApi.toggleCollect('ac_101', collect: true);
      expect(seenAuthParams['collect_openid'], 'mock_uid_abc12345');
      expect(seenAuthParams['collect_hdbh'], 'ac_101');
      expect(seenAuthParams['collect_optype'], '1');

      final detail = await SecondClassApi.fetchActivityDetail(
        'plain_ac_101',
        studentId: '202512340001',
      );
      expect(detail.id, 'plain_ac_101');
      expect(detail.name, '校级志愿服务宣讲');
      expect(detail.levelText, '校级');
      expect(detail.category, '劳');
      expect(detail.creditsText, '2');
      expect(detail.maxCount, 50);
      expect(detail.enrolledCount, 18);
      expect(detail.signInMode, '二维码签到');
      expect(detail.audience, '2025级计算机学院');
      expect(detail.description, '完整活动详情介绍文本');
      expect(detail.collected, isTrue);
      expect(detail.enrolled, isTrue);
      expect(detail.enrolStatusText, '报名审核中');
      expect(detail.needsApproval, isTrue);

      final blockedDetail = await SecondClassApi.fetchActivityDetail(
        'plain_ac_101',
      );
      expect(blockedDetail.enrolled, isFalse);
      expect(blockedDetail.enrolBlockReason, '限内部成员');

      await SecondClassApi.triggerScoreRecount();
      expect(seenAuthParams['countScore'], '202512340001');

      final enrolling = await SecondClassApi.fetchSquareActivities(
        type: SecondClassChannel.enrolling.typeCode,
      );
      expect(seenAuthParams['square_page'], '0');
      expect(seenAuthParams['square_type'], '2');
      expect(seenAuthParams['square_hdxs'], '10');
      expect(
        seenAuthParams['square_edt'],
        matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$')),
      );
      expect(enrolling.single.id, 'sq_01');
      expect(enrolling.single.levelText, '校级');
      expect(enrolling.single.audience, '全校本科生');
      expect(enrolling.single.enrolledCount, 68);
      expect(enrolling.single.category, '劳');

      final enrollable = await SecondClassApi.fetchSquareActivities(
        type: SecondClassChannel.enrollable.typeCode,
      );
      expect(seenAuthParams['square_type'], '3');
      expect(seenAuthParams['square_edt'], '');
      expect(enrollable.single.id, 'sq_01');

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

    test('SecondClassController 默认关闭课表同步，开启后与 TimetableController 真实联动', () async {
      final timetable = TimetableController.instance;
      final prevApply = applyPuCalendarEntries;
      final prevFetch = fetchPuCalendarEntries;
      applyPuCalendarEntries = timetable.replacePuEvents;
      addTearDown(() async {
        await timetable.replacePuEvents(const []);
        applyPuCalendarEntries = prevApply;
        fetchPuCalendarEntries = prevFetch;
      });

      var cleared = false;
      var savedSync = false;
      const activity = SecondClassActivity(
        id: 'ac_future',
        name: '人工智能前沿讲座',
        category: '智',
        organizer: '人工智能学院',
        location: '学术报告厅',
        startTime: '2030-12-20 14:00:00',
        endTime: '2030-12-20 16:00:00',
      );
      final controller = SecondClassController.forTesting(
        bindingCheck: () async => true,
        clearStore: () async => cleared = true,
        saveSyncToTimetable: (enabled) async => savedSync = enabled,
        fetchOverview: () async => SecondClassOverview(
          profile: const SecondClassProfile(major: '计算机科学与技术'),
          credits: SecondClassCreditSummary.fromItems(const []),
          weekActivities: [activity],
          notices: const [],
          fetchedAt: DateTime(2030, 12, 15, 10, 0),
        ),
        fetchSquare: ({pageIndex = 0, type = '0'}) async => [activity],
        fetchMyActivities: ({pageIndex = 0, isTeam = false}) async => const [],
        enrol: (_, {needsApproval = false}) async => '报名通过',
        cancelEnrol: (_) async => '已取消报名',
        now: () => DateTime(2030, 12, 15, 12, 0),
      );
      addTearDown(controller.dispose);
      fetchPuCalendarEntries = controller.fetchUpcomingCalendarEntries;

      await controller.refresh(userInitiated: true);
      expect(controller.syncToTimetable, isFalse);
      expect(controller.myActivities, isEmpty);

      // 默认关闭开关时：报名与课表拉取都不会向课表写入二课日程。
      final result = await controller.enrolActivity(activity);
      expect(result, '报名通过');
      expect(controller.myActivities, hasLength(1));
      expect(
        timetable.scheduleEvents.where((e) => e.source == ScheduleSource.pu),
        isEmpty,
      );
      expect(await controller.fetchUpcomingCalendarEntries(), isNull);

      // 开启开关后：真实课表立刻收到对应日程条目。
      await controller.setSyncToTimetable(true);
      expect(controller.syncToTimetable, isTrue);
      expect(savedSync, isTrue);
      final synced = timetable.scheduleEvents
          .where((e) => e.source == ScheduleSource.pu)
          .toList();
      expect(synced, hasLength(1));
      expect(synced.single.title, '人工智能前沿讲座');
      expect(synced.single.location, '学术报告厅');
      expect(synced.single.date, DateTime(2030, 12, 20));

      // 开启状态下取消报名：课表同步移除该日程。
      await controller.cancelEnrolActivity(activity);
      expect(controller.myActivities, isEmpty);
      expect(
        timetable.scheduleEvents.where((e) => e.source == ScheduleSource.pu),
        isEmpty,
      );

      // 再次报名后关闭开关：课表立刻清理全部二课日程。
      await controller.enrolActivity(activity);
      expect(
        timetable.scheduleEvents.where((e) => e.source == ScheduleSource.pu),
        hasLength(1),
      );
      await controller.setSyncToTimetable(false);
      expect(savedSync, isFalse);
      expect(
        timetable.scheduleEvents.where((e) => e.source == ScheduleSource.pu),
        isEmpty,
      );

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

      await controller.selectSquareChannel(SecondClassChannel.enrollable);
      expect(controller.squareChannel, SecondClassChannel.enrollable);
      expect(seenCalls, contains('square:3:0'));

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

    test('长跨度活动自动同步默认跳过，单活动手动加入/移出课表精确生效', () async {
      final pushed = <List<PuCalendarEntry>>[];
      final prevApply = applyPuCalendarEntries;
      applyPuCalendarEntries = (entries) async => pushed.add(entries);
      addTearDown(() => applyPuCalendarEntries = prevApply);

      SecondClassSyncPrefs? savedPrefs;
      const shortAct = SecondClassActivity(
        id: 'ac_short',
        name: '人工智能专题讲座',
        location: '学术报告厅',
        startTime: '2030-12-20 14:00:00',
        endTime: '2030-12-20 16:00:00',
      );
      const longAct = SecondClassActivity(
        id: 'ac_long',
        name: '共享书香，爱心传递',
        location: '图书馆',
        startTime: '2030-09-13 16:14:00',
        endTime: '2030-12-31 16:14:00',
      );
      expect(shortAct.isLongTerm, isFalse);
      expect(shortAct.longTermBadgeLabel, isNull);
      expect(longAct.isLongTerm, isTrue);
      expect(longAct.spanDays, 110);
      expect(longAct.longTermBadgeLabel, '长期 · 共 110 天');

      final controller = SecondClassController.forTesting(
        bindingCheck: () async => true,
        saveSyncPrefs: (prefs) async => savedPrefs = prefs,
        fetchOverview: () async => SecondClassOverview(
          profile: const SecondClassProfile(),
          credits: SecondClassCreditSummary.fromItems(const []),
          weekActivities: [shortAct, longAct],
          notices: const [],
          fetchedAt: DateTime(2030, 12, 15, 10, 0),
        ),
        fetchSquare: ({pageIndex = 0, type = '0'}) async => [shortAct, longAct],
        fetchMyActivities: ({pageIndex = 0, isTeam = false}) async =>
            isTeam ? const [] : [shortAct, longAct],
        now: () => DateTime(2030, 12, 15, 12, 0),
      );
      addTearDown(controller.dispose);

      await controller.refresh(userInitiated: true);
      expect(controller.timedUpcomingActivities.map((a) => a.id), ['ac_short']);
      expect(controller.longTermUpcomingActivities.map((a) => a.id), ['ac_long']);

      // 默认关闭全局自动同步时，可单独手动加入某一场活动。
      expect(await controller.toggleTimetableActivity(shortAct), isTrue);
      expect(controller.isInTimetable(shortAct), isTrue);
      expect(controller.manualIncludedCount, 1);
      expect(pushed.last.map((e) => e.title), ['人工智能专题讲座']);
      expect(savedPrefs?.manualIncluded.map((a) => a.id), ['ac_short']);

      // 开启全局自动同步后：仅同步短时活动，自动跳过 110 天长期活动。
      await controller.setSyncToTimetable(true);
      expect(controller.upcomingCalendarEntries.map((e) => e.title), [
        '人工智能专题讲座',
      ]);

      // 手动移出自动同步命中的短时活动：记入屏蔽名单并从课表移除。
      expect(await controller.toggleTimetableActivity(shortAct), isFalse);
      expect(controller.isInTimetable(shortAct), isFalse);
      expect(controller.upcomingCalendarEntries, isEmpty);
      expect(savedPrefs?.manualExcludedIds, contains('ac_short'));

      // 用户确需单独加入长期活动时，允许写入队列（由课表底层硬底线退居表头圆点）。
      expect(await controller.toggleTimetableActivity(longAct), isTrue);
      expect(controller.isInTimetable(longAct), isTrue);
      expect(pushed.last.map((e) => e.title), ['共享书香，爱心传递']);
    });

    test('毕业预警解析服务端 nj/db/wdbcomment 并按年级进度与五育短板分级', () async {
      final parsedProfile = SecondClassProfile.fromJson({
        'xm': '测试同学',
        'xh': '202512340001',
        'zy': '机器人工程',
        'xzb': '机器人241',
        'xy': '人工智能与机器人学院',
        'nj': '2024',
        'db': 0,
        'wdbcomment': '',
      });
      expect(parsedProfile.enrollmentYear, 2024);
      expect(parsedProfile.className, '机器人241');
      expect(parsedProfile.college, '人工智能与机器人学院');
      expect(parsedProfile.serverQualified, isFalse);

      // 1. 2024 级已修满 210 学时（含五育 40/40/25/25/30 与 ≥80 基础学时）、服务端 db=0 但无未达标说明：判定已达标并给出冷静说明。
      final okCredits = SecondClassCreditSummary.fromItems(const [
        SecondClassCreditItem(id: '1', title: '德', category: '德', hours: 50),
        SecondClassCreditItem(id: '2', title: '智', category: '智', hours: 60),
        SecondClassCreditItem(id: '3', title: '体', category: '体', hours: 40),
        SecondClassCreditItem(id: '4', title: '美', category: '美', hours: 30),
        SecondClassCreditItem(id: '5', title: '劳', category: '劳', hours: 30),
      ]);
      final okReport = evaluateSecondClassGraduation(
        credits: okCredits,
        profile: parsedProfile,
        target: const SecondClassGraduationTarget(),
        now: DateTime(2026, 12, 16),
      );
      expect(okReport.level, SecondClassWarningLevel.qualified);
      expect(okReport.gradeRatingLabel, '良好');
      expect(okReport.gradeProgressLabel, '2024 级 · 距毕业约 3 学期');
      expect(okReport.detail, contains('暂未标记达标'));

      // 2. 服务端下发明确未达标原因 wdbcomment 时优先预警。
      final serverWarnReport = evaluateSecondClassGraduation(
        credits: okCredits,
        profile: const SecondClassProfile(
          enrollmentYear: 2023,
          serverQualified: false,
          serverWarningComment: '美育模块未修满规定学时',
        ),
        target: const SecondClassGraduationTarget(),
        now: DateTime(2026, 12, 16),
      );
      expect(serverWarnReport.level, SecondClassWarningLevel.urgent);
      expect(serverWarnReport.detail, contains('美育模块未修满规定学时'));

      // 3. 大一稳步推进（2026 级第 1 学期修 24 学时 >= 应有进度 20 学时）：毕业进度正常，不因未修满四年五育下限误报。
      final freshmanReport = evaluateSecondClassGraduation(
        credits: SecondClassCreditSummary.fromItems(const [
          SecondClassCreditItem(id: 'f1', title: '智', category: '智', hours: 24),
        ]),
        profile: const SecondClassProfile(enrollmentYear: 2026),
        target: const SecondClassGraduationTarget(),
        now: DateTime(2026, 12, 16),
      );
      expect(freshmanReport.level, SecondClassWarningLevel.onTrack);
      expect(freshmanReport.totalMissingHours, closeTo(136, 0.01));

      // 4. 大四上（2023 级第 7 学期）仍有缺口：触发高危毕业预警。
      final seniorUrgent = evaluateSecondClassGraduation(
        credits: SecondClassCreditSummary.fromItems(const [
          SecondClassCreditItem(id: 's1', title: '智', category: '智', hours: 130),
        ]),
        profile: const SecondClassProfile(enrollmentYear: 2023),
        target: const SecondClassGraduationTarget(),
        now: DateTime(2026, 12, 16),
      );
      expect(seniorUrgent.level, SecondClassWarningLevel.urgent);

      // 5. 自定义五育下限未达标时记录分项缺口并持久化。
      SecondClassGraduationTarget? savedTarget;
      final controller = SecondClassController.forTesting(
        bindingCheck: () async => true,
        readOverview: () async => SecondClassOverview(
          profile: const SecondClassProfile(enrollmentYear: 2025),
          credits: okCredits,
          weekActivities: const [],
          notices: const [],
        ),
        saveGraduationTarget: (t) async => savedTarget = t,
        now: () => DateTime(2026, 12, 16),
      );
      addTearDown(controller.dispose);
      await controller.ensureStarted();
      await controller.setGraduationTarget(
        const SecondClassGraduationTarget(
          totalHours: 160,
          studyYears: 4,
          categoryMinHours: {'德': 60, '智': 0, '体': 0, '美': 0, '劳': 0},
        ),
      );
      expect(savedTarget?.minHoursFor('德'), 60);
      expect(controller.graduationReport?.level, SecondClassWarningLevel.attention);
      expect(controller.graduationReport?.categoryDeficits.single.category, '德');
      expect(
        controller.graduationReport?.categoryDeficits.single.missingHours,
        closeTo(10, 0.01),
      );
    });

    test('第十一条学年/学期预警（大一64/大二48/大三32）与官方 getStuYjsh 及审批/成绩单接口解析', () async {
      // 1. 2024 级在 2026-2027-2（大三下，5 月临近 9 月汇总）仅修 14 学时（低于大三 32 学时线）：触发高危预警并提示综测影响。
      final credits = SecondClassCreditSummary.fromItems(const [
        SecondClassCreditItem(
          id: 'y1',
          title: '大一志愿',
          category: '劳',
          hours: 68,
          developmentHours: 10,
          term: '2024-2025-1',
        ),
        SecondClassCreditItem(
          id: 'y2',
          title: '大二竞赛',
          category: '智',
          hours: 40,
          developmentHours: 20,
          term: '2025-2026-2',
        ),
        SecondClassCreditItem(
          id: 'y3',
          title: '大三讲座',
          category: '德',
          hours: 14,
          term: '2026-2027-1',
        ),
      ]);
      final report = evaluateSecondClassGraduation(
        credits: credits,
        profile: const SecondClassProfile(enrollmentYear: 2024),
        target: const SecondClassGraduationTarget(),
        now: DateTime(2027, 5, 20),
      );
      final tw = report.termWarning;
      expect(tw, isNotNull);
      expect(tw!.gradeNumber, 3);
      expect(tw.yearTargetHours, 32);
      expect(tw.yearEarnedHours, 14);
      expect(tw.yearMissingHours, 18);
      expect(tw.level, SecondClassWarningLevel.urgent);
      expect(tw.affectsComprehensiveEval, isTrue);
      // 逐学年回溯：大一 68/64 达标，大二 40/48 已结束未达标（触发历史预警），大三进行中。
      expect(tw.yearlyHistory.length, 3);
      expect(tw.yearlyHistory[0].isSatisfied, isTrue);
      expect(tw.yearlyHistory[1].isWarned, isTrue);
      expect(tw.yearlyHistory[2].isCurrentYear, isTrue);

      // 2. 官方 /userService/getStuYjsh 两种结构（汇总/毕业 + mkItem_* 模块预警）解析。
      final summaryWarn = SecondClassServerWarning.fromJson({
        'ID': '2025_BYYJ',
        'XNQ': '2025-2026-2',
        'REMARK': '请尽快修满美育',
        'DETAIL': jsonEncode([
          {'submk': '美育', 'zxs': 25, 'sjzxs': 15},
        ]),
      });
      expect(summaryWarn.isGraduation, isTrue);
      expect(summaryWarn.hasUnmet, isTrue);
      expect(summaryWarn.items.single.missingHours, closeTo(10, 0.01));

      final mkWarn = SecondClassServerWarning.fromJson({
        'ID': 'mk_2025',
        'XNQ': '2025-2026-1',
        'DETAIL': jsonEncode([
          {
            'mkItem_0_submkNames': '德育',
            'mkItem_0_yjallxs_actual': 30,
            'mkItem_0_yjallxs_std': 40,
            'mkItem_0_yjxs_actual': 20,
            'mkItem_0_yjxs_std': 20,
            'mkItem_0_yjfzxs_actual': 10,
            'mkItem_0_yjfzxs_std': -1,
          },
        ]),
      });
      expect(mkWarn.isModuleWarning, isTrue);
      expect(mkWarn.dimensions.single.diffTotal, closeTo(10, 0.01));
      expect(mkWarn.dimensions.single.baseNotReached, isFalse);

      // 3. 审批、自选成绩单与官方 PDF 导出 API 契约验证。
      final seenRequests = <String, Map<String, dynamic>>{};
      final cookieStore = PortalCookieStore(storage: _MemoryStorage());
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) {
          final path = options.uri.path;
          if (path.endsWith('/login_ahpu.jsp')) {
            return ResponseBody.fromString(
              "<script>window.location='/yb/#/?yb_uid=mock_uid_approve_99';</script>",
              200,
            );
          }
          if (path.endsWith('/wxController/isUserBind')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': {
                  'userId': 'mock_uid_approve_99',
                  'xh': '202512340001',
                  'xm': '测试同学',
                  'unapprova': 3,
                },
              }),
              200,
            );
          }
          if (path.endsWith('/wxController/flow') && options.method == 'GET') {
            seenRequests['flow_get'] = Map<String, dynamic>.from(
              options.queryParameters,
            );
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': [
                  {
                    'ID': 'node_01',
                    'RELATIVEID': 'rel_01',
                    'APTYPE': 4,
                    'TITLE': '蓝桥杯省一学时认定',
                    'SPZT': 0,
                    'ZZMC': '人工智能学院',
                    'ZZBH': 'zz_01',
                    'CREATETIME': '2026-12-15 10:00:00',
                    'SPYJ': '',
                  },
                ],
              }),
              200,
            );
          }
          if (path.endsWith('/wxController/flow') && options.method == 'POST') {
            seenRequests['flow_post'] = Map<String, dynamic>.from(
              options.data as Map,
            );
            return ResponseBody.fromString(
              jsonEncode({'code': 200, 'msg': '提交成功', 'data': 'ok'}),
              200,
            );
          }
          if (path.endsWith('/wxController/processInfo')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': [
                  {
                    'JS': '班级初审',
                    'SPZT': '通过',
                    'SPTIME': '2026-12-15 11:00',
                    'SPYJ': '材料齐全',
                  },
                ],
              }),
              200,
            );
          }
          if (path.endsWith('/wxController/getXfsq')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': {
                  'info': [
                    {
                      'SBJX': '省级一等奖',
                      'HJSJ': '2026-11-20',
                      'ALLXS': '12',
                      'INTRO': '附获奖证书扫描件',
                    },
                  ],
                  'media': '',
                  'file_sev_domain': '',
                },
              }),
              200,
            );
          }
          if (path.endsWith('/userService/sendMail')) {
            seenRequests['sendMail'] = Map<String, dynamic>.from(
              options.data as Map,
            );
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': '/download/cjd_demo.pdf',
              }),
              200,
            );
          }
          if (path.endsWith('/wxController/getGrcjList')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': [
                  {
                    'id': 'rec_1',
                    'hdmc': '全国机器人竞赛',
                    'jx': '一等奖',
                    'xs': 0,
                    'fzxs': 16,
                    'zxlx': '竞赛',
                  },
                ],
              }),
              200,
            );
          }
          if (path.endsWith('/wxController/zxcjd')) {
            seenRequests['zxcjd'] = Map<String, dynamic>.from(
              options.data as Map,
            );
            return ResponseBody.fromString(
              jsonEncode({'code': 200, 'msg': 'ok', 'data': 'ok'}),
              200,
            );
          }
          if (path.endsWith('/userService/generateOptionalReport')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': 200,
                'msg': 'ok',
                'data': '/download/cjd_optional.pdf',
              }),
              200,
            );
          }
          return ResponseBody.fromString(
            jsonEncode({'code': 200, 'msg': 'ok', 'data': const []}),
            200,
          );
        });
      final transport = CampusTransport.fromDio(dio, cookieStore: cookieStore);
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

      final approvals = await SecondClassApi.fetchApprovals(spzt: 0);
      expect(approvals.single.title, '蓝桥杯省一学时认定');
      expect(approvals.single.typeLabel, '结果认定申请');
      expect(seenRequests['flow_get']?['openId'], 'mock_uid_approve_99');

      final detail = await SecondClassApi.fetchApprovalDetail(approvals.single);
      expect(detail.processNodes.single.role, '班级初审');
      expect(detail.summaryFields.any((f) => f.value == '省级一等奖'), isTrue);

      final submitMsg = await SecondClassApi.submitApproval(
        nodeId: 'node_01',
        status: 1,
        advice: '同意认定',
        type: 4,
      );
      expect(submitMsg, '提交成功');
      expect(seenRequests['flow_post']?['nodeId'], 'node_01');
      expect(seenRequests['flow_post']?['status'], '1');

      final fullUrl = await SecondClassApi.requestOfficialTranscriptUrl();
      expect(fullUrl, endsWith('/download/cjd_demo.pdf'));
      expect(seenRequests['sendMail']?['userId'], 'mock_uid_approve_99');

      final optList = await SecondClassApi.fetchOptionalTranscriptItems(
        isPosition: false,
      );
      expect(optList.single.activityName, '全国机器人竞赛');
      await SecondClassApi.saveOptionalTranscriptSelection(
        ids: const ['rec_1'],
        isPosition: false,
      );
      expect(seenRequests['zxcjd']?['cjids'], 'rec_1');
      expect(seenRequests['zxcjd']?['pxs'], '0');
      final optUrl = await SecondClassApi.requestOptionalTranscriptUrl();
      expect(optUrl, endsWith('/download/cjd_optional.pdf'));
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
        fetchDetail: (id, {fallback, studentId}) async =>
            (fallback ?? futureActivity).copyWith(description: '聚焦项目打磨与路演辅导'),
        enrol: (_, {needsApproval = false}) async => '报名通过',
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

      // 返回主页切至「我的活动」验证课表同步开关默认关闭且可切换
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('我的活动'));
      await tester.pumpAndSettle();
      final switchFinder = find.byKey(
        const Key('second_class_sync_timetable_switch'),
      );
      expect(switchFinder, findsOneWidget);
      expect(controller.syncToTimetable, isFalse);
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();
      expect(controller.syncToTimetable, isTrue);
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

    testWidgets('活动广场分类弹层、隐藏已结束、组织弹层与我的活动往期状态修正（320px 无溢出）', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const openAct = SecondClassActivity(
        id: 'ac_open',
        name: '机器人前沿公开课',
        category: '智',
        organizer: '人工智能学院',
        startTime: '2030-12-22 14:00:00',
        endTime: '2030-12-22 16:00:00',
      );
      const endedAct = SecondClassActivity(
        id: 'ac_ended',
        name: '往期消防安全演练',
        category: '德',
        organizer: '保卫处',
        startTime: '2025-10-10 14:00:00',
        endTime: '2025-10-10 16:00:00',
      );
      const longAct = SecondClassActivity(
        id: 'ac_long_ui',
        name: '共享书香打卡计划',
        category: '美',
        startTime: '2030-09-13 16:00:00',
        endTime: '2030-12-31 16:00:00',
      );
      final overview = SecondClassOverview(
        profile: const SecondClassProfile(
          major: '机械工程',
          orgs: [
            SecondClassOrg(
              id: 'o1',
              name: '青年志愿者协会',
              category: '志愿公益',
              isManager: true,
            ),
          ],
        ),
        credits: SecondClassCreditSummary.fromItems(const []),
        weekActivities: [openAct, endedAct],
        notices: const [
          SecondClassNotice(
            id: 'n1',
            title: '2025 学分认定公告',
            publisher: '校团委',
            publishedAt: '2025-09-01',
          ),
        ],
        weekActivityCount: 148,
        weekEnrolCount: 5906,
        fetchedAt: DateTime(2030, 12, 15, 10, 0),
      );
      final controller = SecondClassController.forTesting(
        bindingCheck: () async => true,
        readOverview: () async => overview,
        readMyActivities: () async => [endedAct, longAct],
        fetchOverview: () async => overview,
        fetchTopics: () async => const [
          SecondClassTopic(value: 'k1', label: '团学活动'),
          SecondClassTopic(value: 'k2', label: '志愿服务'),
        ],
        fetchSquare: ({pageIndex = 0, type = '0'}) async => [
          openAct,
          endedAct,
          longAct,
        ],
        fetchByTopic: (kcnr, {page = 1}) async => [openAct],
        fetchMyActivities: ({pageIndex = 0, isTeam = false}) async => [
          endedAct,
          longAct,
        ],
        now: () => DateTime(2030, 12, 15, 12, 0),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: appDarkTheme(),
          home: SecondClassPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 学分总览：点击「加入组织」弹出组织列表；系统通知可展开。
      await tester.tap(find.byKey(const Key('second_class_third_stat_tile')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('second_class_orgs_sheet')), findsOneWidget);
      expect(find.text('青年志愿者协会'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      final creditsScrollable = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_notices_toggle')),
        160,
        scrollable: creditsScrollable,
      );
      await tester.ensureVisible(
        find.byKey(const Key('second_class_notices_toggle')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('second_class_notices_toggle')));
      await tester.pumpAndSettle();
      expect(find.textContaining('校团委'), findsOneWidget);

      // 2. 活动广场：默认「最新活动」、支持隐藏已结束与弹层选分类。
      await tester.tap(find.text('活动广场'));
      await tester.pumpAndSettle();
      expect(controller.squareChannel, SecondClassChannel.latest);
      expect(find.text('机器人前沿公开课'), findsOneWidget);
      expect(find.text('往期消防安全演练'), findsOneWidget);

      await tester.tap(find.byKey(const Key('second_class_hide_ended_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('往期消防安全演练'), findsNothing);
      expect(find.text('机器人前沿公开课'), findsOneWidget);

      await tester.tap(find.byKey(const Key('second_class_topic_picker')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('second_class_topic_sheet')), findsOneWidget);
      await tester.tap(find.byKey(const Key('second_class_topic_k2')));
      await tester.pumpAndSettle();
      expect(controller.selectedTopicValue, 'k2');

      // 3. 我的活动：往期活动显示「已结束」而非绿色「已报名」，长期活动带时长标签。
      await tester.tap(find.text('我的活动'));
      await tester.pumpAndSettle();
      expect(find.text('往期消防安全演练'), findsOneWidget);
      // 仅未结束的长期活动显示「已报名」，已结束活动不再误标「已报名」。
      expect(find.text('已报名'), findsOneWidget);
      expect(find.text('长期 · 共 110 天'), findsOneWidget);
      await tester.tap(find.text('已结束').first);
      await tester.pumpAndSettle();
      expect(find.text('往期消防安全演练'), findsOneWidget);
      expect(find.text('已报名'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('毕业预警卡片自定义五育标准、缺口一键找活动与学习页状态徽章联动（320px 无溢出）', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const moralAct = SecondClassActivity(
        id: 'ac_moral',
        name: '青年马克思主义宣讲',
        category: '德',
        startTime: '2030-12-22 14:00:00',
        endTime: '2030-12-22 16:00:00',
      );
      const sportAct = SecondClassActivity(
        id: 'ac_sport',
        name: '校园荧光夜跑',
        category: '体',
        startTime: '2030-12-22 19:00:00',
        endTime: '2030-12-22 20:30:00',
      );
      final overview = SecondClassOverview(
        profile: const SecondClassProfile(enrollmentYear: 2024),
        credits: SecondClassCreditSummary.fromItems(const [
          SecondClassCreditItem(id: '1', title: '智', category: '智', hours: 90),
          SecondClassCreditItem(id: '2', title: '德', category: '德', hours: 10),
        ]),
        weekActivities: const [moralAct, sportAct],
        notices: const [],
        fetchedAt: DateTime(2026, 12, 16, 10, 0),
      );
      final controller = SecondClassController.forTesting(
        bindingCheck: () async => true,
        readOverview: () async => overview,
        fetchOverview: () async => overview,
        fetchSquare: ({pageIndex = 0, type = '0'}) async => const [
          moralAct,
          sportAct,
        ],
        now: () => DateTime(2026, 12, 16, 12, 0),
      );
      addTearDown(controller.dispose);

      // 1. 学习页二课卡片展示毕业预警徽章与缺口摘要。
      await tester.pumpWidget(
        MaterialApp(
          theme: appDarkTheme(),
          home: Scaffold(body: SecondClassStudyCard(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('second_class_study_warning_badge')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('second_class_study_warning_summary')),
        findsOneWidget,
      );

      // 2. 二课主页：打开标准弹层设置德育下限 30，保存后出现德育缺口快捷找活动按钮。
      await tester.pumpWidget(
        MaterialApp(
          theme: appDarkTheme(),
          home: SecondClassPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      final pageScrollable = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_target_edit_btn')),
        140,
        scrollable: pageScrollable,
      );
      expect(
        find.byKey(const Key('second_class_graduation_warning_card')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('second_class_target_edit_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('second_class_target_sheet')), findsOneWidget);
      final sheetScrollable = find
          .descendant(
            of: find.byKey(const Key('second_class_target_sheet')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_target_cat_德')),
        140,
        scrollable: sheetScrollable,
      );
      await tester.enterText(
        find.byKey(const Key('second_class_target_cat_德')),
        '30',
      );
      await tester.pump();
      expect(find.text('合计 150 学时'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_target_save_btn')),
        140,
        scrollable: sheetScrollable,
      );
      await tester.tap(find.byKey(const Key('second_class_target_save_btn')));
      await tester.pumpAndSettle();

      // 3. 点击德育缺口快捷标签：自动切活动广场「可报名」并仅保留德育活动。
      final gapBtn = find.byKey(const Key('second_class_gap_action_德'));
      await tester.scrollUntilVisible(gapBtn, 140, scrollable: pageScrollable);
      expect(gapBtn, findsOneWidget);
      await tester.tap(gapBtn);
      await tester.pumpAndSettle();
      expect(controller.squareChannel, SecondClassChannel.enrollable);
      expect(
        find.byKey(const Key('second_class_square_cat_filter_chip')),
        findsOneWidget,
      );
      expect(find.text('青年马克思主义宣讲'), findsOneWidget);
      expect(find.text('校园荧光夜跑'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('审批中心、二课成绩单与学期预警详情完整交互（320px 窄屏无溢出）', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var approvedCount = 0;
      List<String> savedOptionalIds = const [];
      String? sentEmail;
      final tempPdf = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}test_cjd.pdf',
      );

      final pendingItem = const SecondClassApprovalItem(
        nodeId: 'n_101',
        relativeId: 'r_101',
        apType: 4,
        title: '挑战杯获奖学时申报',
        status: SecondClassApprovalStatus.pending,
        orgName: '人工智能学院',
        createdAt: '2026-12-15 09:00',
      );

      final overview = SecondClassOverview(
        profile: const SecondClassProfile(
          name: '测试同学',
          studentId: '202512340001',
          enrollmentYear: 2024,
          college: '人工智能学院',
          className: '机器人241',
          email: 'demo@example.com',
          baseHours: 86,
          developmentHours: 24,
          categoryBreakdown: {
            '德': SecondClassCategoryBreakdown(baseHours: 25, developmentHours: 5),
            '智': SecondClassCategoryBreakdown(baseHours: 20, developmentHours: 19),
            '体': SecondClassCategoryBreakdown(baseHours: 16, developmentHours: 0),
            '美': SecondClassCategoryBreakdown(baseHours: 10, developmentHours: 0),
            '劳': SecondClassCategoryBreakdown(baseHours: 15, developmentHours: 0),
          },
        ),
        credits: SecondClassCreditSummary.fromItems(const [
          SecondClassCreditItem(
            id: 'c1',
            title: '思政宣讲',
            category: '德',
            hours: 30,
            developmentHours: 5,
            term: '2024-2025-1',
            sixSpecialModule: '正',
          ),
          SecondClassCreditItem(
            id: 'c2',
            title: '蓝桥杯竞赛',
            category: '智',
            hours: 39,
            developmentHours: 19,
            term: '2025-2026-1',
            sixSpecialModule: '学',
          ),
          SecondClassCreditItem(
            id: 'c3',
            title: '校园长跑',
            category: '体',
            hours: 16,
            term: '2025-2026-2',
            sixSpecialModule: '壮',
          ),
          SecondClassCreditItem(
            id: 'c4',
            title: '合唱展演',
            category: '美',
            hours: 10,
            term: '2026-2027-1',
            sixSpecialModule: '乐',
          ),
          SecondClassCreditItem(
            id: 'c5',
            title: '志愿服务',
            category: '劳',
            hours: 15,
            term: '2026-2027-1',
            sixSpecialModule: '勤',
          ),
        ]),
        weekActivities: const [],
        notices: const [],
        pendingApprovalCount: 2,
        serverWarnings: const [
          SecondClassServerWarning(
            id: '2025_ls',
            academicYear: '2025-2026',
            items: [
              SecondClassServerWarningItem(
                category: '',
                requiredHours: 48,
                earnedHours: 55,
              ),
            ],
          ),
        ],
        fetchedAt: DateTime(2026, 12, 16, 10, 0),
      );

      final controller = SecondClassController.forTesting(
        bindingCheck: () async => true,
        readOverview: () async => overview,
        readMyActivities: () async => const [],
        fetchOverview: () async => overview,
        fetchTopics: () async => const [],
        fetchSquare: ({pageIndex = 0, type = '0'}) async => const [],
        fetchMyActivities: ({pageIndex = 0, isTeam = false}) async => const [],
        fetchApprovals: ({pageIndex = 0, spzt = 0}) async =>
            spzt == 0 && approvedCount == 0 ? [pendingItem] : const [],
        fetchApprovalDetail: (item) async => SecondClassApprovalDetail(
          item: item,
          summaryFields: const [(label: '认定项', value: '挑战杯省级一等奖')],
          processNodes: const [
            SecondClassApprovalProcessNode(
              role: '班级初审',
              statusText: '通过',
              time: '2026-12-15 10:00',
              advice: '同意上报',
            ),
          ],
        ),
        submitApproval: ({
          required nodeId,
          required status,
          required advice,
          required type,
          signature,
        }) async {
          approvedCount++;
          return '提交成功';
        },
        requestOfficialTranscriptUrl: ({email = ''}) async {
          if (email.isNotEmpty) sentEmail = email;
          return 'http://example.invalid/cjd.pdf';
        },
        fetchOptionalTranscriptItems: ({required isPosition}) async => const [
          SecondClassTranscriptRecord(
            id: 'opt_1',
            activityName: '机器人大赛',
            award: '省级一等奖',
            baseHours: 0,
            developmentHours: 16,
          ),
        ],
        saveOptionalTranscriptSelection: ({
          required ids,
          required isPosition,
        }) async {
          savedOptionalIds = ids;
        },
        requestOptionalTranscriptUrl: () async =>
            'http://example.invalid/cjd_opt.pdf',
        downloadTranscriptPdf: (url, {fileName = ''}) async => tempPdf,
        now: () => DateTime(2026, 12, 16, 12, 0),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: SecondClassPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 快捷入口栏展示待办红点
      expect(find.byKey(const Key('second_class_quick_actions')), findsOneWidget);
      expect(find.byKey(const Key('second_class_approval_badge')), findsOneWidget);
      expect(find.text('2'), findsOneWidget);

      // 2. 进入审批中心 -> 打开待办详情 -> 同意审批
      await tester.tap(find.byKey(const Key('second_class_entry_approval')));
      await tester.pumpAndSettle();
      expect(find.byType(SecondClassApprovalPage), findsOneWidget);
      expect(find.textContaining('挑战杯获奖学时申报'), findsOneWidget);

      await tester.tap(find.byKey(const Key('second_class_approval_item_n_101')));
      await tester.pumpAndSettle();
      expect(find.byType(SecondClassApprovalDetailPage), findsOneWidget);
      expect(find.text('挑战杯省级一等奖'), findsOneWidget);
      expect(find.text('班级初审'), findsOneWidget);

      final detailScroll = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_approval_approve_btn')),
        160,
        scrollable: detailScroll,
      );
      await tester.tap(find.byKey(const Key('second_class_approval_approve_btn')));
      await tester.pumpAndSettle();
      expect(approvedCount, 1);
      expect(controller.pendingApprovalCount, 0);

      await tester.pageBack();
      await tester.pumpAndSettle();

      // 3. 进入二课成绩单 -> 验证导出完整版 PDF、发邮箱与自选竞赛配置
      await tester.tap(find.byKey(const Key('second_class_entry_transcript')));
      await tester.pumpAndSettle();
      expect(find.byType(SecondClassTranscriptPage), findsOneWidget);
      expect(
        find.byKey(const Key('second_class_transcript_grade_badge')),
        findsOneWidget,
      );

      final transcriptScroll = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_transcript_download_btn')),
        140,
        scrollable: transcriptScroll,
      );
      await tester.ensureVisible(
        find.byKey(const Key('second_class_transcript_download_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('second_class_transcript_download_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('second_class_transcript_export_sheet')),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const Key('second_class_transcript_email_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('second_class_transcript_email_send_btn')),
      );
      await tester.pumpAndSettle();
      expect(sentEmail, 'demo@example.com');

      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_transcript_pick_award_btn')),
        140,
        scrollable: transcriptScroll,
      );
      await tester.tap(
        find.byKey(const Key('second_class_transcript_pick_award_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('second_class_optional_rec_opt_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('second_class_optional_save_btn')));
      await tester.pumpAndSettle();
      expect(savedOptionalIds, ['opt_1']);

      await tester.pageBack();
      await tester.pumpAndSettle();

      // 4. 进入学期与毕业预警详情 -> 验证本学年预警、历学年回溯与官方预警记录
      await tester.tap(find.byKey(const Key('second_class_entry_warning')));
      await tester.pumpAndSettle();
      expect(find.byType(SecondClassWarningDetailPage), findsOneWidget);
      expect(
        find.byKey(const Key('second_class_term_warning_card')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('second_class_year_row_3')), findsOneWidget);

      final warningScroll = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_server_warnings_card')),
        180,
        scrollable: warningScroll,
      );
      expect(find.textContaining('2025-2026 学年汇总成绩预警'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('多重学时认定档位、详情扩展字段与系统通知 HTML 正文解析', () {
      final act = SecondClassActivity.fromJson({
        'ACIDS': 'act_multi_1',
        'NAME': '学科竞赛创新赛',
        'HDXSMC': '二课课程',
        'HDLX': '和 美',
        'HDBQ': '科技竞赛',
        'XQ': '全部',
        'JBDW': '人工智能学院',
        'LOCATION': '线上',
        'LXDH': '13800138000',
        'QDNUM': 0,
        'YJCG': '完成作品提交与答辩',
        'JFXZ': '0',
        'SQDW': 'zz_ai',
        'HDXS': 1,
        'star': 9.5,
        'canEvaluate': true,
        'zdls': [
          {'NAME': '张指导'},
        ],
        'fqr': [
          {'NAME': '李发起'},
        ],
        'credit': [
          {'id': 't1', 'description': '一等奖', 'score': 0, 'fzxs': 20},
          {'id': 't2', 'description': '二等奖', 'score': 0, 'fzxs': 16},
          {'id': 't3', 'description': '三等奖', 'score': 0, 'fzxs': 12},
          {'id': 't4', 'description': '参与奖', 'score': 4, 'fzxs': 0},
        ],
      });
      expect(act.creditTiers.length, 4);
      expect(act.creditTiers.first.label, '一等奖');
      expect(act.creditTiers.first.developmentHours, 20);
      expect(act.creditTiers.last.baseHours, 4);
      expect(act.creditSummaryBadge, '4 档认定 · 最高 20 学时');
      expect(act.advisors, ['张指导']);
      expect(act.initiators, ['李发起']);
      expect(act.signInLimit, 0);
      expect(act.starRating, 9.5);
      expect(act.showGradePublicity, isTrue);

      final blocks = parseSecondClassHtmlBlocks(
        '<script>alert(1)</script><h3>通知标题</h3><p>第一段&nbsp;&ldquo;测试&rdquo;<br/>第二行</p>'
        '<ul><li>要点一</li></ul><img src="/upload/a.png"/>',
        resolveImageUrl: (src) => 'http://example.invalid$src',
      );
      expect(blocks.map((b) => b.type).toList(), [
        SecondClassContentBlockType.heading,
        SecondClassContentBlockType.paragraph,
        SecondClassContentBlockType.paragraph,
        SecondClassContentBlockType.paragraph,
        SecondClassContentBlockType.image,
      ]);
      expect(blocks[0].text, '通知标题');
      expect(blocks[1].text, '第一段 “测试”');
      expect(blocks[2].text, '第二行');
      expect(blocks[3].text, '• 要点一');
      expect(blocks[4].text, 'http://example.invalid/upload/a.png');
    });

    testWidgets('活动多重认定表、课程记录、课程评价提交与系统通知详情交互（320px 窄屏无溢出）', (tester) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var submittedStar = 0;
      var submittedText = '';
      var submittedTags = <String>[];
      var hasSubmitted = false;

      const activity = SecondClassActivity(
        id: 'act_detail_99',
        name: '人工智能创新设计大赛',
        category: '智',
        organizer: '人工智能学院',
        location: '线上',
        startTime: '2026-12-10 14:00:00',
        endTime: '2026-12-10 18:00:00',
        description: '参赛队伍需提交设计与演示视频。',
        expectedOutcome: '提交项目代码与路演 PPT',
        activityForm: '二课课程',
        courseTypeText: '学 创',
        topicLabel: '科技竞赛',
        campus: '全部',
        contactPhone: '13800138000',
        signInLimit: 1,
        requiredPoints: '0',
        audience: '人工智能学院全体本科生',
        advisors: ['张老师'],
        initiators: ['李同学'],
        orgCode: 'zz_ai',
        activityFormCode: 1,
        starRating: 9.0,
        enrolled: true,
        enrolStatusText: '报名通过',
        canEvaluate: true,
        creditTiers: [
          SecondClassCreditTier(label: '一等奖', baseHours: 0, developmentHours: 20),
          SecondClassCreditTier(label: '二等奖', baseHours: 0, developmentHours: 16),
          SecondClassCreditTier(label: '参与奖', baseHours: 4, developmentHours: 0),
        ],
      );

      final overview = SecondClassOverview(
        profile: const SecondClassProfile(name: '测试同学', studentId: '202512340001'),
        credits: SecondClassCreditSummary.fromItems(const []),
        weekActivities: const [],
        notices: const [
          SecondClassNotice(
            id: 'notice_1',
            title: '关于第二课堂共性问题与解决办法',
            publisher: '校第二课堂运营中心',
            publishedAt: '2025-11-22 04:33:35',
          ),
        ],
        fetchedAt: DateTime(2026, 12, 16, 10, 0),
      );

      final controller = SecondClassController.forTesting(
        bindingCheck: () async => true,
        readOverview: () async => overview,
        readMyActivities: () async => const [],
        fetchOverview: () async => overview,
        fetchTopics: () async => const [],
        fetchSquare: ({pageIndex = 0, type = '0'}) async => const [],
        fetchMyActivities: ({pageIndex = 0, isTeam = false}) async => const [],
        fetchDetail: (acid, {fallback, studentId}) async => activity,
        fetchEnrolRecords: ({required acid, pageIndex = 0, keyword = ''}) async =>
            const [
              SecondClassEnrolRecord(label: '张三（202512340001）', statusText: '审核通过'),
            ],
        fetchSignInRecords: ({required acid, orgCode = '', page = 1}) async =>
            const SecondClassSignInPage(
              mySignInCount: 2,
              records: [
                SecondClassSignInRecord(name: '张三', time: '2026-12-10 14:05'),
              ],
            ),
        fetchGradePublicity: ({required acid, pageIndex = 0, keyword = ''}) async =>
            const [
              SecondClassGradeRecord(
                name: '张三',
                award: '一等奖',
                baseHours: 0,
                developmentHours: 20,
              ),
            ],
        fetchEvaluations: ({required acid, required mineOnly}) async {
          if (mineOnly) {
            return hasSubmitted
                ? [
                    SecondClassEvaluationItem(
                      content: submittedText,
                      createdAt: '2026-12-16 14:30',
                    ),
                  ]
                : const [];
          }
          return const [
            SecondClassEvaluationItem(
              content: '活动组织有序，收获很大',
              createdAt: '2026-12-11 09:00',
            ),
          ];
        },
        fetchEvaluationTags: ({required acid}) async => (
          evalTags: const [
            SecondClassEvalTag(key: 't1', label: '内容充实'),
            SecondClassEvalTag(key: 't2', label: '组织有序'),
          ],
          courseTags: const [SecondClassEvalTag(key: 'c1', label: '实践性强')],
        ),
        submitEvaluation: ({
          required acid,
          required star,
          required content,
          required evalTagKeys,
          courseTagKeys = const [],
        }) async {
          submittedStar = star;
          submittedText = content;
          submittedTags = evalTagKeys;
          hasSubmitted = true;
          return '提交成功';
        },
        fetchNoticeDetail: (id, {fallback}) async => SecondClassNoticeDetail(
          id: id,
          title: fallback?.title ?? '关于第二课堂共性问题与解决办法',
          publisher: '校第二课堂运营中心',
          publishedAt: '2025-11-22 04:33:35',
          htmlContent: '<p>同学你好：请及时完成活动评价以结算学时。</p><p>如有疑问请联系学院团委。</p>',
        ),
        now: () => DateTime(2026, 12, 16, 12, 0),
      );
      addTearDown(controller.dispose);

      // A. 验证活动详情页：多重认定表、课程记录（报名/签到/成绩公示）与课程评价提交
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: SecondClassDetailPage(
            activity: activity,
            controller: controller,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final detailScroll = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_credit_tiers_card')),
        180,
        scrollable: detailScroll,
      );
      expect(find.text('认定信息'), findsOneWidget);
      expect(find.text('一等奖'), findsOneWidget);
      expect(find.text('参与奖'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_detail_enrol_records')),
        180,
        scrollable: detailScroll,
      );
      await tester.tap(
        find.byKey(const Key('second_class_detail_enrol_records')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SecondClassEnrolRecordsPage), findsOneWidget);
      expect(find.textContaining('张三'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_detail_signin_records')),
        140,
        scrollable: detailScroll,
      );
      await tester.tap(
        find.byKey(const Key('second_class_detail_signin_records')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SecondClassSignInRecordsPage), findsOneWidget);
      expect(find.text('你已签到 2 次'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_detail_grade_publicity')),
        140,
        scrollable: detailScroll,
      );
      await tester.tap(
        find.byKey(const Key('second_class_detail_grade_publicity')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SecondClassGradePublicityPage), findsOneWidget);
      expect(find.text('一等奖'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_detail_evaluation')),
        180,
        scrollable: detailScroll,
      );
      await tester.tap(find.byKey(const Key('second_class_detail_evaluation')));
      await tester.pumpAndSettle();
      expect(find.byType(SecondClassEvaluationPage), findsOneWidget);
      await tester.tap(find.byKey(const Key('second_class_eval_write_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('second_class_eval_star_9')));
      await tester.enterText(
        find.byKey(const Key('second_class_eval_input')),
        '干货满满，指导老师很负责',
      );
      final submitScroll = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_eval_tag_t1')),
        140,
        scrollable: submitScroll,
      );
      await tester.ensureVisible(
        find.byKey(const Key('second_class_eval_tag_t1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('second_class_eval_tag_t1')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_eval_submit_btn')),
        180,
        scrollable: submitScroll,
      );
      await tester.ensureVisible(
        find.byKey(const Key('second_class_eval_submit_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('second_class_eval_submit_btn')));
      await tester.pumpAndSettle();
      expect(submittedStar, 9);
      expect(submittedText, '干货满满，指导老师很负责');
      expect(submittedTags, ['t1']);
      expect(find.text('感谢你的评价！'), findsOneWidget);

      // B. 重置路由栈并验证主页系统通知点击可打开正文详情页
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        MaterialApp(
          theme: appDarkTheme(),
          home: SecondClassPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      final homeScroll = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_notices_toggle')),
        180,
        scrollable: homeScroll,
      );
      await tester.ensureVisible(
        find.byKey(const Key('second_class_notices_toggle')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('second_class_notices_toggle')));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('second_class_notice_item_notice_1')),
        140,
        scrollable: homeScroll,
      );
      await tester.ensureVisible(
        find.byKey(const Key('second_class_notice_item_notice_1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('second_class_notice_item_notice_1')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SecondClassNoticeDetailPage), findsOneWidget);
      expect(find.textContaining('请及时完成活动评价以结算学时'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('活动详情网页版路由符合官方 info JSON 规范且导航脚本校验会话就绪', () {
      expect(
        SecondClassApi.activityDetailHashRoute(
          const SecondClassActivity(id: '', name: '空活动'),
        ),
        isEmpty,
      );

      final route = SecondClassApi.activityDetailHashRoute(
        const SecondClassActivity(
          id: 'ac_9001',
          name: '测试活动',
          orgCode: 'org_88',
        ),
      );
      expect(route, startsWith('/page_hd/detail/detail?info='));
      final parsedUri = Uri.parse('http://localhost$route');
      final rawInfo = parsedUri.queryParameters['info'];
      expect(rawInfo, isNotNull);
      final infoMap =
          jsonDecode(Uri.decodeComponent(rawInfo!)) as Map<String, dynamic>;
      expect(infoMap['acid'], 'ac_9001');
      expect(infoMap['sqdw'], 'org_88');

      final routeNoOrg = SecondClassApi.activityDetailHashRoute(
        const SecondClassActivity(id: 'ac_9002', name: '无单位活动'),
      );
      final noOrgInfo =
          jsonDecode(
                Uri.decodeComponent(
                  Uri.parse(
                    'http://localhost$routeNoOrg',
                  ).queryParameters['info']!,
                ),
              )
              as Map<String, dynamic>;
      expect(noOrgInfo, {'acid': 'ac_9002'});

      final script = SecondClassWebViewPage.buildPostLoginNavigationScript(
        route,
      );
      expect(script, contains('#/page_hd/detail/detail?info='));
      expect(script, contains("localStorage.getItem('userId')"));
      expect(script, contains("localStorage.getItem('userInfo')"));
      expect(script, contains('window.location.hash = target'));
    });
  });
}
