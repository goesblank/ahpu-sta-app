/// 安徽工程大学校内服务地址与密钥配置。
///
/// 采用 **hex 编码**（非加密），避免源码仓库与文档中出现校内域名明文字面量；
/// Android 的 network_security_config.xml 会由 Gradle 从本文件解析 hex 后动态生成。
///
/// 修改方式（ASCII → hex）：
/// `python3 -c "print('your-host.example'.encode().hex())"`
library;

/// 把 hex 还原成 ASCII 文本；空串直接返回空串。
String _decodeHex(String hex) {
  if (hex.isEmpty) return '';
  return String.fromCharCodes([
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);
}

// 安徽工程大学校园根域（hex 编码）
const String _rootHex = '616870752e6564752e636e';

// Wengine WebVPN AES-128-CFB 密钥与初始向量（默认标准参数，可在抓包核实后按需替换）
const String _webVpnKeyHex = '77726476706e69737468656265737421';
const String _webVpnIvHex = '77726476706e69737468656265737421';

// 自托管校园地图后端地址（默认留空，二期可接入自建静态/矢量瓦片源）
const String _mapBaseUrlHex = '';

// 仅支持明文 HTTP 的校内固定主机列表（逗号分隔后整体 hex 编码；默认留空）
const String _cleartextHostsHex = '';

// 通行凭据导出用的内置 AES 密钥（16 个 ASCII 字符）
const String _passkeyExportKeyHex = '41485055323032364b65795661756c74';

/// 校园根域，所有校内子域由它派生。
final String kCampusRootDomain = _decodeHex(_rootHex);

/// Wengine WebVPN 加密密钥（16 字节 ASCII）。
final String kWebVpnKey = _decodeHex(_webVpnKeyHex);

/// Wengine WebVPN 初始向量（16 字节 ASCII）。
final String kWebVpnIv = _decodeHex(_webVpnIvHex);

/// 校园地图后端地址；空串表示未配置远程地图服务（使用内置离线数据）。
final String kCampusMapBaseUrl = _decodeHex(_mapBaseUrlHex);

/// 预留字段（已从安工程版停用原校小公交页面）。
const String kCampusShuttlePageUrl = '';

/// 通行凭据导出用的内置 AES 密钥。
final String kPasskeyExportKey = _decodeHex(_passkeyExportKeyHex);

/// 允许明文 HTTP 的校内主机列表（Gradle 构建期同步写入 NSC）。
final List<String> kCampusCleartextHosts = _decodeHex(_cleartextHostsHex)
    .split(',')
    .map((e) => e.trim())
    .where((e) => e.isNotEmpty)
    .toList(growable: false);

/// 安徽工程大学校内主机名，全部由 [kCampusRootDomain] 派生。
///
/// 只模板化主机名，路径、大小写与尾斜杠必须与学校 CAS 服务端保持一致。
abstract final class CampusHosts {
  /// 统一身份认证平台（金智 authserver）。
  static final authserver = 'authserver.$kCampusRootDomain';

  /// 校外访问 WebVPN 网关。
  static final webvpn = 'webvpn.$kCampusRootDomain';

  /// 数智校园 / 网上办事大厅。
  static final ehall = 'ehall.$kCampusRootDomain';

  /// 教务管理系统（按实测抓包可微调前缀，如 jwxt / jw / eams）。
  static final jwxt = 'jwxt.$kCampusRootDomain';

  /// 教务处官网（公告抓取源之一）。
  static final jwc = 'jwc.$kCampusRootDomain';

  /// 学校官网主站（通知公告抓取源之一）。
  static final www = 'www.$kCampusRootDomain';

  /// 校园一卡通 / 智能控电服务主机（按实测抓包核定）。
  static final icard = 'icard.$kCampusRootDomain';

  /// 信息门户别名（指向数智校园办事大厅）。
  static final iportal = ehall;

  /// 图书馆主页与馆藏检索服务。
  static final library = 'lib.$kCampusRootDomain';

  /// 校园公告栏默认来源主机。
  static final bulletin = jwc;

  /// 安工程第二课堂系统主机（默认走办事大厅单点入口，可按抓包细化）。
  static final secondClass = ehall;

  /// 兼容旧诊断分类映射：统一指向 WebVPN 网关。
  static final vpnController = webvpn;

  // 以下字段仅为保留历史模块编译兼容，安工程版默认不在注册表中启用。
  @Deprecated('安工程版已合并至第二课堂小程序')
  static final labor = ehall;
  @Deprecated('安工程版已合并至第二课堂小程序')
  static final cxcyjy = ehall;
  @Deprecated('安工程版已合并至第二课堂小程序')
  static final cxxf = ehall;
  @Deprecated('安工程版未启用小公交接口')
  static const shuttleApi = '';
  @Deprecated('安工程版未启用原校体测接口')
  static const physicalTest = '';
}
