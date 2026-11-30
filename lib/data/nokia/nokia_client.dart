import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/constants/app_constants.dart';
import '../../models/wifi_config.dart';
import 'nokia_crypto.dart';
import 'nokia_parser.dart';
import 'nokia_queue.dart';

/// Client utama untuk berkomunikasi langsung dengan router Nokia G-1425G-B.
///
/// Porting dari nokia_client.js (PWA) ke Dart murni.
/// Semua request melewati [NokiaRequestQueue] untuk menjamin serial FIFO.
///
/// Alur login (PRD §F1, Spesifikasi §2):
///   1. GET / → extract nonce, csrf_token, pubkey
///   2. Bangkitkan dec_key + dec_iv (128-bit random)
///   3. Susun postdata + enkripsi dengan RSA+AES
///   4. POST /login.cgi → HTTP 299 = sukses, ambil x-sid + set-cookie
///   5. Simpan SessionKeys terikat sid untuk dekripsi respons berikutnya
class NokiaClient {
  final String host;
  final int port;

  String? _sid;
  String? _cookieHeader;
  SessionKeys? _sessionKeys;

  final NokiaRequestQueue _queue;
  final http.Client _httpClient;

  // Mutex login: cegah login paralel
  Future<void>? _loginFuture;

  NokiaClient({
    String? host,
    int? port,
    http.Client? httpClient,
  })  : host = host ?? AppConstants.defaultRouterIp,
        port = port ?? AppConstants.routerPort,
        _queue = NokiaRequestQueue(timeout: AppConstants.requestTimeout),
        _httpClient = httpClient ?? http.Client();

  // ─────────────────────────────────────────────
  // State publik
  // ─────────────────────────────────────────────

  String? get sid => _sid;
  bool get isLoggedIn => _sid != null;
  SessionKeys? get sessionKeys => _sessionKeys;

  String get _cookieStr => _cookieHeader ?? 'sid=$_sid';

  // ─────────────────────────────────────────────
  // LOGIN
  // ─────────────────────────────────────────────

  /// Login ke router Nokia. Mengembalikan true jika berhasil.
  ///
  /// Idempoten: jika sudah login (sid ada), langsung return true.
  /// Thread-safe: panggilan paralel menunggu login pertama selesai.
  Future<bool> login(String username, String password) async {
    if (isLoggedIn) return true;

    // Mutex: cegah login paralel (router hanya izinkan sedikit sesi)
    _loginFuture ??= _doLogin(username, password).whenComplete(() {
      _loginFuture = null;
    });
    return await _loginFuture!.then((_) => isLoggedIn).catchError((_) => false);
  }

  Future<void> _doLogin(String username, String password) async {
    final params = await _fetchLoginParams();

    final keys = NokiaCrypto.generateSessionKeys();

    // Susun postdata identik dengan nokia_client.js
    final postdata =
        '&username=$username'
        '&password=${Uri.encodeComponent(password)}'
        '&csrf_token=${params.csrfToken}'
        '&nonce=${params.nonce}'
        '&enckey=${keys.enckey}'
        '&enciv=${keys.enciv}';

    final encrypted = NokiaCrypto.encryptPostData(params.pubkey, postdata);

    final response = await _rawRequest(
      path: '/login.cgi',
      method: 'POST',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded',
        'Referer': 'http://$host/',
      },
      body: encrypted,
    );

    // Nokia G-1425G-B: HTTP 299 = login sukses
    if (response.statusCode == 299) {
      final sid = response.headers['x-sid'];
      if (sid == null || sid.isEmpty) {
        throw const NokiaLoginException(
          'Login gagal: router tidak mengirim ID sesi',
          299,
        );
      }
      _sid = sid;

      // Rakit cookie header dari set-cookie
      final setCookie = response.headers['set-cookie'] ?? '';
      _cookieHeader = _buildCookieHeader(setCookie, sid);

      _sessionKeys = keys;
    } else {
      throw NokiaLoginException(
        'Login gagal: HTTP ${response.statusCode}',
        response.statusCode,
      );
    }
  }

  // ─────────────────────────────────────────────
  // SESSION MANAGEMENT
  // ─────────────────────────────────────────────

  /// Reset sesi (paksa login ulang pada request berikutnya).
  void invalidateSession() {
    _sid = null;
    _cookieHeader = null;
    _sessionKeys = null;
  }

  /// Pastikan sesi valid. Jika tidak, login ulang secara senyap.
  /// [username] dan [password] diperlukan untuk login ulang.
  Future<void> ensureSession(String username, String password) async {
    if (!isLoggedIn) {
      final success = await login(username, password);
      if (!success) {
        throw const NokiaLoginException(
          'Gagal masuk ke router. Pastikan username dan password benar serta ponsel terhubung ke Wi-Fi router.',
        );
      }
    }
  }

  // ─────────────────────────────────────────────
  // REQUEST HELPER
  // ─────────────────────────────────────────────

  /// GET ke endpoint CGI router. Mengembalikan body yang sudah didekripsi.
  /// Otomatis login ulang 1x jika router memutus sesi (halaman login dikembalikan).
  Future<String> get(
    String path, {
    required String username,
    required String password,
  }) async {
    await ensureSession(username, password);
    final res = await _rawRequest(
      path: path,
      method: 'GET',
      headers: _sessionHeaders(path),
    );
    final body = _decryptBody(res.body);
    if (NokiaParser.isLoginPage(body)) {
      invalidateSession();
      await ensureSession(username, password);
      final retry = await _rawRequest(
        path: path,
        method: 'GET',
        headers: _sessionHeaders(path),
      );
      return _decryptBody(retry.body);
    }
    return body;
  }

  /// POST ke endpoint CGI router.
  /// Otomatis login ulang 1x jika router memutus sesi (halaman login dikembalikan).
  Future<String> post(
    String path,
    String body, {
    required String username,
    required String password,
    String? referer,
  }) async {
    await ensureSession(username, password);
    final res = await _rawRequest(
      path: path,
      method: 'POST',
      headers: {
        ..._sessionHeaders(referer ?? path),
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
      },
      body: body,
    );
    final decoded = _decryptBody(res.body);
    if (NokiaParser.isLoginPage(decoded)) {
      invalidateSession();
      await ensureSession(username, password);
      final retry = await _rawRequest(
        path: path,
        method: 'POST',
        headers: {
          ..._sessionHeaders(referer ?? path),
          'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        },
        body: body,
      );
      return _decryptBody(retry.body);
    }
    return decoded;
  }

  /// Kirim POST terenkripsi RSA+AES resmi Nokia (setara `$(document).ajaxSend` / `postEncryptedToModem`).
  Future<String> postEncryptedToModem(
    String targetPath,
    String plainData, {
    required String username,
    required String password,
    String csrfSourcePath = '/parental_control.cgi',
    bool retried = false,
  }) async {
    final pageHtml = await get(
      csrfSourcePath,
      username: username,
      password: password,
    );
    final pubkey = NokiaParser.extractPubkey(pageHtml);
    if (pubkey == null) {
      throw const NokiaSessionException(
        'Gagal mengambil kunci enkripsi dari router. Silakan coba lagi.',
      );
    }
    final csrfToken = NokiaParser.extractCsrfToken(pageHtml);
    final payload = _appendCsrf(plainData, csrfToken);
    final body = NokiaCrypto.encryptPostData(pubkey, payload);

    final res = await _rawRequest(
      path: targetPath,
      method: 'POST',
      headers: {
        ..._sessionHeaders(csrfSourcePath),
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
      },
      body: body,
    );
    final decoded = _decryptBody(res.body);
    if (NokiaParser.isLoginPage(decoded)) {
      if (!retried) {
        invalidateSession();
        return postEncryptedToModem(
          targetPath,
          plainData,
          username: username,
          password: password,
          csrfSourcePath: csrfSourcePath,
          retried: true,
        );
      }
      throw const NokiaSessionException(
        'Sesi router berakhir sebelum perubahan tersimpan. Silakan coba lagi.',
      );
    }
    _assertModemAccepted(decoded);
    return decoded;
  }

  /// Kirim POST form plaintext resmi Nokia (action `add_*_N` pada `/parental_control.cgi`).
  Future<String> postFormToModem(
    String targetPath,
    String formData, {
    required String username,
    required String password,
    String csrfSourcePath = '/parental_control.cgi',
    bool retried = false,
  }) async {
    final pageHtml = await get(
      csrfSourcePath,
      username: username,
      password: password,
    );
    final csrfToken = NokiaParser.extractCsrfToken(pageHtml);
    final payload = _appendCsrf(formData, csrfToken);

    final res = await _rawRequest(
      path: targetPath,
      method: 'POST',
      headers: {
        ..._sessionHeaders(csrfSourcePath),
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
      },
      body: payload,
    );
    final decoded = _decryptBody(res.body);
    if (NokiaParser.isLoginPage(decoded)) {
      if (!retried) {
        invalidateSession();
        return postFormToModem(
          targetPath,
          formData,
          username: username,
          password: password,
          csrfSourcePath: csrfSourcePath,
          retried: true,
        );
      }
      throw const NokiaSessionException(
        'Sesi router berakhir sebelum perubahan tersimpan. Silakan coba lagi.',
      );
    }
    _assertModemAccepted(decoded);
    return decoded;
  }

  // ─────────────────────────────────────────────
  // AKSI LANGSUNG KE ROUTER NOKIA (Direct Native)
  // ─────────────────────────────────────────────

  Future<void> setGroupInternet(
    int groupOid,
    bool enable, {
    required String username,
    required String password,
  }) async {
    await postEncryptedToModem(
      '/parental_control.cgi?chg_internet_N',
      'enable=${enable ? 1 : 0}&group_id=$groupOid',
      username: username,
      password: password,
    );
  }

  Future<void> moveDeviceGroup({
    required int deviceOid,
    required int fromGroupOid,
    required int toGroupOid,
    required String username,
    required String password,
  }) async {
    await postEncryptedToModem(
      '/parental_control.cgi?move_device_N',
      'move_id=$toGroupOid&device_id=$deviceOid&group_id=$fromGroupOid',
      username: username,
      password: password,
    );
  }

  Future<void> addDeviceToGroup({
    required String mac,
    required int groupOid,
    required String username,
    required String password,
  }) async {
    await postFormToModem(
      '/parental_control.cgi?add_device_N',
      'add_device_mac=${Uri.encodeComponent(mac)}&group_id_device=$groupOid',
      username: username,
      password: password,
    );
  }

  Future<void> setBedtimeScheduleDirect({
    required int groupOid,
    int? existingScheduleOid,
    required String startTime,
    required String endTime,
    required String days,
    required bool enable,
    required String username,
    required String password,
  }) async {
    if (existingScheduleOid != null) {
      await get(
        '/parental_control.cgi?act=del_scd_N&gid=$groupOid&scdId=$existingScheduleOid',
        username: username,
        password: password,
      );
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }

    final payload = 'group_scd_name_input=Bed%20time'
        '&day_of_week=${Uri.encodeComponent(days)}'
        '&group_scd_start_time=${Uri.encodeComponent(startTime)}'
        '&group_scd_end_time=${Uri.encodeComponent(endTime)}'
        '&group_id_scd=$groupOid'
        '&isbed=1'
        '${enable ? '&group_scd_en=on' : ''}';

    await postFormToModem(
      '/parental_control.cgi?add_scd_N',
      payload,
      username: username,
      password: password,
    );
  }

  /// Aktifkan atau nonaktifkan URL Filter pada profil grup tertentu (`/parental_control.cgi?enable_url_N`).
  Future<void> setGroupUrlFilterEnabled(
    int groupOid,
    bool enable, {
    required String username,
    required String password,
  }) async {
    await postEncryptedToModem(
      '/parental_control.cgi?enable_url_N',
      'group_id_url=$groupOid&url_en=${enable ? 1 : 0}',
      username: username,
      password: password,
    );
  }

  Future<void> addBlockedUrl({
    required int groupOid,
    required String url,
    required String username,
    required String password,
  }) async {
    await postFormToModem(
      '/parental_control.cgi?add_url_N',
      'group_url_input=${Uri.encodeComponent(url)}&group_id_url=$groupOid',
      username: username,
      password: password,
    );
    await setGroupUrlFilterEnabled(
      groupOid,
      true,
      username: username,
      password: password,
    );
  }

  Future<void> deleteBlockedUrl({
    required int groupOid,
    required int urlOid,
    required String username,
    required String password,
  }) async {
    await get(
      '/parental_control.cgi?act=del_url_N&gid=$groupOid&urlId=$urlOid',
      username: username,
      password: password,
    );
  }

  /// Buat profil grup baru. Sesuai PWA yang teruji: action `add_group_N`
  /// dengan field `add_group_name`, dikirim terenkripsi (bukan form plaintext).
  Future<void> createParentalGroup({
    required String name,
    required String username,
    required String password,
  }) async {
    await postEncryptedToModem(
      '/parental_control.cgi?add_group_N',
      'add_group_name=${Uri.encodeComponent(name)}',
      username: username,
      password: password,
    );
  }

  /// Baca konfigurasi DHCP & DNS router Nokia dari `/lan_ipv4.cgi`.
  Future<LanIpv4DnsConfig?> getLanIpv4DnsConfig({
    required String username,
    required String password,
  }) async {
    final html = await get(
      '/lan_ipv4.cgi',
      username: username,
      password: password,
    );
    return NokiaParser.parseLanIpv4DnsConfig(html);
  }

  /// Perbarui DNS DHCP router Nokia (`/lan_ipv4.cgi?config`).
  Future<void> updateLanIpv4Dns({
    required String primaryDns,
    required String secondaryDns,
    required String username,
    required String password,
    bool allowReboot = false,
  }) async {
    final html = await get(
      '/lan_ipv4.cgi',
      username: username,
      password: password,
    );
    final cfg = NokiaParser.parseLanIpv4DnsConfig(html);
    final existingDhcp = cfg.formFields['dhcpEnable'];
    final fields = Map<String, String>.from(cfg.formFields)
      ..['firstDns'] = primaryDns
      ..['secondDns'] = secondaryDns
      ..['dhcpEnable'] =
          (existingDhcp != null && existingDhcp.isNotEmpty && existingDhcp != '1')
              ? existingDhcp
              : 'on'
      ..['isReboot_1'] =
          (allowReboot && cfg.requiresRebootOnDnsChange) ? '1' : '0';

    final formStr = fields.entries
        .map(
          (e) =>
              '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}',
        )
        .join('&');

    await postEncryptedToModem(
      '/lan_ipv4.cgi?config',
      formStr,
      username: username,
      password: password,
      csrfSourcePath: '/lan_ipv4.cgi',
    );
  }

  /// Terapkan konfigurasi Wi-Fi langsung ke `/wlan_config.cgi?do_config_glb`.
  /// Membaca nilai form aktif dari modem lalu mengirim payload terenkripsi lengkap.
  Future<void> updateWlanEntryDirect({
    required int id,
    required WifiBand band,
    String? ssid,
    String? psk,
    bool? enable,
    bool? isolation,
    String? channel,
    bool? autoChannel,
    String? securityMode,
    String? encryptionMode,
    required String username,
    required String password,
  }) async {
    final pagePath =
        band == WifiBand.ghz5 ? '/wlan_config.cgi?v=11ac' : '/wlan_config.cgi';
    final html = await get(pagePath, username: username, password: password);
    final raw = NokiaParser.extractWlanRawFields(html, id);
    final parsed = NokiaParser.parseWlanConfig(
      html,
      band,
      decKey: _sessionKeys?.decKeyBytes,
      decIv: _sessionKeys?.decIvBytes,
    );
    final current = parsed.where((w) => w.id == id).firstOrNull;

    final targetSsid = (ssid != null && ssid.trim().isNotEmpty)
        ? ssid.trim()
        : (current?.ssid ?? raw['SSID'] ?? 'Home_WiFi');
    final targetEnable =
        enable != null ? (enable ? '1' : '0') : (raw['Enable'] ?? '1');
    final targetIsolation = isolation != null
        ? (isolation ? '1' : '0')
        : (raw['IsolationEnable'] ?? '0');
    final targetPsk = psk ?? current?.psk;
    final beacon = raw['BeaconType'] ?? '';
    final storedKey = raw['PreSharedKey'] ?? raw['KeyPassphrase'] ?? '';
    final currentlySecured = storedKey.isNotEmpty ||
        (beacon.isNotEmpty && beacon != 'None' && beacon != 'Basic');
    final wantsOpen = securityMode == 'None';
    if ((targetPsk == null || targetPsk.isEmpty) &&
        currentlySecured &&
        !wantsOpen) {
      throw const NokiaSessionException(
        'Password Wi-Fi tidak dapat dibaca dari router. Perubahan dibatalkan agar Wi-Fi tidak berubah menjadi terbuka. Masukkan password Wi-Fi secara manual.',
      );
    }
    final radioOn = (raw['RadioEnabled'] ?? '1') == '1';

    final useAutoCh = autoChannel ?? ((raw['AutoChannelEnable'] ?? '1') == '1');
    final targetChannel = useAutoCh
        ? 'Auto'
        : (channel ?? raw['Channel'] ?? 'Auto');

    final wpaVer = securityMode ?? raw['BeaconType'] ?? '11i';
    final wpaEnc = encryptionMode ?? raw['WPAEncryptionModes'] ?? 'AESEncryption';

    final fields = <String, String>{
      if (radioOn) 'wl_enable': 'on',
      'wl_mode': raw['Standard'] ?? (band == WifiBand.ghz5 ? 'a,n,ac' : 'b,g,n'),
      'wl_NChannelwidth': raw['X_CT_COM_ChannelWidth'] ?? '0',
      'wl_channel': targetChannel,
      'wl_power': raw['TransmitPower'] ?? '100',
      'total_max_user': raw['X_ASB_COM_BaseCfg_GlobalMaxAssoc'] ?? '32',
      'wl_id': '$id',
      'wl_ssid': targetSsid,
      'wl_ssidname': targetSsid,
      'wl_en': targetEnable,
      'wl_broad': raw['SSIDAdvertisementEnabled'] ?? '1',
      'port_mode': raw['X_ASB_COM_routeMode'] ?? '2',
      'wl_isolation': targetIsolation,
      'isReboot': '0',
      'max_user': raw['X_ASB_COM_VirtualIfCfg_MaxAssoc'] ?? '32',
      'wl_encryptmode': (targetPsk != null && targetPsk.isNotEmpty)
          ? 'Private'
          : 'None',
      if (targetPsk != null && targetPsk.isNotEmpty) ...{
        'wl_wpaver': wpaVer == 'None' ? '11i' : wpaVer,
        'wpaenc': wpaEnc == 'None' ? 'AESEncryption' : wpaEnc,
        'wpaKey': targetPsk,
      },
      'wl_wps': raw['WPSEnable'] ?? '0',
      'wl_wpsmode': raw['WPSMode'] ?? 'pbc',
    };

    final formStr = fields.entries
        .map(
          (e) =>
              '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}',
        )
        .join('&');

    await postEncryptedToModem(
      '/wlan_config.cgi?do_config_glb',
      formStr,
      username: username,
      password: password,
      csrfSourcePath: pagePath,
    );
  }

  /// Reboot router resmi Nokia G-1425G-B via `/reboot.cgi?reboot`.
  Future<void> rebootDirect({
    required String username,
    required String password,
  }) async {
    await postEncryptedToModem(
      '/reboot.cgi?reboot',
      'data',
      username: username,
      password: password,
      csrfSourcePath: '/reboot.cgi',
    );
  }

  String _appendCsrf(String data, String? csrfToken) {
    var clean = data
        .replaceAll(RegExp(r'(^|&)csrf_token=[^&]*'), '')
        .replaceFirst(RegExp(r'^&'), '');
    if (csrfToken != null && csrfToken.isNotEmpty) {
      clean = clean.isEmpty
          ? 'csrf_token=$csrfToken'
          : '$clean&csrf_token=$csrfToken';
    }
    return clean;
  }

  void _assertModemAccepted(String body) {
    if (body.isEmpty || body.contains('<html')) return;
    if (RegExp(r'\b(error|failed|can not|not allow|invalid|exist)\b',
            caseSensitive: false)
        .hasMatch(body)) {
      final snippet = body.length > 150 ? body.substring(0, 150) : body;
      throw NokiaSessionException('Modem menolak perubahan: $snippet');
    }
  }

  // ─────────────────────────────────────────────
  // INTERNAL
  // ─────────────────────────────────────────────

  Future<_LoginParams> _fetchLoginParams() async {
    final res = await _rawRequest(path: '/', method: 'GET');
    final html = res.body;

    final nonceMatch = RegExp(r'var nonce\s*=\s*"([^"]+)"').firstMatch(html);
    final tokenMatch = RegExp(r'var token\s*=\s*"([^"]+)"').firstMatch(html);
    final pubkeyMatch = RegExp(r"var pubkey\s*=\s*'([^']+)'").firstMatch(html);

    if (nonceMatch == null || tokenMatch == null || pubkeyMatch == null) {
      throw const NokiaParseException(
        'Gagal mengambil parameter login (nonce/token/pubkey) dari halaman router.',
      );
    }

    final pubkey = pubkeyMatch.group(1)!
        .replaceAll(r'\\n', '\n')
        .replaceAll(r'\n', '\n')
        .replaceAll(r'\', '');

    return _LoginParams(
      nonce: nonceMatch.group(1)!,
      csrfToken: tokenMatch.group(1)!,
      pubkey: pubkey,
    );
  }

  Future<_RawResponse> _rawRequest({
    required String path,
    required String method,
    Map<String, String>? headers,
    String? body,
  }) async {
    return _queue.add(() async {
      final uri = Uri.parse('http://$host:$port$path');
      final req = http.Request(method, uri);
      if (headers != null) req.headers.addAll(headers);
      if (body != null) req.body = body;

      final streamed = await _httpClient.send(req);
      final bytes = await streamed.stream.toBytes();
      // Gunakan utf8.decode langsung dari stream bytes untuk menghindari crash parser MediaType
      // saat router Nokia mengembalikan Content-Type dengan trailing semicolon ('text/html;charset=UTF-8;')
      final bodyStr = utf8.decode(bytes, allowMalformed: true);
      return _RawResponse(
        statusCode: streamed.statusCode,
        headers: streamed.headers,
        body: bodyStr,
      );
    });
  }

  Map<String, String> _sessionHeaders(String path) => {
        'Cookie': _cookieStr,
        'X-SID': _sid ?? '',
        'Referer': path.startsWith('/') ? 'http://$host$path' : 'http://$host/',
      };

  /// Ukur latensi langsung (ms) ke router gateway lewat HTTP GET `/`.
  Future<int?> measureRouterLatencyMs() async {
    final sw = Stopwatch()..start();
    try {
      await _rawRequest(path: '/', method: 'GET');
      sw.stop();
      return sw.elapsedMilliseconds;
    } catch (_) {
      return null;
    }
  }

  String _decryptBody(String body) {
    if (_sessionKeys == null || body.isEmpty) return body;

    // Jika body terlihat seperti HTML biasa, langsung kembalikan
    final trimmed = body.trimLeft();
    if (trimmed.startsWith('<') || trimmed.startsWith('{')) return body;

    return NokiaCrypto.aesDecrypt(
      _sessionKeys!.decKeyBytes,
      _sessionKeys!.decIvBytes,
      body,
    );
  }

  String _buildCookieHeader(String setCookieRaw, String sid) {
    // Ambil nama=nilai dari tiap cookie (buang atribut Path, HttpOnly, dll.)
    final parts = setCookieRaw
        .split(',')
        .map((c) => c.split(';').first.trim())
        .where((c) => c.isNotEmpty)
        .toList();

    var cookieStr = parts.join('; ');

    // Pastikan sid ada dan benar (seperti nokia_client.js)
    if (!cookieStr.contains('sid=') || !cookieStr.contains(sid)) {
      cookieStr = 'sid=$sid${cookieStr.isNotEmpty ? '; $cookieStr' : ''}';
    }

    return cookieStr;
  }

  void dispose() {
    _httpClient.close();
  }
}

// ─────────────────────────────────────────────
// Data classes & exceptions
// ─────────────────────────────────────────────

class _LoginParams {
  final String nonce;
  final String csrfToken;
  final String pubkey;
  const _LoginParams({
    required this.nonce,
    required this.csrfToken,
    required this.pubkey,
  });
}

class NokiaLoginException implements Exception {
  final String message;
  final int? statusCode;
  const NokiaLoginException(this.message, [this.statusCode]);
  @override
  String toString() => 'NokiaLoginException: $message';
}

class NokiaParseException implements Exception {
  final String message;
  const NokiaParseException(this.message);
  @override
  String toString() => 'NokiaParseException: $message';
}

class NokiaSessionException implements Exception {
  final String message;
  const NokiaSessionException(this.message);
  @override
  String toString() => 'NokiaSessionException: $message';
}

class _RawResponse {
  final int statusCode;
  final Map<String, String> headers;
  final String body;

  const _RawResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
  });
}
