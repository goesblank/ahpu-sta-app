import 'package:ahpu_campus_app/mini_apps/timetable/timetable_remote_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AhpuJwxtTimetableSource', () {
    test('converts termCode to Zhengfang xnm and xqm parameters', () {
      expect(
        AhpuJwxtTimetableSource.toZhengfangTermParams('2025-2026-1'),
        ('2025', '3'),
      );
      expect(
        AhpuJwxtTimetableSource.toZhengfangTermParams('2025-2026-2'),
        ('2025', '12'),
      );
      expect(
        AhpuJwxtTimetableSource.toZhengfangTermParams('2025-2026-3'),
        ('2025', '16'),
      );
    });

    test('parses odd/even/multi-range week expressions into bitstrings', () {
      final odd = AhpuJwxtTimetableSource.parseZhengfangWeeksBitstring(
        '1-5周(单)',
        maxWeeks: 8,
      );
      expect(odd, '10101000');

      final multi = AhpuJwxtTimetableSource.parseZhengfangWeeksBitstring(
        '2-4周(双),7周',
        maxWeeks: 8,
      );
      expect(multi, '01010010');
    });

    test('parses Zhengfang kbList JSON into TimetableSnapshot', () {
      final snapshot = AhpuJwxtTimetableSource.parseZhengfangKbJson(
        {
          'kbList': [
            {
              'kcmc': '单片机原理及应用',
              'kch_id': 'EE301',
              'jxb_id': '2025-EE301-01',
              'xf': '3.5',
              'xqj': '2',
              'jcs': '3-4',
              'zcd': '1-16周',
              'xm': '张老师',
              'cdmc': '5教204',
            },
            {
              'kcmc': '单片机原理及应用',
              'kch_id': 'EE301',
              'jxb_id': '2025-EE301-01',
              'xf': '3.5',
              'xqj': '4',
              'jcs': '5-6',
              'zcd': '2-8周(双)',
              'xm': '张老师',
              'cdmc': '电气实验楼302',
            },
          ],
        },
        termCode: '2025-2026-2',
        maxWeeks: 16,
      );

      expect(snapshot.courses, hasLength(1));
      final course = snapshot.courses.first;
      expect(course.name, '单片机原理及应用');
      expect(course.credit, 3.5);
      expect(course.slots, hasLength(2));
      expect(course.slots[0].day, 2);
      expect(course.slots[0].startNode, 3);
      expect(course.slots[0].endNode, 4);
      expect(course.slots[0].isLab, isFalse);
      expect(course.slots[1].day, 4);
      expect(course.slots[1].isLab, isTrue);
      expect(course.slots[1].weeks, '0101010100000000');
    });
  });
}
