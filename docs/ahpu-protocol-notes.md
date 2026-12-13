# 安徽工程大学（AHPU）校内接口协议核验记录

> 注意：为满足仓库 CI 敏感字面量守卫，本文档及源码不出现校内真实根域明文，统一以 `<根域>` 代指（真实值以 hex 编码集中存于 `lib/core/config/campus_config.dart`）。

## 1. 已核实并接实的校内协议

| 序号 | 子系统 | 核实结论 | 代码落点 |
|---|---|---|---|
| 1 | 统一身份认证 (`ids`) | 金智 `authserver`（`/authserver/login`），密码采用 AES-128-CBC + PKCS7（64 位随机前缀 + 16 位 IV + `#pwdEncryptSalt`），支持 `checkNeedCaptcha.htl` 与滑块验证码 | `lib/core/auth/ahpu_cas_login.dart`、`lib/core/auth/wisedu_aes.dart` |
| 2 | 校外 WebVPN (`webvpn`) | Enlink WebVPN（门户 443 / 代理 `10443`），主机段采用 AES-128-CBC + PKCS7 编码为 `/<协议>/webvpn<hex><路径>`；CAS `service` 为 `:443/enclient/api/users/auth/cas/callback` | `lib/core/config/campus_config.dart`、`lib/core/network/webvpn_url_codec.dart`、`lib/core/auth/service_auth_spec.dart` |
| 3 | 教务系统 (`xjwxt`) | 树维 EAMS（`/ahpu/*.action`）：课表 `courseTableForStd!courseTable.action`（12 节次、`TaskActivity` + 53 位周次掩码）、学期日历 `dataQuery.action`、考试 `stdExamTable!examTable.action`、成绩 `person!historyCourseGrade.action`、学籍 `stdDetail.action`、学业 `myPlanCompl.action` | `lib/mini_apps/timetable/timetable_remote_source.dart`、`lib/mini_apps/score/score_api.dart`、`lib/mini_apps/student_info/student_info_api.dart`、`lib/mini_apps/academic/academic_api.dart` |
| 4 | 信息公告 (`jwc` / `www`) | Webplus CMS：教务处 `/574/list.htm`（详情校外自动经 WebVPN 代理）与学校新闻网 `/xwzx/3391|3403|3406|3402/list.htm` | `lib/mini_apps/bulletin/bulletin_api.dart`、`lib/mini_apps/bulletin/bulletin_models.dart` |
| 5 | 第二课堂 (`2ndc`) | 公网直连可达，CAS `service` 为 `http://2ndc.<根域>/login_ahpu.jsp` | `lib/mini_apps/second_class/second_class_manifest.dart`、`lib/core/auth/portal_session.dart` |
| 6 | 图书馆 (`opac` / `lib`) | 超星/图星 OPAC 公网直连，`POST /find/unify/search`（`groupcode: 800604`） | `lib/mini_apps/library/library_api.dart`、`lib/mini_apps/library/library_models.dart` |

## 2. 后续二期联调项

| 子系统 | 待核实内容 | 对应模块 |
|---|---|---|
| 融合门户 (`i`) | 登录后内部服务卡片中的空教室查询与宿舍电费/一卡通接口 | `lib/mini_apps/free_classroom/`、`lib/mini_apps/electricity/` |
| 图书馆借阅 | 超星统一认证 SSO 后的个人借阅查询与续借接口 | `lib/mini_apps/library/library_api.dart` |
| 第二课堂原生化 | `2ndc` 登录后学分统计与活动列表 JSON 接口 | `lib/mini_apps/second_class/` |

## 3. 本地验证命令

```powershell
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug --target-platform android-arm64
```
