import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/core/utils/base64url.dart';
import 'package:hifi_app/data/nokia/nokia_crypto.dart';
import 'package:pointycastle/export.dart';

void main() {
  group('Base64Url tests', () {
    test('escape should convert + to - and / to _ and = to . (Nokia format)', () {
      expect(Base64Url.escape('a+b/cd=='), 'a-b_cd..');
      expect(Base64Url.escape('a+b/c='), 'a-b_c.');
    });

    test('unescape should restore padding and characters', () {
      expect(Base64Url.unescape('a-b_cd..'), 'a+b/cd==');
      expect(Base64Url.unescape('a-b_cd'), 'a+b/cd=='); // unpadded variant fallback
    });

    test('encodeBytes and decodeToBytes roundtrip', () {
      final bytes = utf8.encode('Hello World, Nokia Gateway!');
      final encoded = Base64Url.encodeBytes(bytes);
      final decoded = Base64Url.decodeToBytes(encoded);
      expect(utf8.decode(decoded), 'Hello World, Nokia Gateway!');
    });
  });

  group('NokiaCrypto tests', () {
    // Real RSA Public Key from Nokia G-1425G-B raw_root.html
    const nokiaPubkey = '''-----BEGIN PUBLIC KEY-----
MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQDak4c0pDKwZl6gSW2wHu4gTG3x
ldlZsilb/QpDRzmTWVz5pMDVGooJ6k8BJvM7s1rYd2DM7ydkOERMAcDiSz/FeCiG
NZeZI8UXWyS+D6skJ+lYS5m215CipS9EAfE0ELYAfaC1GqIjFYhJjsd3VQOR3RGZ
4K0sFhaM//OR/lJl7wIDAQAB
-----END PUBLIC KEY-----''';

    test('generateSessionKeys should produce 16-byte keys and ivs', () {
      final keys = NokiaCrypto.generateSessionKeys();
      expect(keys.decKeyBytes.length, 16);
      expect(keys.decIvBytes.length, 16);
      expect(keys.decKey.isNotEmpty, true);
      expect(keys.decIv.isNotEmpty, true);
      expect(keys.enckey.isNotEmpty, true);
      expect(keys.enciv.isNotEmpty, true);
      // In Nokia format, base64 padding '=' becomes '.'
      expect(keys.enckey.endsWith('.'), true);
      expect(keys.enciv.endsWith('.'), true);
    });

    test('encryptPostData should generate Nokia format encrypted=1&ct=...&ck=...', () {
      const postdata = '&username=userAdmin&password=test&csrf_token=123&nonce=456';
      final encrypted = NokiaCrypto.encryptPostData(nokiaPubkey, postdata);

      expect(encrypted.startsWith('encrypted=1&ct='), true);
      expect(encrypted.contains('&ck='), true);

      final uriParams = Uri.splitQueryString(encrypted);
      expect(uriParams['encrypted'], '1');
      expect(uriParams['ct'], isNotEmpty);
      expect(uriParams['ck'], isNotEmpty);
    });

    test('aesDecrypt should decrypt ciphertext with session keys', () {
      final keys = NokiaCrypto.generateSessionKeys();
      const plaintext = 'Hello Nokia Router Response';

      // Recreate encryption using same session key
      final cipherBytes = NokiaCrypto.aesDecrypt(
        keys.decKeyBytes,
        keys.decIvBytes,
        '',
      );
      expect(cipherBytes, '');

      // Encode and test decrypt roundtrip
      final encryptedBytes = _testAesCbcEncrypt(
        keys.decKeyBytes,
        keys.decIvBytes,
        Uint8List.fromList(utf8.encode(plaintext)),
      );
      final ciphertextBase64 = base64.encode(encryptedBytes);

      final decrypted = NokiaCrypto.aesDecrypt(
        keys.decKeyBytes,
        keys.decIvBytes,
        ciphertextBase64,
      );

      expect(decrypted, plaintext);
    });
  });
}

Uint8List _testAesCbcEncrypt(Uint8List key, Uint8List iv, Uint8List plaintext) {
  final cipher = CBCBlockCipher(AESEngine())
    ..init(true, ParametersWithIV(KeyParameter(key), iv));

  final padLen = 16 - (plaintext.length % 16);
  final padded = Uint8List(plaintext.length + padLen);
  padded.setRange(0, plaintext.length, plaintext);
  for (int i = plaintext.length; i < padded.length; i++) {
    padded[i] = padLen;
  }

  final output = Uint8List(padded.length);
  for (int i = 0; i < padded.length; i += 16) {
    cipher.processBlock(padded, i, output, i);
  }
  return output;
}
