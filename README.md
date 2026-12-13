# AHPU++

面向安徽工程大学（AHPU）学生的非官方开源校园服务 App，基于 [DuoHuo/nuist-sta-app](https://github.com/DuoHuo/nuist-sta-app) 按 AGPL-3.0 协议复刻并重构适配。

## 核心改造亮点

- **去 Rust Enlink VPN，原生校内直连 / WebVPN 双模传输**：内置纯 Dart `WebVpnUrlCodec`（AES-128-CFB）与 `CampusNetDetector`，校内直连、校外自动切换 WebVPN，同时兼容 Dio 请求与 WebView H5 页面。
- **安工程金智 CAS 三模认证**：支持学号密码本地安全存储（AES-128-CBC 加密提交、仅存 Android Keystore / iOS Keychain、绝不上传）、遇验证码自动切换网页补签，以及纯 WebView 会话模式。
- **高复用校园聚合体验**：完整保留三层小程序架构、多课表/调课/提醒、Android Glance 4×6 / 4×2 / 2×2 桌面小组件、公告 PDF/Office 附件本地预览、宽屏双栏与预测性返回。
- **零原校泄露与零服务器默认策略**：彻底剥离原南信大社团域名，默认不向外部社区后端发请求；所有校内主机均以 hex 编码集中管理于 `lib/core/config/campus_config.dart`。

## 校内接口联调

请查阅 [安工程协议抓包与联调手册](docs/ahpu-protocol-notes.md)，按清单在校园网/WebVPN 下核对各子系统接口路径与返回字段。

## 开源许可与致谢

> [!IMPORTANT]
> 本项目延续上游协议，采用 [AGPL-3.0](LICENSE) 开源发布。
> 衷心感谢 **多火工作室（DuoHuo Studio）** 及 [DuoHuo/nuist-sta-app](https://github.com/DuoHuo/nuist-sta-app) 全部贡献者的优秀架构与工程实践。
