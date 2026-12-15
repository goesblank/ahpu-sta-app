import '../core/app_registry.dart';
import 'academic/academic_manifest.dart';
import 'bulletin/bulletin_manifest.dart';
import 'calendar/calendar_manifest.dart';
import 'campus_map/campus_map_manifest.dart';
import 'campus_net/campus_net_manifest.dart';
import 'chaoxing_work/chaoxing_work_manifest.dart';
import 'electricity/electricity_manifest.dart';
import 'library/library_manifest.dart';
import 'library_seat/library_seat_manifest.dart';
import 'mobile_jwxt/mobile_jwxt_manifest.dart';
import 'score/score_manifest.dart';
import 'second_class/second_class_manifest.dart';
import 'student_info/student_info_manifest.dart';
import 'timetable/timetable_exams_manifest.dart';
import 'timetable/timetable_manifest.dart';

/// 安徽工程大学（AHPU++）小程序注册表。
///
/// 聚焦高频刚需场景：课表与考试、成绩查询、学籍与学业、校历与作息、
/// 移动教务、校内公告栏、宿舍电费、第二课堂、图书馆、座位预约与学习通作业；
/// 原生空教室模块代码已保留，待接入移动教务原生接口后重新上架首页。
final appRegistry = AppRegistry([
  bulletinManifest,
  electricityManifest,
  mobileJwxtManifest,
  timetableManifest,
  examScheduleManifest,
  calendarManifest,
  campusMapManifest,
  campusNetManifest,
  studentInfoManifest,
  academicManifest,
  scoreManifest,
  secondClassManifest,
  libraryManifest,
  librarySeatManifest,
  chaoxingWorkManifest,
]);
