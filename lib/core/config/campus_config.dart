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

// Enlink WebVPN AES-128-CBC 密钥与初始向量（hex 编码，实网核验）
const String _webVpnKeyHex = '4341534232303231456e4c696e6b2121';
const String _webVpnIvHex = '4341534232303231456e4c696e6b2121';

// 自托管校园地图后端地址（默认留空，二期可接入自建静态/矢量瓦片源）
const String _mapBaseUrlHex = '';

// 仅支持明文 HTTP 的校内固定主机与校园网 204 连通性探测主机列表（逗号分隔后整体 hex 编码；Gradle 构建期同步写入 NSC）
const String _cleartextHostsHex = '6964732e616870752e6564752e636e2c786a7778742e616870752e6564752e636e2c692e616870752e6564752e636e2c326e64632e616870752e6564752e636e2c747973662e616870752e6564752e636e2c79642e786a7778742e616870752e6564752e636e2c7778736d6172742e616870752e6564752e636e2c73616d2e616870752e6564752e636e2c636f6e6e6563742e726f6d2e6d6975692e636f6d2c636f6e6e6563746976697479636865636b2e706c6174666f726d2e6869636c6f75642e636f6d';

/// 校园网连通性检测与网关劫持捕获用的公开 HTTP 204 端点（不携带任何个人凭据或 Cookie）。
const List<String> kCampusNetProbeUrls = [
  'http://connect.rom.miui.com/generate_204',
  'http://connectivitycheck.platform.hicloud.com/generate_204',
];

// 通行凭据导出用的内置 AES 密钥（16 个 ASCII 字符）
const String _passkeyExportKeyHex = '41485055323032364b65795661756c74';

/// 校园根域，所有校内子域由它派生。
final String kCampusRootDomain = _decodeHex(_rootHex);

/// Enlink WebVPN 代理服务端口。
const int kWebVpnProxyPort = 10443;

/// Enlink WebVPN 加密密钥（16 字节 ASCII）。
final String kWebVpnKey = _decodeHex(_webVpnKeyHex);

/// Enlink WebVPN 初始向量（16 字节 ASCII）。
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
  /// 统一身份认证平台（金智 authserver，主机前缀 ids）。
  static final authserver = 'ids.$kCampusRootDomain';

  /// 校外访问 Enlink WebVPN 网关（门户 443 / 代理 10443）。
  static final webvpn = 'webvpn.$kCampusRootDomain';

  /// 融合门户 / 网上办事大厅（主机前缀 i）。
  static final ehall = 'i.$kCampusRootDomain';

  /// 教务管理系统（树维 EAMS，主机前缀 xjwxt）。
  static final jwxt = 'xjwxt.$kCampusRootDomain';

  /// 移动教务系统（树维移动教务 / 空教室查询，主机前缀 yd.xjwxt）。
  static final mobileJwxt = 'yd.xjwxt.$kCampusRootDomain';

  /// 微校园服务大厅（统一身份认证分发移动教务、图书馆座位预约等入口，主机前缀 wxsmart）。
  static final wxsmart = 'wxsmart.$kCampusRootDomain';

  /// 微校园校外跳转网关别名（CAS 校外重定向偶发改写至此主机，需还原回 [wxsmart] 校验票据）。
  static final wxy = 'wxy.$kCampusRootDomain';

  /// 教务处官网（公告抓取源之一）。
  static final jwc = 'jwc.$kCampusRootDomain';

  /// 学校官网主站（通知公告抓取源之一）。
  static final www = 'www.$kCampusRootDomain';

  /// 财务网上综合服务平台。
  static final cwpt = 'cwpt.$kCampusRootDomain';

  /// 校园一卡通网上服务大厅（8053）与宿舍智能控电查询接口（8063）。
  static final tysf = 'tysf.$kCampusRootDomain';

  /// 校园一卡通 / 智能控电服务主机（按后续实测核定）。
  static final icard = 'icard.$kCampusRootDomain';

  /// 信息门户别名（指向融合门户）。
  static final iportal = ehall;

  /// 图书馆主页。
  static final library = 'lib.$kCampusRootDomain';

  /// 图书馆超星/图星 OPAC 书目检索服务。
  static final opac = 'opac.$kCampusRootDomain';

  /// 校园公告栏默认来源主机。
  static final bulletin = jwc;

  /// 安工程第二课堂系统主机（主机前缀 2ndc）。
  static final secondClass = '2ndc.$kCampusRootDomain';

  /// 安工程校园网锐捷 SAM+ 认证门户主机（主机前缀 sam）。
  static final campusNet = 'sam.$kCampusRootDomain';

  /// 兼容旧诊断分类映射：统一指向 WebVPN 网关。
  static final vpnController = webvpn;

  // 以下字段仅为保留历史模块编译兼容，安工程版默认不在注册表中启用。
  @Deprecated('安工程版已合并至第二课堂小程序')
  static final labor = secondClass;
  @Deprecated('安工程版已合并至第二课堂小程序')
  static final cxcyjy = secondClass;
  @Deprecated('安工程版已合并至第二课堂小程序')
  static final cxxf = secondClass;
  @Deprecated('安工程版未启用小公交接口')
  static const shuttleApi = '';
  @Deprecated('安工程版未启用原校体测接口')
  static const physicalTest = '';
}
