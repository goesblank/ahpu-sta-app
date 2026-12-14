# 统一门户登录

学校各业务系统（教务、融合门户、第二课堂、WebVPN、图书馆等）挂在统一身份认证平台（金智 `authserver`，主机前缀 `ids`）下。`lib/core/auth/` 负责在纯网络层完成认证、维护会话 Cookie 并共享给各小程序。

## 模块分层

| 组件 | 文件 | 职责 |
|---|---|---|
| `PortalSession` | `portal_session.dart` | 全局单例门面，对外提供 `request()`、`clientFor()`、`ensureLoggedIn()`、`executor`、`verifyCredential()` |
| `SessionExecutor` | `session_executor.dart` | 会话调度核心，单飞刷新（并发只登一次）、修订号去重、多域主机锁与非幂等写请求保护 |
| `ServiceAuthSpec` | `service_auth_spec.dart` | 声明式业务鉴权契约（`AhpuWebVpnSpec`、`AhpuEhallSpec`、`AhpuJwxtSpec`、`AhpuSecondClassSpec`、`AhpuWxsmartSpec` 等） |
| `AhpuCasLogin` / `WiseduAes` | `ahpu_cas_login.dart`、`wisedu_aes.dart` | 金智 CAS 登录表单解析、验证码检测与 AES-128-CBC + PKCS7 密码加密 |
| `CasSession` / `CampusTransport` | `cas_session.dart`、`campus_transport.dart` | 串行与 CAS 交互取 ST，挂载 `WebVpnRoutingInterceptor`、`AiaTrustInterceptor` 与 `PortalCookieManager` |

## 凭据与三模认证

绑定后的凭据以 `PasskeyBundle`（`passkey_bundle.dart`）加密存入系统安全存储（Android Keystore / iOS Keychain，键名 `ahpu_portal_credential`），支持三种模式：

1. **学号密码模式（默认）**：凭据仅保存在本机安全存储中，登录时本地执行金智标准 AES-128-CBC 加密提交；遇图形/滑块验证码自动提示切换网页补签。
2. **纯网页会话模式**：不保存密码，仅复用 WebView 登录后同步的会话 Cookie 与 SSO 票根。
3. **通行密钥模式**：保留对 FIDO/WebAuthn 凭据结构的兼容。

## 校内外双模与 Enlink WebVPN 换票

- **校园网内**：`CampusNetDetector` 探测内网可达后直连目标校内服务。
- **校外网络**：`WebVpnRoutingInterceptor` 透明将校内请求重写为 Enlink WebVPN 代理路径（`https://<webvpn>:10443/<协议>/webvpn<hex><路径>`）。首次经 `:10443` 落地触发 Enlink CAS 回调后，由 `AhpuWebVpnSpec` 自动重新访问 `:10443` 代理路径以先获取网关 `GUESTSESSIONID`，再跟随 `/enclient/api/users/sso/login` → `:10443/engateway/api/sso/authorized` 完成代理网关会话授权。

## 异常分类

`PortalException` 是 `sealed class`，业务层按类型区分处理：

| 类型 | 含义 | UI 处理 |
|---|---|---|
| `PortalNetworkError` | 超时、断网、证书校验失败 | 提示检查网络后重试 |
| `PortalCredentialError` | 学号/密码错误、账号锁定或网页会话已过期 | 引导重新绑定或网页补签 |
| `PortalLoginError` | 触发验证码、响应结构异常或重登耗尽 | 提示网页补签或稍后再试 |

## 安全边界

- 所有凭据与 Cookie 仅通过 `FlutterSecureStorage` 加密存于本机，绝不上传至任何第三方服务器。
- 诊断日志统一经脱敏器遮蔽密码、Cookie、ticket、JWT、学号与个人信息，仅留存本机并由用户主动导出或清除，见 [日志与诊断](logging.md)。
