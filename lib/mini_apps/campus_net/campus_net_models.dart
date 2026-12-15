/// 安徽工程大学一键连接校园网（锐捷 SAM+）数据模型。
library;

/// 校园网认证运营商/服务商选项。
enum CampusNetOperator {
  telecom('中国电信', ['中国电信', '电信', 'CTCC', 'telecom']),
  mobile('中国移动', ['中国移动', '移动', 'CMCC', 'mobile']),
  unicom('中国联通', ['中国联通', '联通', 'CUCC', 'unicom']),
  campus('校园网', ['校园网', '内网', '教工', 'AHPU']),
  custom('自定义', []);

  const CampusNetOperator(this.label, this.keywords);
  final String label;
  final List<String> keywords;

  static CampusNetOperator fromName(String raw) {
    for (final item in values) {
      if (item.name == raw || item.label == raw) return item;
    }
    return CampusNetOperator.telecom;
  }
}

/// 校园网一键认证流程阶段。
enum CampusNetPhase {
  idle('待连接'),
  checkingWifi('检查 Wi-Fi…'),
  probing('探测网络状态…'),
  authenticating('正在自动认证…'),
  verifying('核验外网连通性…'),
  online('校园网已在线'),
  needsManualAction('需要手动确认'),
  failed('连接未完成');

  const CampusNetPhase(this.label);
  final String label;

  bool get isBusy =>
      this == checkingWifi ||
      this == probing ||
      this == authenticating ||
      this == verifying;
}

/// Android 原生 Wi-Fi 网络状态快照。
class CampusWifiStatus {
  const CampusWifiStatus({
    required this.connected,
    this.captivePortal = false,
    this.validated = false,
    this.bound = false,
  });

  factory CampusWifiStatus.fromMap(Map<Object?, Object?> map) =>
      CampusWifiStatus(
        connected: map['connected'] == true,
        captivePortal: map['captivePortal'] == true,
        validated: map['validated'] == true,
        bound: map['bound'] == true,
      );

  final bool connected;
  final bool captivePortal;
  final bool validated;
  final bool bound;
}

/// 校园网保存的账号、运营商与最近一次认证结果。
class CampusNetConfig {
  const CampusNetConfig({
    this.username = '',
    this.password = '',
    this.operator = CampusNetOperator.telecom,
    this.customOperatorKeyword = '',
    this.lastConnectedAt,
    this.lastResultMessage = '',
  });

  final String username;
  final String password;
  final CampusNetOperator operator;
  final String customOperatorKeyword;
  final DateTime? lastConnectedAt;
  final String lastResultMessage;

  bool get hasCredentials =>
      username.trim().isNotEmpty && password.isNotEmpty;

  /// 用于在 SAM+ 服务选择页匹配目标运营商的关键词列表。
  List<String> get operatorMatchKeywords {
    if (operator == CampusNetOperator.custom) {
      final kw = customOperatorKeyword.trim();
      return kw.isEmpty ? const [] : [kw];
    }
    return operator.keywords;
  }

  /// 展示用运营商名称。
  String get effectiveOperatorLabel {
    if (operator == CampusNetOperator.custom) {
      final kw = customOperatorKeyword.trim();
      return kw.isEmpty ? '自定义' : kw;
    }
    return operator.label;
  }

  CampusNetConfig copyWith({
    String? username,
    String? password,
    CampusNetOperator? operator,
    String? customOperatorKeyword,
    DateTime? lastConnectedAt,
    String? lastResultMessage,
    bool clearLastConnectedAt = false,
  }) => CampusNetConfig(
    username: username ?? this.username,
    password: password ?? this.password,
    operator: operator ?? this.operator,
    customOperatorKeyword:
        customOperatorKeyword ?? this.customOperatorKeyword,
    lastConnectedAt: clearLastConnectedAt
        ? null
        : (lastConnectedAt ?? this.lastConnectedAt),
    lastResultMessage: lastResultMessage ?? this.lastResultMessage,
  );
}
