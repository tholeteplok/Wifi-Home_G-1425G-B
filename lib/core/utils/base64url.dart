import 'dart:convert';

/// Helper base64url: identik dengan crypto_page.base64url_escape() di router Nokia.
///
/// Router Nokia menggunakan varian base64url khusus:
///   '+' → '-', '/' → '_', '=' → '.' (titik, bukan dihilangkan).
/// Fungsi ini dipakai untuk enckey, enciv, dan ck saat login.
class Base64Url {
  Base64Url._();

  /// Konversi base64 standar ke format base64url router Nokia ('=' → '.').
  /// Setara: crypto_page.base64url_escape(b64str)
  static String escape(String b64) {
    return b64.replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '.');
  }

  /// Konversi format base64url router Nokia kembali ke base64 standar.
  /// Menangani baik padding titik ('.') maupun unpadded base64url.
  static String unescape(String b64url) {
    var s = b64url.replaceAll('-', '+').replaceAll('_', '/').replaceAll('.', '=');
    switch (s.length % 4) {
      case 2:
        s += '==';
        break;
      case 3:
        s += '=';
        break;
    }
    return s;
  }

  /// Encode bytes ke base64url.
  static String encodeBytes(List<int> bytes) {
    return escape(base64.encode(bytes));
  }

  /// Decode base64url ke bytes.
  static List<int> decodeToBytes(String b64url) {
    return base64.decode(unescape(b64url));
  }
}
