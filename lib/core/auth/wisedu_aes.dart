import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:pointycastle/export.dart';

/// 金智教育（Wisedu）统一身份认证（authserver）标准密码加密器。
///
/// 与 authserver 登录页 `encrypt.js` 保持字节级一致：
/// 1. 明文前拼接 64 位随机字符（来自固定 48 字符表）；
/// 2. 使用 16 位随机字符作为 IV，以服务端下发的 16 字节 `pwdEncryptSalt` 作为密钥；
/// 3. 执行 AES-128-CBC + PKCS7 填充并输出 Base64。
abstract final class WiseduAes {
  static const String _alphabet =
      'ABCDEFGHJKMNPQRSTWXYZabcdefhijkmnprstwxyz2345678';

  static final Random _secureRandom = Random.secure();

  /// 使用服务端返回的 [salt] 对明文 [password] 加密；若 [salt] 为空则返回原明文。
  static String encryptPassword(String password, String salt) {
    final trimmedSalt = salt.trim();
    if (trimmedSalt.isEmpty) return password;
    return encryptWithFixedRandom(
      password: password,
      salt: trimmedSalt,
      prefix64: _randomString(64),
      iv16: _randomString(16),
    );
  }

  /// 允许单元测试注入固定随机前缀与 IV，校验与官方 JS 加密结果逐字节一致。
  @visibleForTesting
  static String encryptWithFixedRandom({
    required String password,
    required String salt,
    required String prefix64,
    required String iv16,
  }) {
    final keyBytes = Uint8List.fromList(utf8.encode(salt));
    final ivBytes = Uint8List.fromList(utf8.encode(iv16));
    if (keyBytes.length != 16 && keyBytes.length != 24 && keyBytes.length != 32) {
      throw ArgumentError.value(
        keyBytes.length,
        'salt',
        'Wisedu AES 密钥长度必须为 16/24/32 字节',
      );
    }
    if (ivBytes.length != 16) {
      throw ArgumentError.value(ivBytes.length, 'iv16', 'AES-CBC IV 必须为 16 字节');
    }

    final plainBytes = Uint8List.fromList(utf8.encode('$prefix64$password'));
    final cipher = PaddedBlockCipherImpl(
      PKCS7Padding(),
      CBCBlockCipher(AESEngine()),
    )..init(
        true,
        PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(
          ParametersWithIV<KeyParameter>(KeyParameter(keyBytes), ivBytes),
          null,
        ),
      );

    final encrypted = cipher.process(plainBytes);
    return base64Encode(encrypted);
  }

  static String _randomString(int length) {
    final buf = StringBuffer();
    for (var i = 0; i < length; i++) {
      buf.write(_alphabet[_secureRandom.nextInt(_alphabet.length)]);
    }
    return buf.toString();
  }
}
