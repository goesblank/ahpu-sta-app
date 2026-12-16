/// 自有公网服务配置（零服务器默认策略）。
///
/// 自有服务后端配置（默认留空，不主动请求任何第三方社区后端）。
/// 若部署了自托管后端（例如 Cloudflare Workers / GitHub Pages），可在构建时通过
/// `--dart-define=AHPU_API_BASE=https://your-worker.example/api/v1` 注入。
library;

import 'package:flutter/foundation.dart' show visibleForTesting;

const String _envApiBase = String.fromEnvironment(
  'AHPU_API_BASE',
  defaultValue: '',
);

/// 仅供单元测试注入合成后端地址，生产环境始终为 null。
@visibleForTesting
String? debugApiBaseOverride;

/// 自有服务接口根路径；默认为空串（关闭社区后端请求）。
String get kApiBase => debugApiBaseOverride ?? _envApiBase;

/// 是否配置了自有公网服务。
bool get kHasOwnedApi => kApiBase.isNotEmpty;

/// GitHub Releases 仓库配置（用于零服务器直连检查更新，可按实际发布仓库覆写）。
const String kGithubReleaseOwner = String.fromEnvironment(
  'AHPU_GH_OWNER',
  defaultValue: 'goesblank',
);
const String kGithubReleaseRepo = String.fromEnvironment(
  'AHPU_GH_REPO',
  defaultValue: 'ahpu-sta-app',
);

/// 是否配置了 GitHub Releases 零服务器更新仓库。
bool get kHasGithubRelease =>
    kGithubReleaseOwner.isNotEmpty && kGithubReleaseRepo.isNotEmpty;

/// 贡献者名单接口。
String get kContributorsEndpoint =>
    kHasOwnedApi ? '$kApiBase/contributors' : '';

/// 公告接口。
String get kAnnouncementEndpoint =>
    kHasOwnedApi ? '$kApiBase/announcement' : '';

/// 零服务器 GitHub 静态公告地址（托管于仓库主分支 `announcements.json`，不携带任何个人凭据）。
String get kGithubAnnouncementEndpoint => kHasGithubRelease
    ? 'https://raw.githubusercontent.com/$kGithubReleaseOwner/$kGithubReleaseRepo/main/announcements.json'
    : '';

/// 课表 WakeUp 分享口令生成接口。
String get kTimetableWakeupEndpoint =>
    kHasOwnedApi ? '$kApiBase/timetable/wakeup-share' : '';

/// 课表 WakeUp 分享口令导入解析接口。
String get kTimetableWakeupImportEndpoint =>
    kHasOwnedApi ? '$kApiBase/timetable/wakeup-import' : '';

/// 应用更新接口。
String get kUpdateEndpoint => kHasOwnedApi ? '$kApiBase/updates' : '';

/// 开源气象预报接口（Open-Meteo，免 Key、免定位权限、不携带任何门户凭据或个人信息）。
const String kOpenMeteoForecastEndpoint =
    'https://api.open-meteo.com/v1/forecast';
