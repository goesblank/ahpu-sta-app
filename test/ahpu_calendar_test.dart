import 'package:ahpu_campus_app/core/schedule/ahpu_calendar.dart';
import 'package:ahpu_campus_app/core/theme.dart';
import 'package:ahpu_campus_app/mini_apps/calendar/calendar_api.dart';
import 'package:ahpu_campus_app/mini_apps/calendar/calendar_controller.dart';
import 'package:ahpu_campus_app/mini_apps/calendar/calendar_page.dart';
import 'package:ahpu_campus_app/mini_apps/score/score_controller.dart';
import 'package:ahpu_campus_app/mini_apps/score/score_models.dart';
import 'package:ahpu_campus_app/mini_apps/score/score_page.dart';
import 'package:ahpu_campus_app/mini_apps/timetable/timetable_controller.dart';
import 'package:ahpu_campus_app/mini_apps/timetable/timetable_models.dart';
import 'package:ahpu_campus_app/mini_apps/timetable/timetable_remote_source.dart';
import 'package:ahpu_campus_app/mini_apps/timetable/timetable_timing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubCalendarController extends CalendarController {
  @override
  Future<void> ensureLoaded() async {}

  @override
  Future<void> refreshOfficialLinks() async {}
}

void main() {
  group('AhpuCalendar 校历与 12 节作息表', () {
    test('2026-2027 学年第一学期周次、法定节假日与重要事项准确', () {
      final sem = AhpuCalendar.semester2026Fall;
      expect(sem.termCode, '2026-2027-1');
      expect(sem.start, DateTime(2026, 8, 31));
      expect(sem.end, DateTime(2027, 1, 17));
      expect(sem.maxWeeks, 20);

      expect(sem.weekOf(DateTime(2026, 8, 29)), 0);
      expect(sem.statusLabelAt(DateTime(2026, 8, 29)), '预备周（第 0 周）');
      expect(sem.weekOf(DateTime(2026, 8, 31)), 1);
      expect(sem.statusLabelAt(DateTime(2026, 8, 31)), '第 1 周');
      expect(sem.weekOf(DateTime(2026, 12, 14)), 16);
      expect(sem.statusLabelAt(DateTime(2026, 12, 14)), '第 16 周');
      expect(sem.statusLabelAt(DateTime(2027, 1, 18)), '寒假中');

      expect(sem.markOn(DateTime(2026, 9, 25))?.label, '中秋节');
      expect(sem.markOn(DateTime(2026, 9, 25))?.isStatutoryHoliday, isTrue);
      expect(sem.markOn(DateTime(2026, 10, 1))?.label, '国庆节');
      expect(sem.markOn(DateTime(2027, 1, 1))?.label, '元旦');

      expect(
        sem.milestonesOn(DateTime(2026, 11, 1)).map((m) => m.title),
        contains('期中教学检查'),
      );
      expect(
        sem.milestonesOn(DateTime(2027, 1, 10)).map((m) => m.title),
        contains('考试及实践周'),
      );
    });

    test('默认课表 12 节作息与校历标准作息表完全一致', () {
      final periods = TimetableController.defaultPeriods();
      expect(periods, hasLength(12));
      expect(AhpuCalendar.standardPeriods, hasLength(12));
      for (var i = 0; i < 12; i++) {
        expect(periods[i].node, AhpuCalendar.standardPeriods[i].node);
        expect(periods[i].start, AhpuCalendar.standardPeriods[i].start);
        expect(periods[i].end, AhpuCalendar.standardPeriods[i].end);
      }
      expect(const TimetableSettings().nodesPerDay, 12);
    });

    test('安工程 5 分钟小课间实验课连堂压缩为满 90 分钟', () {
      final segs = resolveTimingSegments(
        periods: TimetableController.defaultPeriods(),
        startNode: 1,
        endNode: 2,
        kind: CourseTimingKind.lab,
      );
      expect(segs, hasLength(1));
      expect(segs.single.label, '08:00-09:30');
    });

    test('EAMS 课表解析自动对齐内置校历开学日期', () {
      const html = '''
      <script>
        var unitCount = 12;
        activity = new TaskActivity("1","王老师","CS101","数据结构(CS101.01)","1","5教201","01110000000000000000",null,"","","","");
        index = 0*unitCount+0;
        table0.activities[index][table0.activities[index].length]=activity;
      </script>
      ''';
      final snapshot = AhpuJwxtTimetableSource.parseEamsCourseTableHtml(
        html,
        termCode: '2026-2027-1',
      );
      expect(snapshot.settings.nodesPerDay, 12);
      expect(snapshot.settings.termStartDate, DateTime(2026, 8, 31));
    });

    test('解析教务处官网校历栏目 HTML 并去重', () {
      const html = '''
      <ul>
        <li><a href="/2026/0703/c593a274649/page.htm">安徽工程大学2026-2027学年校历</a></li>
        <li><a href="/2026/0703/c593a274649/page.htm"><span>安徽工程大学2026-2027学年校历</span></a></li>
        <li><a href="/2025/0609/c593a250072/page.htm">安徽工程大学2025-2026学年校历</a></li>
        <li><a href="/2025/0609/c593a999999/page.htm">其他普通通知</a></li>
      </ul>
      ''';
      final links = CalendarApi.parseOfficialCalendarListHtml(
        html,
        baseUri: Uri.parse('https://jwc.example.test/593/list.htm'),
      );
      expect(links, hasLength(2));
      expect(links[0].title, '安徽工程大学2026-2027学年校历');
      expect(links[0].url, 'https://jwc.example.test/2026/0703/c593a274649/page.htm');
      expect(links[1].title, '安徽工程大学2025-2026学年校历');
    });
  });

  group('页面行为回归', () {
    testWidgets('校历页正常展示校历总览与 12 节作息表且无溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: appDarkTheme(),
          home: CalendarPage(
            controller: _StubCalendarController(),
            now: DateTime(2026, 12, 14, 10, 0),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2026-2027学年第一学期'), findsOneWidget);
      expect(find.text('第 16 周'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('作息表'));
      await tester.pumpAndSettle();
      expect(find.text('第 1 节'), findsOneWidget);
      expect(find.text('08:00-08:45'), findsOneWidget);
      expect(find.text('第 12 节'), findsOneWidget);
      expect(find.text('20:40-21:25'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('成绩页体测空态不会触发缺少 Material 祖先异常', (tester) async {
      final controller = ScoreController.forTesting(
        readCache: () async => ScoreReport(
          records: const [],
          fetchedAt: DateTime(2026, 12, 14),
        ),
        saveCache: (_) async {},
        fetch: () async => ScoreReport(
          records: const [],
          fetchedAt: DateTime(2026, 12, 14),
        ),
        bindingCheck: () async => true,
        fetchFitness: () async => const <FitnessScoreBatch>[],
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: appDarkTheme(),
          home: ScorePage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('全部成绩').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('体测成绩'));
      await tester.pumpAndSettle();

      expect(find.text('暂无体测成绩'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
