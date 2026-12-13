<div align="center">

<img src="assets/images/app_icon.png" alt="AHPU++ 图标" width="96" height="96" />

# AHPU++

**面向安徽工程大学（AHPU）学生的开源校园聚合服务 App**

无广告 · 离线优先 · 校内外无缝切换 · 凭据零上传

[![Flutter CI](https://github.com/goesblank/ahpu-sta-app/actions/workflows/ci.yml/badge.svg)](https://github.com/goesblank/ahpu-sta-app/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/goesblank/ahpu-sta-app?include_prereleases&label=Release)](https://github.com/goesblank/ahpu-sta-app/releases)
[![License: AGPL v3](https://img.shields.io/badge/License-AGPL_v3-blue.svg)](LICENSE)
[![Android](https://img.shields.io/badge/Android-8.0%2B%20(arm64)-3DDC84?logo=android&logoColor=white)](https://github.com/goesblank/ahpu-sta-app/releases)

[功能一览](#功能一览) · [下载与上手](#下载与上手) · [隐私与安全](#隐私与安全) · [常见问题](#常见问题) · [开发与构建](#开发与构建) · [路线图](docs/roadmap.md)

</div>

---

## 项目简介

日常在校内外切换网络查课表、看成绩、翻通知、找图书，常常要在多个网页与 WebVPN 之间反复跳转登录。**AHPU++** 将安徽工程大学高频校园场景整合为一款纯净原生的 Material 3 应用：

- **校内外自动切换**：自动判断校园网与蜂窝/校外网络——校内直连秒开，校外自动经纯 Dart 实现的 Enlink WebVPN 网关透明访问，无需另装 VPN 客户端。
- **离线优先 + 桌面小组件**：课表、成绩、学籍与公告全部本地缓存，断网可看；内置 Android Glance **4×6 / 4×2 / 2×2** 三种课表桌面小组件，支持多课表、单日/整天调课与课前提醒。
- **凭据只存本机，绝不上传**：不设第三方账号与社区服务器，统一身份认证账号密码与会话 Cookie 仅经系统 Keystore / Keychain 加密保存在本机，直接与学校官方系统交互。
- **完整原生体验**：支持深浅色主题跟随系统或手动切换、平板/折叠屏宽屏双栏、Android 预测性返回手势，以及公告 PDF / Word / Excel 附件本地预览。

---

## 功能一览

| 模块 | 主要功能 | 状态 |
|---|---|---|
| **课表与考试** | 教务 12 节次实时课表、多学期切换、多课表管理、手动加课、单日/整天调课、课前与次日提醒、考试时间地点与座位号 | ✅ 可用 |
| **桌面小组件** | 4×6 周课表（支持缩放）、4×2 今日课程、2×2 下节课三种 Android Glance 小组件 | ✅ 可用 |
| **成绩查询** | 全部学期课程成绩、平时/期末/总评/绩点明细与按学期统计汇总 | ✅ 可用 |
| **学籍与学业** | 个人学籍卡片、培养计划应修/实修学分进度、平均学分绩点（GPA）与通过率 | ✅ 可用 |
| **校内公告栏** | 教务处通知与学校新闻网聚合浏览、端侧关键词主题订阅、PDF / Office 附件本地预览 | ✅ 可用 |
| **图书馆检索** | 公开馆藏检索（关键词 / 书名 / 作者 / ISBN）、索书号与实时在架可借数 | ✅ 可用 |
| **第二课堂 & 学习通** | 统一认证单点直达安工程第二课堂；快捷进入学习通作业 | ✅ 可用 |
| **空教室 & 宿舍电费** | 融合门户教学楼空教室查询与宿舍电费原生卡片 | 🚧 规划中 |

---

## 下载与上手

1. 前往本仓库右侧 [**Releases 页面**](https://github.com/goesblank/ahpu-sta-app/releases) 下载最新正式版 `AHPU++-android-arm64.apk`（需 **Android 8.0 及以上、64 位 ARM 手机**）。
2. 安装后打开 App，进入 **「我的 → 统一门户」**：
   - **方式一（推荐）**：选择「学号密码绑定」，凭据仅在本地加密保存，之后校内外均可自动完成认证与同步；
   - **方式二**：若触发图形/滑块验证码或偏好扫码，可切换至「网页登录」完成一次验证。
3. 绑定完成后回到首页下拉刷新，即可同步个人课表、考试、成绩与学业信息；在手机桌面长按空白处可添加 AHPU++ 课表小组件。

> **开发版说明**：每次 CI 构建的测试包（Debug APK）带有 `.debug` 包名后缀，可与正式版同机共存，数据相互隔离。

---

## 隐私与安全

- **零第三方后端**：默认不请求任何外部社区服务器，无广告、无埋点统计、无崩溃上报 SDK。
- **系统级加密存储**：门户凭据与会话 Cookie 仅保存于系统安全存储（Android Keystore / iOS Keychain），出网仅连接学校官方域名。
- **脱敏诊断日志**：内置本地脱敏日志用于排查校内接口适配问题，自动遮蔽密码、Cookie、票据、学号与成绩，绝不自动上传；在「我的 → 关于」连点版本号 5 次即可查看、导出或一键清空。
- 详细条款见 [隐私政策（PRIVACY.md）](PRIVACY.md)。

---

## 常见问题

<details>
<summary><b>校外用流量能同步课表和成绩吗？</b></summary>

可以。App 默认处于「自动探测」模式，检测到当前不在校园网时会自动通过 Enlink WebVPN 网关访问教务与校内页面；你也可以在「统一门户」页面手动切换「仅校内直连 / 仅走 WebVPN」。
</details>

<details>
<summary><b>登录时提示需要验证码怎么办？</b></summary>

在统一门户绑定页切换到 **「网页登录」** 标签页完成一次滑块/图形验证或扫码登录即可，App 会复用该会话。
</details>

<details>
<summary><b>正式版和开发测试版（Debug）有什么区别？</b></summary>

正式版（Releases 发布）经过 R8 优化与正式证书签名，包名为 `cn.ahpu.campus_app`；CI 测试包带 `.debug` 后缀（`cn.ahpu.campus_app.debug`），适合提前体验新功能或抓包排查，两者可同时安装。
</details>

---

## 开发与构建

项目采用 **「主壳 + 注册表 + 小程序」** 三层模块化设计，小程序间严格单向依赖（仅依赖 `lib/core/` 与第三方包），由 CI 自动校验。

### 环境要求
- Flutter `3.47.4`（Stable）
- JDK `21`、Android SDK（`minSdk 26`）

### 常用命令

```bash
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug --target-platform android-arm64
```

### 技术文档

- [架构说明](docs/architecture.md) — 模块分层、路由、宽屏双栏、预测性返回与 Enlink WebVPN 传输层
- [统一门户登录](docs/portal-auth.md) — 金智 CAS 认证流程、Enlink 回调换票与并发会话复用
- [校园地址与配置](docs/configuration.md) — hex 编码配置管理与 Android 动态网络安全配置
- [校内协议核验记录](docs/ahpu-protocol-notes.md) — 已接实接口与后续二期联调清单
- [新增一个小程序](docs/mini-app-guide.md) — 小程序开发与注册规范
- [日志与诊断](docs/logging.md) — 结构化日志与脱敏策略

---

### 已知待完善项

本项目基于开源项目 [DuoHuo/nuist-sta-app](https://github.com/DuoHuo/nuist-sta-app) 进行适配与二次开发，遵循 [**GNU Affero General Public License v3.0 (AGPL-3.0)**](LICENSE) 协议开源发布，构建产物不包含闭源 Google Play Services / ML Kit 组件。感谢上游开源社区与所有参与测试反馈的同学。
