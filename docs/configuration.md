# 校园地址与密钥的存储方式

仓库源码和文档里不能出现校内域名、校园 IP 和内置密钥的明文。真实值统一 hex 编码后集中存放在 `lib/core/config/campus_config.dart` 中，运行时解码；`flutter run` 和 `flutter build` 都不需要额外参数。

> 这是编码，不是加密。拿到源码或 APK 都能直接还原，目的在于避免仓库中出现校内地址明文字面量。

## 唯一配置入口

`lib/core/config/campus_config.dart` 集中维护以下 hex 常量：

| 常量（hex） | 解码后用途 |
|---|---|
| `_rootHex` | 安徽工程大学校园根域，所有校内子域由它派生 |
| `_webVpnKeyHex` | Enlink WebVPN AES-128-CBC 主机加密密钥（16 字节 ASCII） |
| `_webVpnIvHex` | Enlink WebVPN AES-128-CBC 初始向量（16 字节 ASCII） |
| `_mapBaseUrlHex` | 可选校园地图后端地址（默认留空，使用离线内置数据） |
| `_cleartextHostsHex` | 校园网直连时仅支持 HTTP 的校内主机列表（逗号分隔） |
| `_passkeyExportKeyHex` | 凭据导出使用的内置 AES 密钥（16 字节 ASCII） |

导出的 `CampusHosts` 统一从根域派生 `authserver`（`ids`）、`webvpn`（`webvpn`，代理端口 `10443`）、`ehall`/`iportal`（`i`）、`jwxt`（`xjwxt`）、`jwc`、`www`、`cwpt`、`library`（`lib`）、`opac`（`opac`）、`secondClass`（`2ndc`）等主机名。业务代码只引用 `CampusHosts`。

可选自有服务配置位于 `lib/core/config/api_endpoints.dart`，默认留空（零第三方社区请求）；应用更新仅允许从 GitHub Releases 下载。

修改地址或密钥时只需更新 `campus_config.dart` 中的 hex 常量：

```bash
python3 -c "print('your-host.example'.encode().hex())"

# PowerShell
-join ('your-host.example'.ToCharArray() | ForEach-Object { [int][char]$_ | ForEach-Object { $_.ToString('x2') } })
```

## Android 明文放行清单（NSC）

Android 的网络安全配置是原生 XML，`android/app/build.gradle.kts` 在构建期直接读取 `campus_config.dart` 的 `_mapBaseUrlHex` 与 `_cleartextHostsHex`，动态生成 `network_security_config.xml` 到 `build/app/generated/nsc/`（不入库）：

- `release`：放行 `_cleartextHostsHex` 中列出的校内 HTTP 主机（供校园网直连）及 `127.0.0.1`；
- `debug`：在 `release` 基础上额外放行 `localhost`、`10.0.2.2`，并信任用户安装的 CA 证书以便抓包联调。

## 代码约定与检查

- 校内主机名一律从 `CampusHosts` 派生，严禁硬编码；路径、大小写与尾斜杠保持与学校服务端一致（CAS 精确匹配 `service`）。
- CI 的 `Check for sensitive literals` 会扫描源码、原生目录和文档，拦截 `*.edu.cn` 域名、校园网 IP、明文私钥及白名单 `202512340001` 以外的 12 位学号。
