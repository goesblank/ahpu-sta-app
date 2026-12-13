import 'dart:convert';

import 'package:ahpu_campus_app/core/auth/wisedu_aes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WiseduAes', () {
    test('returns plaintext when salt is empty', () {
      expect(WiseduAes.encryptPassword('secret123', ''), 'secret123');
      expect(WiseduAes.encryptPassword('secret123', '   '), 'secret123');
    });

    test('produces deterministic valid Base64 ciphertext for fixed random inputs', () {
      final prefix64 = 'A' * 64;
      final iv16 = 'B' * 16;
      const salt = '1234567890abcdef';

      final out1 = WiseduAes.encryptWithFixedRandom(
        password: 'MyPassword!2026',
        salt: salt,
        prefix64: prefix64,
        iv16: iv16,
      );
      final out2 = WiseduAes.encryptWithFixedRandom(
        password: 'MyPassword!2026',
        salt: salt,
        prefix64: prefix64,
        iv16: iv16,
      );

      expect(out1, out2);
      final bytes = base64Decode(out1);
      // 64 + 15 = 79 bytes -> padded to 80 bytes (5 AES blocks)
      expect(bytes.length, 80);
    });

    test('rejects invalid salt length', () {
      expect(
        () => WiseduAes.encryptWithFixedRandom(
          password: 'pwd',
          salt: 'short',
          prefix64: 'A' * 64,
          iv16: 'B' * 16,
        ),
        throwsArgumentError,
      );
    });
  });
}
