import '../core/app_registry.dart';
import 'academic/academic_manifest.dart';
import 'bulletin/bulletin_manifest.dart';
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
/// 首期 MVP 聚焦通用高频刚需：课表/考试/小组件、成绩与学业、空教室、
/// 校内公告栏、宿舍电费、安工程第二课堂、图书馆与学习通作业。
/// 已从注册表下线原南信大专属模块（双创/劳动/阳光跑/体测/PU/原校地图），
/// 二期可按需接入安工程双校区离线地图与原生第二课堂卡片。
final appRegistry = AppRegistry([
  bulletinManifest,
  electricityManifest,
  freeClassroomManifest,
  timetableManifest,
  examScheduleManifest,
  studentInfoManifest,
  academicManifest,
  scoreManifest,
  secondClassManifest,
  libraryManifest,
  chaoxingWorkManifest,
]);
