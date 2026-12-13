import 'dart:convert';

/// 统一门户凭据类型：
/// - `password`：安工程金智 CAS 学号+密码本地安全存储模式（默认主路径）；
/// - `web_session`：仅通过 WebView 交互登录复用 CASTGC 会话（不保存密码）；
/// - `passkey`：软件通行密钥 WebAuthn 模式（兼容原上游实现与测试）。
abstract final class PortalAuthType {
  static const passkey = 'passkey';
  static const password = 'password';
  static const webSession = 'web_session';
}

/// 统一门户凭据包（兼容 Passkey、安工程账密与 WebView 会话三种模式）。
class PasskeyBundle {
  const PasskeyBundle({
    required this.rpId,
    required this.credentialId,
    required this.privateKeyPkcs8Pem,
    required this.userId,
    required this.anonbiometricsd,
    required this.deviceName,
    required this.createdAt,
    this.authType = PortalAuthType.passkey,
    this.password,
  });

  /// 构造安工程统一身份认证账密凭据（密码仅存本机系统安全存储，绝不上传）。
  factory PasskeyBundle.password({
    required String studentId,
    required String password,
    required String rpId,
    String deviceName = 'AHPU++ (Android)',
    DateTime? createdAt,
  }) => PasskeyBundle(
    rpId: rpId,
    credentialId: 'ahpu-password',
    privateKeyPkcs8Pem: '',
    userId: base64Url.encode(utf8.encode(studentId)).replaceAll('=', ''),
    anonbiometricsd: '',
    deviceName: deviceName,
    createdAt: createdAt ?? DateTime.now(),
    authType: PortalAuthType.password,
    password: password,
  );

  /// 构造 WebView 交互登录凭据（不保存密码，仅复用门户 CASTGC）。
  factory PasskeyBundle.webSession({
    required String studentId,
    required String rpId,
    String deviceName = 'AHPU++ WebView',
    DateTime? createdAt,
  }) => PasskeyBundle(
    rpId: rpId,
    credentialId: 'ahpu-web-session',
    privateKeyPkcs8Pem: '',
    userId: base64Url.encode(utf8.encode(studentId)).replaceAll('=', ''),
    anonbiometricsd: '',
    deviceName: deviceName,
    createdAt: createdAt ?? DateTime.now(),
    authType: PortalAuthType.webSession,
  );

  final String rpId;
  final String credentialId;
  final String privateKeyPkcs8Pem;
  final String userId;
  final String anonbiometricsd;
  final String authType;
  final String? password;

  /// 绑定设备名。
  final String deviceName;
  final DateTime createdAt;

  bool get isPasswordMode => authType == PortalAuthType.password;
  bool get isWebSessionMode => authType == PortalAuthType.webSession;
  bool get isPasskeyMode => authType == PortalAuthType.passkey;

  factory PasskeyBundle.fromJson(Map<String, dynamic> json) => PasskeyBundle(
    rpId: json['rpId'] as String,
    credentialId: json['credentialId'] as String? ?? '',
    privateKeyPkcs8Pem: json['privateKeyPkcs8Pem'] as String? ?? '',
    userId: json['userId'] as String,
    anonbiometricsd: json['anonbiometricsd'] as String? ?? '',
    deviceName: json['deviceName'] as String? ?? '',
    createdAt:
        DateTime.tryParse(json['createdAt'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
    authType: json['authType'] as String? ?? PortalAuthType.passkey,
    password: json['password'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'rpId': rpId,
    'credentialId': credentialId,
    'privateKeyPkcs8Pem': privateKeyPkcs8Pem,
    'userId': userId,
    'anonbiometricsd': anonbiometricsd,
    'deviceName': deviceName,
    'createdAt': createdAt.toIso8601String(),
    'authType': authType,
    if (password != null) 'password': password,
  };

  /// 绑定的学号，解不出来时返回 null。
  ///
  /// [userId] 是学号的 Base64URL 形式——门户 finishRegister 返回的就是它，
  /// Python 版在缺 userId 时也正是拿学号 Base64URL 编码补上的。纯本地解码，
  /// 不需要联网。
  String? get studentId {
    try {
      final normalized = userId.replaceAll('-', '+').replaceAll('_', '/');
      final decoded = utf8.decode(
        base64.decode(
          normalized.padRight(
            normalized.length + (4 - normalized.length % 4) % 4,
            '=',
          ),
        ),
      );
      return RegExp(r'^\d{6,20}$').hasMatch(decoded) ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}
