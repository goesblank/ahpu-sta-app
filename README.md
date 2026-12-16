<div align="center">

<img src="assets/images/app_icon.png" alt="AHPU++ 图标" width="96" height="96" />

# AHPU++

**面向安徽工程大学（AHPU）学生的开源校园聚合服务 App**

无广告 · 零第三方服务器 · 校内外无缝切换 · 离线优先 · 凭据零上传

[![Flutter CI](https://github.com/goesblank/ahpu-sta-app/actions/workflows/ci.yml/badge.svg)](https://github.com/goesblank/ahpu-sta-app/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/goesblank/ahpu-sta-app?include_prereleases&label=Release)](https://github.com/goesblank/ahpu-sta-app/releases)
[![License: AGPL v3](https://img.shields.io/badge/License-AGPL_v3-blue.svg)](LICENSE)
[![Android](https://img.shields.io/badge/Android-8.0%2B%20(arm64)-3DDC84?logo=android&logoColor=white)](https://github.com/goesblank/ahpu-sta-app/releases)

[界面预览](#界面预览) · [核心特性](#核心特性) · [功能一览](#功能一览) · [v2.2.0 更新亮点](#v220-更新亮点) · [下载与上手](#下载与上手) · [隐私与安全](#隐私与安全) · [常见问题](#常见问题) · [开发与构建](#开发与构建) · [路线图](docs/roadmap.md)

</div>

---

## 界面预览

<table>
  <tr>
    <td align="center" width="25%">
      <img src="docs/screenshots/home.jpg" alt="首页聚合" width="100%" /><br />
      <b>首页聚合</b><br />
      <sub>公告、宿舍电费、今日课表与天气微胶囊一屏直达</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/timetable.jpg" alt="周课表与考试高亮" width="100%" /><br />
      <b>周课表与考试高亮</b><br />
      <sub>12 节次精准作息、彩色课块与考试红卡标注</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/widgets.jpg" alt="全规格桌面小组件" width="100%" /><br />
      <b>全规格桌面小组件</b><br />
      <sub>4×6 / 4×4 / 4×2 / 2×2 实时预览，支持双栏与天气角标</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/weather.jpg" alt="双校区校园天气" width="100%" /><br />
      <b>双校区校园天气</b><br />
      <sub>校本部 / 国际工程师学院预报，固定坐标零定位采集</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="25%">
      <img src="docs/screenshots/second_class.jpg" alt="第二课堂与毕业预警" width="100%" /><br />
      <b>第二课堂 & 毕业预警</b><br />
      <sub>五育学分、成绩单、审批中心与缺口一键找活动</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/second_class_detail.jpg" alt="二课活动详情" width="100%" /><br />
      <b>二课活动详情</b><br />
      <sub>多重学时认定、完整信息、一键报名与单条同步课表</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/study_overview.jpg" alt="学习与学业概览" width="100%" /><br />
      <b>学习与学业概览</b><br />
      <sub>总绩点 / 分学期绩点切换、均分、通过率与学分进度</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/calendar.jpg" alt="学年校历" width="100%" /><br />
      <b>学年校历与作息</b><br />
      <sub>教学周进度条、重要日程卡片与节假日高亮周历</sub>
    </td>
  </tr>
</table>

<details>
<summary><b>展开查看更多界面截图（分学期绩点 · 考试安排 · 成绩查询）</b></summary>
<br />
<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/screenshots/study_term.jpg" alt="分学期绩点切换" width="100%" /><br />
      <b>分学期绩点切换</b><br />
      <sub>按学期查看绩点、加权/算术均分与通过情况</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/exams.jpg" alt="考试安排" width="100%" /><br />
      <b>考试安排明细</b><br />
      <sub>统一归类待考、已结束与待定考试，同步映射至课表</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/grades.jpg" alt="成绩查询" width="100%" /><br />
      <b>课程成绩查询</b><br />
      <sub>按学期统计平均分、学分与平时/期末/绩点明细</sub>
    </td>
  </tr>
</table>
</details>

> 以上均为深色模式实机截图（App 支持浅色 / 深色 / 跟随系统）；页面中的宿舍楼栋房号、专业班级、个人绩点与成绩、考试座位号及教师姓名均已做不可逆脱敏处理。

---

## 核心特性

日常在校内外切换网络查课表、看成绩、查电费、刷二课、约座位、翻通知，常常要在多个网页、微应用与 WebVPN 之间反复跳转登录。**AHPU++** 将安徽工程大学高频校园场景整合为一款纯净原生的 Material 3 应用：

- **校内外自动切换，零额外 VPN 客户端**：自动探测校园网与蜂窝/校外网络——校内直连秒开，校外经纯 Dart 实现的 Enlink WebVPN 网关（`:10443`）自动换票与透明代理，无需安装独立 VPN 客户端。
- **一次绑定，全站免密直达**：统一身份认证凭据仅通过系统 Keystore / Keychain 加密存于本机；绑定后可自动同步教务课表、考试安排、成绩与学业，并免密进入第二课堂、移动教务与图书馆座位预约。
- **第二课堂纯原生全链路**：从五育学分总览、学期/毕业预警、活动广场筛选报名、多重学时认定表、报名/签到/成绩公示与课程评价，到原生审批中心、二课成绩单 PDF 导出与系统通知详情，告别繁琐网页卡顿。
- **全规格桌面小组件 + 双校区克制天气联动**：内置 Android Glance **4×6 / 4×4 / 4×2 / 2×2** 四种课表桌面小组件（4×4 与 4×2 均支持今明双栏并排），原生对齐安工程 12 节作息；接入 Open-Meteo 双校区固定坐标天气服务，以微胶囊与轻量角标克制联动课表、活动与桌面小组件，可在设置中一键关闭。
- **离线优先，纯净原生体验**：课表、成绩、学籍、校历、二课与公告均支持本地缓存断网可看；内置 8 款安工程专属桌面图标原地替换、双校区离线手绘/矢量地图、宽屏双栏、Android 预测性返回手势与 PDF / Office 附件本地预览。

---

## 功能一览

| 模块 | 主要功能 | 状态 |
|---|---|---|
| **课表与考试** | 安工程 12 节次实时课表、多学期切换、多课表管理、手动加课、单日/整天调课、WakeUp 口令/文件导入、课前与次日提醒、考试安排与课表红色考试块联动 | ✅ 已上线 |
| **桌面小组件** | 4×6 周课表（12 节适配、支持缩放）、4×4 今明双栏课表、4×2 今明双栏/单栏切换、2×2 下节课四种 Android Glance 小组件，支持实时预览与轻量化天气角标联动 | ✅ 已上线 |
| **第二课堂（原生）** | 五育学分总览、学期与毕业预警（支持自定义标准与缺口找活动）、活动广场/可报名/单场筛选、多重学时认定表、原生报名/取消、单条同步课表（长跨度不占正课格）、报名/签到/成绩公示、原生 10 星评价、审批中心、二课成绩单 PDF 导出与系统通知详情 | ✅ 已上线 |
| **双校区校园天气** | 校本部 / 国际工程师学院双校区天气（未来 12 小时与近期预报），仅使用双校区固定坐标不采集定位，克制联动首页课表、活动详情、提醒与桌面小组件，支持设置页一键关闭 | ✅ 已上线 |
| **学籍与学业概览** | 个人学籍卡片、培养计划学分进度、总绩点与各学期绩点一键切换、加权/算术平均分、课程通过率、已计绩点学分与待修学分 | ✅ 已上线 |
| **成绩查询** | 全部学期课程成绩、平时/期末/总评/绩点明细与按学期统计汇总 | ✅ 已上线 |
| **宿舍电费** | 首页电费余额卡片（元）、一卡通电控一键授权、近 7 天 / 30 天自然日聚合历史电量折线图与会话过期自动恢复 | ✅ 已上线 |
| **校历与作息** | 安工程学年校历、教学周进度条、重要日程与节假日标注、12 节作息时间表，自动联动学籍与默认课表 | ✅ 已上线 |
| **校园地图** | 校本部 + 国际工程师学院双校区离线地图，支持原图高清手绘导览与精细矢量双模切换、建筑精准热区标定、地点检索、定位与步行路线规划 | ✅ 已上线 |
| **移动教务 & 座位预约** | 独立模块拆分，经微校园服务大厅统一门户免密直达移动教务与图书馆座位预约系统，内置原生服务目录兜底 | ✅ 已上线 |
| **校内公告栏 & 图书馆** | 教务处通知、学校新闻网与零服务器静态公告聚合浏览、端侧关键词订阅与附件本地预览；超星/图星 OPAC 公开馆藏检索与在架可借查询 | ✅ 已上线 |
| **个性图标 & 通行密钥** | 8 款安工程主题内置图标直接原地替换桌面图标、账密/Cookie 跨设备通行密钥迁移、基于 GitHub Releases 的零服务器应用内更新 | ✅ 已上线 |
| **原生空教室 & 更多小组件** | 移动教务纯原生空教室查询界面、图书馆借阅/预约原生化、考试倒计时 / 电费余额桌面小组件 | 🚧 规划中 |

---

## v2.2.0 更新亮点

- **第二课堂（2ndc）纯原生重构与全功能覆盖**：
  - **学分与预警**：新增原生「学分总览 / 活动广场 / 我的活动」三栏界面与学习页五育进度卡片；上线「学期与毕业预警」体系（默认对齐安工程《2023 实施办法》：总计 160、基础 80、五育 40/40/25/25/30、大一 64 / 大二 48 / 大三 32），支持分组卡片式自定义预警标准与缺口模块一键筛查可报名活动。
  - **活动详情与原生互动**：补全官方榜单、分类、可报名与单场定时筛选；详情页支持多重学时认定表（认定等次 / 基础学时 / 发展学时）、原生报名/取消、单条活动加入课表（长跨度活动仅以表头圆点呈现，不占正课格）、报名/签到记录、成绩公示、10 星课程评价提交，并修复活动详情网页版参数与登录落地时序。
  - **审批中心、成绩单与系统通知**：新增原生审批中心（待审/已审处理）、完整/自选二课成绩单 PDF 导出分享，以及系统通知正文详情与分页列表。
- **桌面小组件升级（4×4 新增 + 4×2 双栏并排）**：
  - 新增 **4×4「今明课表」** Android Glance 桌面小组件，优化双栏间距与单列展示密度；
  - **4×2 桌面小组件**支持「今明双栏并排 / 单栏今日」切换（默认今明双栏），紧凑利用桌面空间。
- **双校区校园天气与克制联动**：
  - 新增校本部 / 国际工程师学院校园天气服务（支持在设置中一键关闭），在首页课表、活动详情、次日提醒及全规格桌面小组件中提供轻量化天气角标与恶劣天气提示。
- **体验与稳定性优化**：
  - 宿舍电费展示单位统一修正为余额「元」；通行密钥支持账密模式传输并统一为 `AHPU++` 命名与前缀；放宽 WebVPN 冷启动重定向上限并自动重试教务防抖限流。

---

## 下载与上手

1. 前往本仓库右侧 [**Releases 页面**](https://github.com/goesblank/ahpu-sta-app/releases) 下载最新正式版 `AHPU++-v2.2.0-android-arm64.apk`（需 **Android 8.0 及以上、64 位 ARM 设备**）。
2. 安装后打开 App，进入 **「我的 → 统一门户」**：
   - **方式一（推荐）**：选择 **「学号密码绑定」**，凭据仅在本地加密保存，之后校内外均可自动完成认证与同步；
   - **方式二**：若触发图形/滑块验证码或偏好网页认证，可切换至 **「网页登录/补签」** 完成一次验证，系统将自动读取学号并复用会话。
3. 绑定完成后回到首页下拉刷新，即可同步个人课表、考试、成绩、学业与第二课堂信息；长按手机桌面空白处或在 **「课表 → 设置 → 桌面小组件」** 中添加 AHPU++ 课表小组件。

> **开发版说明**：CI 构建的测试包（Debug APK）带有 `.debug` 包名后缀，可与正式版同机共存，本地数据相互隔离。

---

## 隐私与安全

- **零第三方后端**：不设云端账号与社区服务器，无广告、无埋点统计、无崩溃上报 SDK。
- **系统级加密存储**：门户凭据与会话 Cookie 仅保存于系统安全存储（Android Keystore / iOS Keychain），认证与业务请求仅与学校官方系统交互。
- **天气零定位采集**：双校区天气服务（Open-Meteo）仅使用校本部与国际工程师学院两组固定坐标查询公开气象数据，不读取 GPS、不携带任何校内 Cookie 或个人数据，且支持一键关闭。
- **本地脱敏诊断日志**：内置全链路本地脱敏日志用于排查校内接口适配问题，自动遮蔽密码、Cookie、票据、学号与成绩，绝不自动上传；在 **「我的 → 关于」** 连点版本号 5 次即可查看、导出或一键清空。
- 详细条款见 [隐私政策（PRIVACY.md）](PRIVACY.md)。

---

## 常见问题

<details>
<summary><b>校外用流量能同步课表、查电费、刷二课和约座位吗？</b></summary>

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
