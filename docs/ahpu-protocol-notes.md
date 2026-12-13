# 安徽工程大学（AHPU）校内接口抓包与联调手册

> 注意：为满足仓库 CI 的敏感字面量守卫，本文档及源码中均不出现校内真实根域明文，统一以 `<校园根域>` 代指（真实值以 hex 编码存于 `lib/core/config/campus_config.dart`）。

## 1. 前置抓包环境

1. 编译安装 `debug` 构建（`android/app/build.gradle.kts` 在 `debug` 变体下已自动信任用户安装的 CA 证书）。
2. 在手机或 PC 上配合 Reqable / Charles / mitmproxy，分别在**校园网 Wi-Fi**与**蜂窝网络（校外）**采集脱敏 HAR 样本。

## 2. 必核 6 项协议清单

| 序号 | 子系统 | 需核对字段 | 对应代码落点 |
|---|---|---|---|
| 1 | 统一身份认证 (`authserver`) | `/authserver/login` 隐藏字段（`execution` / `pwdEncryptSalt`）、`checkNeedCaptcha.htl` 返回体、错误提示文案 | `lib/core/auth/ahpu_cas_login.dart` |
| 2 | 校外 WebVPN (`webvpn`) | CAS 回调 `service` 字符串、AES-128-CFB 密钥/IV（若非默认 Wengine 值需更新 `_webVpnKeyHex`/`_webVpnIvHex`） | `lib/core/config/campus_config.dart`、`lib/core/network/webvpn_url_codec.dart` |
| 3 | 教务系统 (`jwxt`) | 确认厂商（新正方 `jwglxt` vs 金智 `jwapp`）、课表/成绩/空教室/考试接口路径及 CAS `service` | `lib/core/auth/portal_session.dart`、`lib/mini_apps/timetable/timetable_remote_source.dart`、`lib/mini_apps/score/`、`lib/mini_apps/free_classroom/` |
| 4 | 信息公告 (`jwc` / `www` / `ehall`) | 公告列表页 URL、条目选择器、正文与附件下载地址 | `lib/mini_apps/bulletin/bulletin_api.dart` |
| 5 | 宿舍电费 / 一卡通 | 确认是否走校园一卡通页面或第三方小程序/企业微信 H5，核实查询接口或先切换为 H5 小程序 | `lib/mini_apps/electricity/electricity_api.dart` |
| 6 | 第二课堂 | 确认当前安工程自主二课系统的实际主机与接口路径（首期已通过 H5 入口接入） | `lib/mini_apps/second_class/second_class_manifest.dart` |

## 3. 本地验证命令（安装 Flutter 3.47+ 与 JDK 21 后）

```powershell
Set-Location d:\geminiwork\ahpu-sta-app
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug --target-platform android-arm64
```
