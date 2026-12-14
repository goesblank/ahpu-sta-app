<div align="center">

<img src="assets/images/app_icon.png" alt="AHPU++ 图标" width="96" height="96" />

# AHPU++

**面向安徽工程大学（AHPU）学生的开源校园聚合服务 App**

无广告 · 离线优先 · 校内外无缝切换 · 凭据零上传

[![Flutter CI](https://github.com/goesblank/ahpu-sta-app/actions/workflows/ci.yml/badge.svg)](https://github.com/goesblank/ahpu-sta-app/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/goesblank/ahpu-sta-app?include_prereleases&label=Release)](https://github.com/goesblank/ahpu-sta-app/releases)
[![License: AGPL v3](https://img.shields.io/badge/License-AGPL_v3-blue.svg)](LICENSE)
[![Android](https://img.shields.io/badge/Android-8.0%2B%20(arm64)-3DDC84?logo=android&logoColor=white)](https://github.com/goesblank/ahpu-sta-app/releases)

[核心特性](#核心特性) · [功能一览](#功能一览) · [v2.0.0 更新亮点](#v200-更新亮点) · [下载与上手](#下载与上手) · [隐私与安全](#隐私与安全) · [常见问题](#常见问题) · [开发与构建](#开发与构建) · [路线图](docs/roadmap.md)

</div>

---

## 核心特性

日常在校内外切换网络查课表、看成绩、查电费、约座位、翻通知，常常要在多个网页、微应用与 WebVPN 之间反复跳转登录。**AHPU++** 将安徽工程大学高频校园场景整合为一款纯净原生的 Material 3 应用：

- **校内外自动切换，零额外 VPN 客户端**：自动探测校园网与蜂窝/校外网络——校内直连秒开，校外经纯 Dart 实现的 Enlink WebVPN 网关（`:10443`）自动换票与透明代理，无需安装独立 VPN 客户端。
- **一次绑定，全站免密直达**：统一身份认证凭据仅通过系统 Keystore / Keychain 加密存于本机；绑定后可自动同步教务课表、考试安排、成绩与学业，并免密进入移动教务、图书馆座位预约与第二课堂。
- **离线优先 + 12 节桌面小组件**：课表、成绩、学籍、校历与公告全部本地缓存，断网可看；内置 Android Glance **4×6 / 4×2 / 2×2** 三种课表桌面小组件，原生对齐安工程 12 节作息，支持多课表、单日/整天调课、WakeUp 导入与课前提醒。
- **纯净原生体验**：支持深浅色主题跟随系统或手动切换、4 款安工程专属桌面图标自由更换、平板/折叠屏宽屏双栏、Android 预测性返回手势，以及公告 PDF / Word / Excel 附件本地预览。

---

## 功能一览

| 模块 | 主要功能 | 状态 |
|---|---|---|
| **课表与考试** | 安工程 12 节次实时课表、多学期切换、多课表管理、手动加课、单日/整天调课、WakeUp 口令/文件导入、课前与次日提醒、考试安排与考试状态展示 | ✅ 已上线 |
| **桌面小组件** | 4×6 周课表（12 节适配、支持缩放）、4×2 今日课程、2×2 下节课三种 Android Glance 小组件 | ✅ 已上线 |
| **移动教务** | 独立模块，经微校园服务大厅统一门户免密直达，支持校内外查询空教室与移动教务服务 | ✅ 已上线 |
| **座位预约** | 独立模块，与馆藏查询拆分，统一门户免密直达图书馆座位预约系统 | ✅ 已上线 |
| **宿舍电费** | 首页电费余额卡片、一卡通电控一键授权、历史用电折线图与会话过期自动恢复 | ✅ 已上线 |
| **校历与作息** | 安工程学年校历、教学周次与 12 节作息时间表，自动联动学籍与默认课表 | ✅ 已上线 |
| **成绩查询** | 全部学期课程成绩、平时/期末/总评/绩点明细与按学期统计汇总 | ✅ 已上线 |
| **学籍与学业** | 个人学籍卡片、培养计划应修/实修学分进度、平均学分绩点（GPA）与通过率 | ✅ 已上线 |
| **校内公告栏** | 教务处通知与学校新闻网聚合浏览、端侧关键词主题订阅、PDF / Office 附件本地预览 | ✅ 已上线 |
| **图书馆检索** | 超星/图星 OPAC 公开馆藏检索（关键词 / 书名 / 作者 / ISBN）、馆藏详情、在架可借数与读者个人中心 | ✅ 已上线 |
| **第二课堂 & 学习通** | 统一认证单点直达安工程第二课堂；快捷进入学习通作业 | ✅ 已上线 |
| **个性图标** | 全新安工程主题默认图标，内置 4 款安工程专属桌面图标可在设置中随时切换 | ✅ 已上线 |
| **原生空教室 & 校园地图** | 移动教务纯原生空教室查询界面、双校区离线地图与更多桌面小组件 | 🚧 规划中 |

---

## v2.0.0 更新亮点

- **全新模块上线**：新增独立的 **「校历」**、**「宿舍电费」**、**「移动教务」** 与 **「座位预约」** 模块；全面接入图书馆超星 OPAC 馆藏详情与读者个人中心。
- **12 节校历作息深度联动**：默认课表、校历与 Android 桌面周课表小组件统一对齐安工程 12 节次作息；支持 WakeUp 课表口令直连解析与离线文件导入，考试安排补充状态显示。
- **校外登录与 WebVPN 稳定性大幅提升**：重构 Enlink WebVPN 官方 SSO 冷启动换票与网关 Cookie 路径处理，修复校外微校园 `wxy` 跳转死循环与网页登录确认学号弹窗崩溃，支持网页登录后自动读取学号。
- **专属视觉升级**：更换全新安工程主题应用图标，并新增 4 款安工程内置桌面图标供自由切换。

---

## 下载与上手

1. 前往本仓库右侧 [**Releases 页面**](https://github.com/goesblank/ahpu-sta-app/releases) 下载最新正式版 `AHPU++-v2.0.0-android-arm64.apk`（需 **Android 8.0 及以上、64 位 ARM 设备**）。
2. 安装后打开 App，进入 **「我的 → 统一门户」**：
   - **方式一（推荐）**：选择 **「学号密码绑定」**，凭据仅在本地加密保存，之后校内外均可自动完成认证与同步；
   - **方式二**：若触发图形/滑块验证码或偏好网页认证，可切换至 **「网页登录/补签」** 完成一次验证，系统将自动读取学号并复用会话。
3. 绑定完成后回到首页下拉刷新，即可同步个人课表、考试、成绩与学业信息；长按手机桌面空白处即可添加 AHPU++ 课表小组件。

> **开发版说明**：CI 构建的测试包（Debug APK）带有 `.debug` 包名后缀，可与正式版同机共存，本地数据相互隔离。

---

## 隐私与安全

- **零第三方后端**：不设云端账号与社区服务器，无广告、无埋点统计、无崩溃上报 SDK。
- **系统级加密存储**：门户凭据与会话 Cookie 仅保存于系统安全存储（Android Keystore / iOS Keychain），网络请求仅与学校官方系统交互。
- **本地脱敏诊断日志**：内置全链路本地脱敏日志用于排查校内接口适配问题，自动遮蔽密码、Cookie、票据、学号与成绩，绝不自动上传；在 **「我的 → 关于」** 连点版本号 5 次即可查看、导出或一键清空。
- 详细条款见 [隐私政策（PRIVACY.md）](PRIVACY.md)。

---

## 常见问题

<details>
<summary><b>校外用流量能同步课表、查电费和约座位吗？</b></summary>

可以。App 默认处于「自动选路」模式，检测到当前不在校园网时会自动通过 Enlink WebVPN 网关完成换票与代理访问；你也可以在「统一门户」页面手动切换「校内直连 / WebVPN」。
</details>

<details>
<summary><b>登录时提示触发安全验证码怎么办？</b></summary>

在统一门户绑定页切换到 **「网页登录/补签」** 标签页完成一次滑块/图形验证即可，App 会自动同步会话并读取学号。
</details>

<details>
<summary><b>「移动教务」或「座位预约」首次打开找不到入口怎么办？</b></summary>

若学校微校园后台调整了服务名称导致自动匹配未命中，页面会自动弹出原生分组服务列表，你只需点选一次目标入口，App 就会记住该选择并在之后直接免密进入；也可随时点击顶栏网格图标重新切换。
</details>

<details>
<summary><b>正式版和开发测试版（Debug）有什么区别？</b></summary>

正式版（Releases 发布）经过 R8 混淆优化与正式证书签名，包名为 `cn.ahpu.campus_app`；CI 测试包带 `.debug` 后缀（`cn.ahpu.campus_app.debug`），适合提前体验新功能或抓取日志排查，两者可在同一台手机并存。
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
- [校内协议核验记录](docs/ahpu-protocol-notes.md) — 已接实接口与后续联调清单
- [新增一个小程序](docs/mini-app-guide.md) — 小程序开发与注册规范
- [日志与诊断](docs/logging.md) — 结构化日志与脱敏策略

---

## 致谢与开源协议

本项目基于开源项目 [DuoHuo/nuist-sta-app](https://github.com/DuoHuo/nuist-sta-app) 进行适配与二次开发，遵循 [**GNU Affero General Public License v3.0 (AGPL-3.0)**](LICENSE) 协议开源发布，构建产物不包含闭源 Google Play Services / ML Kit 组件。感谢上游开源社区与所有参与实机测试与日志反馈的同学。
