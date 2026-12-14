import '../core/app_registry.dart';
import 'academic/academic_manifest.dart';
import 'bulletin/bulletin_manifest.dart';
import 'calendar/calendar_manifest.dart';
import 'chaoxing_work/chaoxing_work_manifest.dart';
import 'electricity/electricity_manifest.dart';
import 'free_classroom/free_classroom_manifest.dart';
import 'library/library_manifest.dart';
import 'score/score_manifest.dart';
import 'second_class/second_class_manifest.dart';
import 'student_info/student_info_manifest.dart';
import 'timetable/timetable_exams_manifest.dart';
import 'timetable/timetable_manifest.dart';

/// 安徽工程大学（AHPU++）小程序注册表。
///
/// 聚焦高频刚需场景：课表与考试、成绩查询、学籍与学业、校历与作息、
/// 空教室、校内公告栏、宿舍电费、第二课堂、图书馆与学习通作业；
/// 后续可按需接入双校区离线地图与更多校内服务。
final appRegistry = AppRegistry([
  bulletinManifest,
  electricityManifest,
  freeClassroomManifest,
  timetableManifest,
  examScheduleManifest,
  calendarManifest,
  studentInfoManifest,
  academicManifest,
  scoreManifest,
  secondClassManifest,
  libraryManifest,
  chaoxingWorkManifest,
]);
