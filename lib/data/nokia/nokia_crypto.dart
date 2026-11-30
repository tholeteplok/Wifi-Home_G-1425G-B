import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart';

import '../../core/utils/base64url.dart';

/// Porting lengkap dari crypto_page.js router Nokia G-1425G-B ke Dart.
///
/// Fungsi yang diporting:
///   1. [generateSessionKeys] → setara sjcl.random.randomWords(4) × 2
///   2. [encryptPostData]     → setara crypto_page.encrypt_post_data(pubkey, postdata)
///   3. [aesDecrypt]          → setara crypto_page.aes_decrypt(sid, ciphertext)
///
/// Format enkripsi Nokia:
///   POST body = RSA_OAEP_encrypt(pubkey, dec_key) + "." + AES_CBC_encrypt(dec_key, dec_iv, postdata)
///   Semua komponen dikodekan base64url (tanpa padding).
///
/// ⚠️ PERINGATAN: Format byte HARUS divalidasi terhadap vektor uji emas (S1).
class NokiaCrypto {
  NokiaCrypto._();

  static final _secureRandom = _buildSecureRandom();

  static SecureRandom _buildSecureRandom() {
    final random = SecureRandom('Fortuna');
    final seed = Uint8List(32);
    final rng = Random.secure();
    for (int i = 0; i < seed.length; i++) {
      seed[i] = rng.nextInt(256);
    }
    random.seed(KeyParameter(seed));
    return random;
  }

  // ─────────────────────────────────────────────
  // 1. BANGKITKAN KUNCI SESI
  // ─────────────────────────────────────────────

  /// Bangkitkan kunci sesi acak 128-bit (setara sjcl.random.randomWords(4)).
  static SessionKeys generateSessionKeys() {
    final key = _secureRandom.nextBytes(16);
    final iv = _secureRandom.nextBytes(16);
    return SessionKeys(
      decKey: base64.encode(key),
      decIv: base64.encode(iv),
      decKeyBytes: key,
      decIvBytes: iv,
    );
  }

  // ─────────────────────────────────────────────
  // 2. ENKRIPSI POST DATA (setara crypto_page.encrypt_post_data)
  // ─────────────────────────────────────────────

  /// Enkripsi payload login/form Nokia (setara crypto_page.encrypt_post_data).
  ///
  /// Menghasilkan format formulir HTTP standar router Nokia:
  ///   `encrypted=1&ct=[base64url_aes_data]&ck=[base64url_escape_rsa_aesinfo]`
  /// di mana aesinfo adalah string: "${base64(aesKey)} ${base64(aesIv)}"
  static String encryptPostData(
    String pubkeyPem,
    String postdata,
  ) {
    // 1. Kunci & IV simetris ephemeral 128-bit untuk enkripsi body ini (setara crypto_page.encrypt)
    final aesKey = _secureRandom.nextBytes(16);
    final aesIv = _secureRandom.nextBytes(16);

    // 2. Enkripsi postdata dengan AES-CBC + PKCS#7
    final pt = Uint8List.fromList(utf8.encode(postdata));
    final ctBytes = _aesCbcEncrypt(aesKey, aesIv, pt);
    // SJCL base64url: tanpa padding
    final ct = base64Url.encode(ctBytes).replaceAll('=', '');

    // 3. Enkripsi aesinfo dengan RSA PKCS#1 v1.5 (JSEncrypt setara)
    final aesinfo = '${base64.encode(aesKey)} ${base64.encode(aesIv)}';
    final rsaEncrypted = _rsaEncrypt(pubkeyPem, Uint8List.fromList(utf8.encode(aesinfo)));
    final ckBase64 = base64.encode(rsaEncrypted);
    final ck = Base64Url.escape(ckBase64);

    return 'encrypted=1&ct=$ct&ck=$ck';
  }

  // ─────────────────────────────────────────────
  // 3. DEKRIPSI RESPONS (setara aes_decrypt)
  // ─────────────────────────────────────────────

  /// Dekripsi respons terenkripsi dari router Nokia.
  static String aesDecrypt(
    Uint8List decKeyBytes,
    Uint8List decIvBytes,
    String ciphertext,
  ) {
    if (ciphertext.isEmpty) return ciphertext;

    try {
      if (!_looksLikeBase64(ciphertext)) return ciphertext;

      final cipherBytes = base64.decode(Base64Url.unescape(ciphertext));
      if (cipherBytes.isEmpty || cipherBytes.length % 16 != 0) {
        return ciphertext;
      }
      final plain = _aesCbcDecrypt(decKeyBytes, decIvBytes, cipherBytes);
      return utf8.decode(plain);
    } catch (_) {
      return ciphertext;
    }
  }

  // ─────────────────────────────────────────────
  // RSA PKCS#1 v1.5 (setara JSEncrypt)
  // ─────────────────────────────────────────────

  static Uint8List _rsaEncrypt(String pubkeyPem, Uint8List data) {
    final pubKey = _parsePemPublicKey(pubkeyPem);
    final cipher = PKCS1Encoding(RSAEngine())
      ..init(true, PublicKeyParameter<RSAPublicKey>(pubKey));
    return cipher.process(data);
  }

  static RSAPublicKey _parsePemPublicKey(String pem) {
    final stripped = pem
        .replaceAll('-----BEGIN PUBLIC KEY-----', '')
        .replaceAll('-----END PUBLIC KEY-----', '')
        .replaceAll('\n', '')
        .replaceAll('\r', '')
        .replaceAll(' ', '')
        .trim();

    final derBytes = Uint8List.fromList(base64.decode(stripped));

    // Parse SubjectPublicKeyInfo (SEQUENCE { AlgorithmIdentifier, BIT STRING })
    final parser = ASN1Parser(derBytes);
    final topSeq = parser.nextObject() as ASN1Sequence;

    // BIT STRING berisi key DER bytes (skip 1 byte unused-bits indicator)
    final bitString = topSeq.elements![1] as ASN1BitString;
    final keyBytes = Uint8List.fromList(bitString.valueBytes!.skip(1).toList());

    // Parse RSAPublicKey (SEQUENCE { INTEGER modulus, INTEGER exponent })
    final keyParser = ASN1Parser(keyBytes);
    final keySeq = keyParser.nextObject() as ASN1Sequence;

    final modulus = (keySeq.elements![0] as ASN1Integer).integer!;
    final exponent = (keySeq.elements![1] as ASN1Integer).integer!;

    return RSAPublicKey(modulus, exponent);
  }

  // ─────────────────────────────────────────────
  // AES-CBC
  // ─────────────────────────────────────────────

  static Uint8List _aesCbcEncrypt(
    Uint8List key,
    Uint8List iv,
    Uint8List plaintext,
  ) {
    final cipher = CBCBlockCipher(AESEngine())
      ..init(true, ParametersWithIV(KeyParameter(key), iv));

    final padded = _pkcs7Pad(plaintext, 16);
    final output = Uint8List(padded.length);
    for (int i = 0; i < padded.length; i += 16) {
      cipher.processBlock(padded, i, output, i);
    }
    return output;
  }

  static Uint8List _aesCbcDecrypt(
    Uint8List key,
    Uint8List iv,
    Uint8List ciphertext,
  ) {
    if (ciphertext.length % 16 != 0) {
      throw const FormatException('Ciphertext bukan kelipatan 16 bytes');
    }
    final cipher = CBCBlockCipher(AESEngine())
      ..init(false, ParametersWithIV(KeyParameter(key), iv));

    final output = Uint8List(ciphertext.length);
    for (int i = 0; i < ciphertext.length; i += 16) {
      cipher.processBlock(ciphertext, i, output, i);
    }
    return _pkcs7Unpad(output);
  }

  static Uint8List _pkcs7Pad(Uint8List data, int blockSize) {
    final padding = blockSize - (data.length % blockSize);
    final padded = Uint8List(data.length + padding);
    padded.setAll(0, data);
    for (int i = data.length; i < padded.length; i++) {
      padded[i] = padding;
    }
    return padded;
  }

  static Uint8List _pkcs7Unpad(Uint8List data) {
    if (data.isEmpty) return data;
    final padding = data.last;
    if (padding < 1 || padding > 16) return data;
    return data.sublist(0, data.length - padding);
  }

  // ─────────────────────────────────────────────
  // Helpers
  // ─────────────────────────────────────────────

  static bool _looksLikeBase64(String s) {
    if (s.length < 16) return false;
    return RegExp(r'^[A-Za-z0-9+/\-_=.]+$').hasMatch(s.trim());
  }
}

/// Pasangan kunci sesi untuk satu login Nokia.
class SessionKeys {
  final String decKey;
  final String decIv;
  final Uint8List decKeyBytes;
  final Uint8List decIvBytes;

  const SessionKeys({
    required this.decKey,
    required this.decIv,
    required this.decKeyBytes,
    required this.decIvBytes,
  });

  /// base64url(decKey) → dipakai sebagai &enckey= dalam postdata login
  String get enckey => Base64Url.escape(decKey);

  /// base64url(decIv) → dipakai sebagai &enciv= dalam postdata login
  String get enciv => Base64Url.escape(decIv);
}
