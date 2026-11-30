import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

import '../../core/constants/app_constants.dart';
import '../../models/service_schedule.dart';

/// Klien untuk berkomunikasi dengan Layanan Pendamping Node.js (`home-server`).
///
/// Mendukung pemilihan otomatis antara:
/// - Jaringan LAN rumah (`AppConstants.companionLanHost:8090`)
/// - Jaringan privat Tailscale (`AppConstants.companionTailscaleHost:8090`)
///
/// Sesuai PRD §4 & Spesifikasi §4:
/// Jika di luar jangkauan (HTTP 403 atau timeout), antarmuka menampilkan
/// status "layanan pendamping di luar jangkauan", bukan error generik.
class CompanionClient {
  final http.Client _httpClient;
  String _activeBaseUrl;
  String _activeAdGuardBaseUrl;
  bool _hasCompanion8090 = false;
  bool get hasCompanion8090 => _hasCompanion8090;
  bool _adGuardAuthRequired = false;
  bool get adGuardAuthRequired => _adGuardAuthRequired;
  Future<void> _rulesLock = Future.value();
  CompanionHealthResult? _cachedHealth;
  DateTime? _lastHealthCheck;
  static const Duration _healthCacheTtl = Duration(seconds: 60);

  static const List<String> _vpnBlockRules = [
    '||cloudflareclient.com^',
    '||warp.plus^',
    '||nordvpn.com^',
    '||nordsec.com^',
    '||expressvpn.com^',
    '||surfshark.com^',
    '||psiphon.ca^',
    '||psiphon3.com^',
    '||protonvpn.com^',
    '||mullvad.net^',
    '||cyberghostvpn.com^',
    '||turbovpn.com^',
    '||tunnelbear.com^',
    '||hotspotshield.com^',
    '||windscribe.com^',
  ];

  static final List<RegExp> _vpnSignatures = [
    RegExp(r'cloudflareclient\.com', caseSensitive: false),
    RegExp(r'warp\.plus', caseSensitive: false),
    RegExp(r'1\.1\.1\.1', caseSensitive: false),
    RegExp(r'nordvpn|nordsec', caseSensitive: false),
    RegExp(r'expressvpn|surfshark', caseSensitive: false),
    RegExp(r'psiphon|protonvpn|mullvad', caseSensitive: false),
    RegExp(r'cyberghost|turbovpn|tunnelbear', caseSensitive: false),
    RegExp(r'hotspotshield|windscribe', caseSensitive: false),
    RegExp(r'tailscale|zerotier|adguard-vpn|openvpn|wireguard', caseSensitive: false),
  ];

  static final List<Map<String, dynamic>> _appSignatures = [
    {'match': RegExp(r'youtube|googlevideo|ytimg', caseSensitive: false), 'name': 'YouTube', 'type': 'Video'},
    {'match': RegExp(r'tiktok|byteoversea|musical\.ly|ibytedtos|tiktokv', caseSensitive: false), 'name': 'TikTok', 'type': 'Sosial'},
    {'match': RegExp(r'instagram|cdninstagram', caseSensitive: false), 'name': 'Instagram', 'type': 'Sosial'},
    {'match': RegExp(r'whatsapp|wa\.me', caseSensitive: false), 'name': 'WhatsApp', 'type': 'Chat'},
    {'match': RegExp(r'facebook|fbcdn|meta\.com|fbsbx', caseSensitive: false), 'name': 'Facebook', 'type': 'Sosial'},
    {'match': RegExp(r'twitter|x\.com|twimg', caseSensitive: false), 'name': 'X / Twitter', 'type': 'Sosial'},
    {'match': RegExp(r'netflix|nflxvideo|nflximg', caseSensitive: false), 'name': 'Netflix', 'type': 'Streaming'},
    {'match': RegExp(r'spotify|scdn\.co', caseSensitive: false), 'name': 'Spotify', 'type': 'Musik'},
    {'match': RegExp(r'roblox|rbxcdn', caseSensitive: false), 'name': 'Roblox', 'type': 'Game'},
    {'match': RegExp(r'freefire|garena', caseSensitive: false), 'name': 'Free Fire / Garena', 'type': 'Game'},
    {'match': RegExp(r'mobilelegends|moonton', caseSensitive: false), 'name': 'Mobile Legends', 'type': 'Game'},
    {'match': RegExp(r'discord|discordapp', caseSensitive: false), 'name': 'Discord', 'type': 'Chat'},
    {'match': RegExp(r'telegram|t\.me', caseSensitive: false), 'name': 'Telegram', 'type': 'Chat'},
    {'match': RegExp(r'shopee', caseSensitive: false), 'name': 'Shopee', 'type': 'Belanja'},
    {'match': RegExp(r'tokopedia', caseSensitive: false), 'name': 'Tokopedia', 'type': 'Belanja'},
    {'match': RegExp(r'openai|chatgpt', caseSensitive: false), 'name': 'ChatGPT / OpenAI', 'type': 'AI'},
    {'match': RegExp(r'google|gstatic|googleapis', caseSensitive: false), 'name': 'Google Search & Services', 'type': 'Web'},
  ];

  CompanionClient({http.Client? httpClient})
      : _httpClient = httpClient ?? http.Client(),
        _activeBaseUrl =
            'http://${AppConstants.companionLanHost}:${AppConstants.companionPort}',
        _activeAdGuardBaseUrl =
            'http://${AppConstants.companionLanHost}:${AppConstants.adGuardPort}';

  String get activeBaseUrl => _activeBaseUrl;
  String get activeAdGuardBaseUrl => _activeAdGuardBaseUrl;

  /// Memeriksa ketersediaan layanan dan mendeteksi host terbaik (LAN vs Tailscale),
  /// dengan fallback langsung ke AdGuard Home API (port 3000) bila port 8090 bukan nokia_service.
  Future<CompanionHealthResult> checkHealth({bool force = false}) async {
    final now = DateTime.now();
    if (!force &&
        _cachedHealth != null &&
        _lastHealthCheck != null &&
        now.difference(_lastHealthCheck!) < _healthCacheTtl) {
      return _cachedHealth!;
    }

    _hasCompanion8090 = false;
    _adGuardAuthRequired = false;

    // 1. Coba Layanan Node.js nokia_service di port 8090 (LAN & Tailscale)
    final lanUrl =
        'http://${AppConstants.companionLanHost}:${AppConstants.companionPort}';
    final lanHealth = await _probeHealth(lanUrl);
    if (lanHealth.isAvailable) {
      _activeBaseUrl = lanUrl;
      _hasCompanion8090 = true;
      _activeAdGuardBaseUrl =
          'http://${AppConstants.companionLanHost}:${AppConstants.adGuardPort}';
      _cachedHealth = lanHealth;
      _lastHealthCheck = now;
      return lanHealth;
    }

    final tsUrl =
        'https://${AppConstants.companionTailscaleHost}:${AppConstants.companionPort}';
    final tsHealth = await _probeHealth(tsUrl);
    if (tsHealth.isAvailable) {
      _activeBaseUrl = tsUrl;
      _hasCompanion8090 = true;
      _activeAdGuardBaseUrl =
          'http://${AppConstants.companionTailscaleIp}:${AppConstants.adGuardPort}';
      _cachedHealth = tsHealth;
      _lastHealthCheck = now;
      return tsHealth;
    }

    // 2. Fallback langsung ke AdGuard Home REST API (port 3000) di home-server
    final aghLan =
        'http://${AppConstants.companionLanHost}:${AppConstants.adGuardPort}';
    final aghLanRes = await _probeAdGuardStatus(aghLan, 'lan');
    if (aghLanRes.isAvailable) {
      _activeAdGuardBaseUrl = aghLan;
      _cachedHealth = aghLanRes;
      _lastHealthCheck = now;
      return aghLanRes;
    }

    final aghTs =
        'http://${AppConstants.companionTailscaleIp}:${AppConstants.adGuardPort}';
    final aghTsRes = await _probeAdGuardStatus(aghTs, 'tailscale');
    if (aghTsRes.isAvailable) {
      _activeAdGuardBaseUrl = aghTs;
      _cachedHealth = aghTsRes;
      _lastHealthCheck = now;
      return aghTsRes;
    }

    final unreachable = _adGuardAuthRequired
        ? const CompanionHealthResult(
            isAvailable: false,
            connectionType: 'auth_required',
            error: 'AdGuard Home memerlukan autentikasi (HTTP 401/403).',
          )
        : const CompanionHealthResult(
            isAvailable: false,
            connectionType: 'unreachable',
            error:
                'Layanan pendamping & AdGuard Home tidak terjangkau (PC rumah mati atau di luar jaringan)',
          );
    _cachedHealth = unreachable;
    _lastHealthCheck = now;
    return unreachable;
  }

  Future<CompanionHealthResult> _probeAdGuardStatus(
    String baseUrl,
    String connectionType, {
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    try {
      final res = await _httpClient
          .get(Uri.parse('$baseUrl/control/status'))
          .timeout(timeout);
      if (res.statusCode == 200) {
        _adGuardAuthRequired = false;
        final data = json.decode(res.body);
        if (data is Map<String, dynamic> &&
            (data['running'] == true || data['version'] != null)) {
          return CompanionHealthResult(
            isAvailable: true,
            connectionType: connectionType,
          );
        }
      } else if (res.statusCode == 401 || res.statusCode == 403) {
        _adGuardAuthRequired = true;
      }
    } catch (_) {}
    return const CompanionHealthResult(
      isAvailable: false,
      connectionType: 'timeout',
    );
  }

  /// Ambil snapshot gabungan router (WAN, devices, stats, Wi-Fi) dalam 1× request JSON
  /// bila layanan pendamping `home-server` menyediakan endpoint `/api/snapshot`.
  Future<Map<String, dynamic>?> getRouterSnapshot() async {
    if (!_hasCompanion8090) return null;
    try {
      final res = await _httpClient
          .get(Uri.parse('$_activeBaseUrl/api/snapshot'))
          .timeout(const Duration(milliseconds: 2500));
      if (res.statusCode == 200) {
        final decoded = json.decode(res.body);
        if (decoded is Map<String, dynamic>) return decoded;
      }
    } catch (_) {}
    return null;
  }

  Future<CompanionHealthResult> _probeHealth(
    String baseUrl, {
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    try {
      final res = await _httpClient
          .get(Uri.parse('$baseUrl/api/health'))
          .timeout(timeout);

      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        // Validasi ketat: hanya anggap nokia_service.js jika mengandung 'ok: true' atau 'connection'
        if (data is Map<String, dynamic> &&
            (data['ok'] == true || data['connection'] != null)) {
          return CompanionHealthResult(
            isAvailable: true,
            connectionType: data['connection'] ?? 'local',
            clientIp: data['clientIp'],
          );
        }
      } else if (res.statusCode == 403) {
        return const CompanionHealthResult(
          isAvailable: false,
          connectionType: 'forbidden',
          error: 'Akses ditolak: IP Anda tidak terdaftar di Tailscale / LAN layanan.',
        );
      }
    } catch (_) {}

    return const CompanionHealthResult(isAvailable: false, connectionType: 'timeout');
  }

  // ─────────────────────────────────────────────
  // Parental Control & Jeda Internet (Fase 2)
  // ─────────────────────────────────────────────

  /// Jeda atau lanjutkan internet untuk satu grup (PRD §F6).
  Future<bool> setGroupInternetAccess({
    required int groupId,
    required bool enableInternet,
  }) async {
    try {
      final res = await _httpClient
          .post(
            Uri.parse('$_activeBaseUrl/api/action/internet'),
            headers: {'Content-Type': 'application/json'},
            body: json.encode({
              'groupId': groupId,
              'enable': enableInternet ? 1 : 0,
            }),
          )
          .timeout(AppConstants.companionRequestTimeout);
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Ambil data lengkap parental control (grup & perangkat) dari router lewat layanan.
  Future<Map<String, dynamic>?> getParentalData({bool force = false}) async {
    try {
      final uri = Uri.parse('$_activeBaseUrl/api/data${force ? '?force=1' : ''}');
      final res = await _httpClient
          .get(uri)
          .timeout(AppConstants.companionRequestTimeout);
      if (res.statusCode == 200) {
        return json.decode(res.body);
      }
    } catch (_) {}
    return null;
  }

  /// Membaca batas durasi harian aktif dari DurationLimitManager.
  Future<Map<String, dynamic>?> getLimits() async {
    try {
      final res = await _httpClient
          .get(Uri.parse('$_activeBaseUrl/api/limits'))
          .timeout(AppConstants.companionRequestTimeout);
      if (res.statusCode == 200) {
        return json.decode(res.body);
      }
    } catch (_) {}
    return null;
  }

  /// Memasang batas durasi harian untuk perangkat.
  Future<bool> setDurationLimit({
    required String mac,
    required int minutes,
  }) async {
    try {
      final res = await _httpClient
          .post(
            Uri.parse('$_activeBaseUrl/api/action/limit-set'),
            headers: {'Content-Type': 'application/json'},
            body: json.encode({
              'mac': mac.toLowerCase().trim(),
              'minutes': minutes,
            }),
          )
          .timeout(AppConstants.companionRequestTimeout);
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Membatalkan batas durasi harian untuk perangkat.
  Future<bool> cancelDurationLimit({required String mac}) async {
    try {
      final res = await _httpClient
          .post(
            Uri.parse('$_activeBaseUrl/api/action/limit-cancel'),
            headers: {'Content-Type': 'application/json'},
            body: json.encode({'mac': mac.toLowerCase().trim()}),
          )
          .timeout(AppConstants.companionRequestTimeout);
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Memasang atau memperbarui Jadwal Tidur (Bedtime Schedule) pada grup (PRD §F6).
  Future<bool> setSchedule({
    required int groupId,
    required String startTime,
    required String endTime,
    required String days,
    required bool enable,
    String name = 'Bed time',
  }) async {
    try {
      final res = await _httpClient
          .post(
            Uri.parse('$_activeBaseUrl/api/action/schedule'),
            headers: {'Content-Type': 'application/json'},
            body: json.encode({
              'groupId': groupId,
              'name': name,
              'startTime': startTime,
              'endTime': endTime,
              'days': days,
              'enable': enable ? 1 : 0,
            }),
          )
          .timeout(AppConstants.companionRequestTimeout);
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Memindahkan perangkat antar grup parental control.
  Future<bool> moveDevice({
    required int deviceOid,
    required int fromGroupOid,
    required int toGroupOid,
  }) async {
    try {
      final res = await _httpClient
          .post(
            Uri.parse('$_activeBaseUrl/api/action/device-move'),
            headers: {'Content-Type': 'application/json'},
            body: json.encode({
              'deviceOid': deviceOid,
              'fromGroupOid': fromGroupOid,
              'toGroupOid': toGroupOid,
            }),
          )
          .timeout(AppConstants.companionRequestTimeout);
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Mengambil wawasan kueri DNS dan aktivitas aplikasi (port 8090 atau langsung AdGuard port 3000).
  Future<Map<String, dynamic>?> getDnsStats({String? clientIp}) async {
    if (_hasCompanion8090) {
      try {
        final queryParam =
            clientIp != null ? '?ip=${Uri.encodeComponent(clientIp)}' : '';
        final res = await _httpClient
            .get(Uri.parse('$_activeBaseUrl/api/dns-stats$queryParam'))
            .timeout(const Duration(seconds: 3));
        if (res.statusCode == 200) {
          final decoded = json.decode(res.body);
          if (decoded is Map<String, dynamic> &&
              (decoded['topDomains'] is List || decoded['topApps'] is List)) {
            return decoded;
          }
        }
      } catch (_) {}
    }

    // Fallback / Primary langsung ke AdGuard Home REST API (port 3000)
    try {
      final qPath = clientIp != null
          ? '/control/querylog?search=${Uri.encodeComponent(clientIp)}&limit=200'
          : '/control/querylog?limit=300';
      final futures = <Future<Map<String, dynamic>?>>[
        _getAdGuardJson(qPath),
        if (clientIp == null) _getAdGuardJson('/control/stats'),
      ];
      final results = await Future.wait(futures);
      final queryLogData = results[0];
      final statsData = results.length > 1 ? results[1] : null;
      if (queryLogData == null && statsData == null) return null;

      return aggregateAdGuardDns(
        statsData: statsData,
        queryLogData: queryLogData,
        clientIp: clientIp,
      );
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>?> _getAdGuardJson(String path) async {
    try {
      final res = await _httpClient
          .get(Uri.parse('$_activeAdGuardBaseUrl$path'))
          .timeout(const Duration(seconds: 3));
      if (res.statusCode == 200) {
        _adGuardAuthRequired = false;
        final decoded = json.decode(res.body);
        if (decoded is Map<String, dynamic>) return decoded;
      } else if (res.statusCode == 401 || res.statusCode == 403) {
        _adGuardAuthRequired = true;
      }
    } catch (_) {}
    return null;
  }

  /// Agregasi real-time query log & stats dari AdGuard Home menjadi `topDomains` dan `topApps`.
  static Map<String, dynamic> aggregateAdGuardDns({
    Map<String, dynamic>? statsData,
    Map<String, dynamic>? queryLogData,
    String? clientIp,
  }) {
    final domainCounts = <String, int>{};
    final domainLastSeen = <String, String>{};
    final domainBlocked = <String, bool>{};
    final appCounts = <String, Map<String, dynamic>>{};

    final logItems = queryLogData?['data'];
    if (logItems is List) {
      for (final item in logItems) {
        if (item is! Map) continue;
        final q = item['question'];
        final rawName = q is Map ? (q['name']?.toString() ?? '') : '';
        final qName = rawName.toLowerCase().trim();
        if (qName.isEmpty ||
            qName.endsWith('.in-addr.arpa') ||
            qName.endsWith('.ip6.arpa') ||
            qName == 'localhost' ||
            qName.endsWith('.local')) {
          continue;
        }

        domainCounts[qName] = (domainCounts[qName] ?? 0) + 1;
        final timeStr = item['time']?.toString();
        if (timeStr != null && !domainLastSeen.containsKey(qName)) {
          domainLastSeen[qName] = timeStr;
        }
        final reason = item['reason']?.toString() ?? '';
        if (reason == 'FilteredBlackList' || reason == 'FilteredBlockedService') {
          domainBlocked[qName] = true;
        }

        for (final sig in _appSignatures) {
          final rx = sig['match'] as RegExp;
          if (rx.hasMatch(qName)) {
            final appName = sig['name'] as String;
            final entry = appCounts.putIfAbsent(
              appName,
              () => {
                'name': appName,
                'type': sig['type'],
                'count': 0,
              },
            );
            entry['count'] = (entry['count'] as int) + 1;
            break;
          }
        }
      }
    }

    // Gabungkan dengan statistik agregat global AdGuard bila mode Global
    if (clientIp == null && statsData != null) {
      final rawTop = statsData['top_queried_domains'];
      if (rawTop is List) {
        for (final entry in rawTop) {
          if (entry is! Map || entry.isEmpty) continue;
          final domain = entry.keys.first.toString().toLowerCase().trim();
          final count = (entry.values.first as num?)?.toInt() ?? 0;
          if (domain.isEmpty ||
              domain.endsWith('.in-addr.arpa') ||
              domain == 'localhost' ||
              domain.endsWith('.local')) {
            continue;
          }
          final existing = domainCounts[domain] ?? 0;
          if (count > existing) {
            domainCounts[domain] = count;
          }
          for (final sig in _appSignatures) {
            final rx = sig['match'] as RegExp;
            if (rx.hasMatch(domain)) {
              final appName = sig['name'] as String;
              final appEntry = appCounts.putIfAbsent(
                appName,
                () => {
                  'name': appName,
                  'type': sig['type'],
                  'count': 0,
                },
              );
              if (count > (appEntry['count'] as int)) {
                appEntry['count'] = count;
              }
              break;
            }
          }
        }
      }
    }

    final sortedDomains = domainCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topDomains = sortedDomains.take(25).map((e) {
      final lastSeen = domainLastSeen[e.key];
      return {
        'domain': e.key,
        'count': e.value,
        'lastSeen': ?lastSeen,
        'blockedByAdGuard': domainBlocked[e.key] == true,
      };
    }).toList();

    final sortedApps = appCounts.values.toList()
      ..sort((a, b) => (b['count'] as int).compareTo(a['count'] as int));
    final topApps = sortedApps.take(10).toList();

    return {
      'available': true,
      'clientIp': clientIp ?? 'Semua Perangkat',
      'topDomains': topDomains,
      'topApps': topApps,
    };
  }

  /// Baca daftar domain yang diblokir user di AdGuard Home (`/control/filtering/status`).
  Future<Set<String>> getAdGuardBlockedDomains({String? clientIp}) async {
    try {
      final status = await _getAdGuardJson('/control/filtering/status');
      final rules = status?['user_rules'];
      if (rules is! List) return const {};
      final domains = <String>{};
      final globalRx = RegExp(r'^\|\|([a-z0-9.-]+)\^$', caseSensitive: false);
      final clientRx = RegExp(
        r'''^\|\|([a-z0-9.-]+)\^\$client=['"]?([^'"]+)['"]?$''',
        caseSensitive: false,
      );
      final targetIp = clientIp?.trim();

      for (final r in rules) {
        final raw = r.toString().trim();
        final gm = globalRx.firstMatch(raw);
        if (gm != null) {
          final dom = gm.group(1)!.toLowerCase();
          if (!_vpnBlockRules.contains('||$dom^')) {
            domains.add(dom);
          }
          continue;
        }
        if (targetIp != null && targetIp.isNotEmpty) {
          final cm = clientRx.firstMatch(raw);
          if (cm != null && cm.group(2)!.trim() == targetIp) {
            final dom = cm.group(1)!.toLowerCase();
            if (!_vpnBlockRules.contains('||$dom^')) {
              domains.add(dom);
            }
          }
        }
      }
      return domains;
    } catch (_) {
      return const {};
    }
  }

  static const List<String> lunarClientDomains = [
    'lunarclient.com',
    'lunarclient.gg',
    'moonsworth.com',
  ];

  /// Serialized read-modify-write helper for AdGuard `user_rules`.
  /// Aborts without POSTing if `/control/filtering/status` fails or lacks a list.
  Future<bool> _mutateAdGuardUserRules(
    List<String> Function(List<String> current) mutate,
  ) async {
    final prev = _rulesLock;
    final completer = Completer<void>();
    _rulesLock = completer.future;
    await prev;
    try {
      final status = await _getAdGuardJson('/control/filtering/status');
      final rawRules = status?['user_rules'];
      if (status == null || rawRules is! List) {
        return false;
      }
      final rules = mutate(rawRules.map((e) => e.toString()).toList());
      final res = await _httpClient
          .post(
            Uri.parse('$_activeAdGuardBaseUrl/control/filtering/set_rules'),
            headers: {'Content-Type': 'application/json'},
            body: json.encode({'rules': rules}),
          )
          .timeout(const Duration(seconds: 3));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      completer.complete();
    }
  }

  /// Tambah atau hapus aturan blokir domain (`||domain^` atau per IP `$client='ip'`) di AdGuard Home port 3000.
  Future<bool> setAdGuardDomainBlocked({
    required String domain,
    required bool blocked,
    String? clientIp,
  }) async {
    var clean = domain.trim().toLowerCase();
    clean = clean.replaceFirst(RegExp(r'^https?://'), '').split('/').first;
    if (clean.startsWith('www.')) clean = clean.substring(4);
    if (clean.isEmpty) return false;

    final ip = clientIp?.trim();
    final rule = (ip != null && ip.isNotEmpty)
        ? "||$clean^\$client='$ip'"
        : '||$clean^';
    return _mutateAdGuardUserRules((rules) {
      if (blocked) {
        if (!rules.contains(rule)) rules.add(rule);
      } else {
        rules.removeWhere((r) => r.trim().toLowerCase() == rule.toLowerCase());
      }
      return rules;
    });
  }

  /// Cek apakah paket domain Lunar Client aktif diblokir (global atau per IP).
  Future<bool> isLunarClientBlocked({String? clientIp}) async {
    try {
      final status = await _getAdGuardJson('/control/filtering/status');
      final rawRules = status?['user_rules'];
      if (rawRules is! List) return false;
      final rulesLower =
          rawRules.map((e) => e.toString().trim().toLowerCase()).toSet();
      final ip = clientIp?.trim();
      return lunarClientDomains.every((d) {
        final targetRule = (ip != null && ip.isNotEmpty)
            ? "||$d^\$client='$ip'"
            : '||$d^';
        return rulesLower.contains(targetRule.toLowerCase()) ||
            rulesLower.contains('||$d^');
      });
    } catch (_) {
      return false;
    }
  }

  /// Blokir/buka paket domain Lunar Client sekaligus dalam 1× update rules AdGuard Home.
  Future<bool> setLunarClientBlocked({
    required bool blocked,
    String? clientIp,
  }) async {
    final ip = clientIp?.trim();
    return _mutateAdGuardUserRules((rules) {
      for (final d in lunarClientDomains) {
        final rule = (ip != null && ip.isNotEmpty)
            ? "||$d^\$client='$ip'"
            : '||$d^';
        if (blocked) {
          if (!rules.any((r) => r.trim().toLowerCase() == rule.toLowerCase())) {
            rules.add(rule);
          }
        } else {
          rules.removeWhere((r) => r.trim().toLowerCase() == rule.toLowerCase());
        }
      }
      return rules;
    });
  }

  // ─────────────────────────────────────────────
  // Scheduled Blocked Services (AdGuard Home v0.107)
  // ─────────────────────────────────────────────

  /// Ambil daftar lengkap 139+ aplikasi/layanan native AdGuard Home.
  Future<List<AdGuardServiceItem>> getAllAdGuardServices() async {
    try {
      final res = await _getAdGuardJson('/control/blocked_services/all');
      final list = res?['blocked_services'];
      if (list is! List) return const [];
      return list
          .whereType<Map>()
          .map((e) => AdGuardServiceItem.fromJson(Map<String, dynamic>.from(e)))
          .where((s) => s.id.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Ambil konfigurasi jadwal blokir aplikasi Global AdGuard Home.
  Future<ServiceScheduleConfig?> getGlobalServiceSchedule() async {
    try {
      final results = await Future.wait<dynamic>([
        _getAdGuardJson('/control/blocked_services/get'),
        isLunarClientBlocked(),
      ]);
      final data = results[0] as Map<String, dynamic>?;
      final lunarBlocked = results[1] as bool;
      if (data == null) return null;

      final idsRaw = data['ids'];
      final ids = idsRaw is List
          ? idsRaw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
          : <String>[];
      final schedMap = data['schedule'] is Map
          ? Map<String, dynamic>.from(data['schedule'] as Map)
          : null;
      final schedule = schedMap != null && schedMap.length > 1
          ? ServiceBlockSchedule.fromAdGuardJson(schedMap)
          : ServiceBlockSchedule.alwaysBlocked();
      return ServiceScheduleConfig(
        serviceIds: ids,
        schedule: schedule,
        lunarClientBlocked: lunarBlocked,
      );
    } catch (_) {
      return null;
    }
  }

  /// Simpan jadwal blokir aplikasi Global ke AdGuard Home (`PUT /control/blocked_services/update`).
  Future<bool> updateGlobalServiceSchedule({
    required List<String> serviceIds,
    required ServiceBlockSchedule schedule,
  }) async {
    try {
      final res = await _httpClient
          .put(
            Uri.parse('$_activeAdGuardBaseUrl/control/blocked_services/update'),
            headers: {'Content-Type': 'application/json'},
            body: json.encode({
              'ids': serviceIds,
              'schedule': schedule.toAdGuardJson(),
            }),
          )
          .timeout(const Duration(seconds: 4));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Map<String, dynamic>? _findMatchingClient(
    Map<String, dynamic>? clientsPayload,
    String clientIp,
    String? clientMac,
  ) {
    final rawClients = clientsPayload?['clients'];
    if (rawClients is! List) return null;
    final cleanIp = clientIp.trim().toLowerCase();
    final cleanMac = clientMac?.trim().toLowerCase();
    for (final c in rawClients) {
      if (c is! Map) continue;
      final ids = (c['ids'] as List?)
              ?.map((e) => e.toString().trim().toLowerCase())
              .toSet() ??
          const <String>{};
      if (ids.contains(cleanIp) ||
          (cleanMac != null && cleanMac.isNotEmpty && ids.contains(cleanMac))) {
        return Map<String, dynamic>.from(c);
      }
    }
    return null;
  }

  /// Ambil konfigurasi jadwal blokir aplikasi khusus 1 perangkat (`/control/clients`).
  Future<ServiceScheduleConfig?> getClientServiceSchedule({
    required String clientIp,
    String? clientMac,
  }) async {
    try {
      final results = await Future.wait<dynamic>([
        _getAdGuardJson('/control/clients'),
        isLunarClientBlocked(clientIp: clientIp),
      ]);
      final clientsPayload = results[0] as Map<String, dynamic>?;
      final lunarBlocked = results[1] as bool;
      if (clientsPayload == null) return null;

      final match = _findMatchingClient(clientsPayload, clientIp, clientMac);
      if (match == null || match['use_global_blocked_services'] != false) {
        return ServiceScheduleConfig(
          serviceIds: const [],
          schedule: ServiceBlockSchedule.weekdaysBlocked(),
          lunarClientBlocked: lunarBlocked,
        );
      }

      final ids = (match['blocked_services'] as List?)
              ?.map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList() ??
          const <String>[];
      final schedMap = match['blocked_services_schedule'] is Map
          ? Map<String, dynamic>.from(match['blocked_services_schedule'] as Map)
          : null;
      return ServiceScheduleConfig(
        serviceIds: ids,
        schedule: ServiceBlockSchedule.fromAdGuardJson(schedMap),
        lunarClientBlocked: lunarBlocked,
      );
    } catch (_) {
      return null;
    }
  }

  /// Tambah atau perbarui jadwal blokir aplikasi khusus 1 perangkat di AdGuard Home.
  Future<bool> updateClientServiceSchedule({
    required String deviceName,
    required String clientIp,
    String? clientMac,
    required List<String> serviceIds,
    required ServiceBlockSchedule schedule,
  }) async {
    try {
      final clientsPayload = await _getAdGuardJson('/control/clients');
      final existing =
          _findMatchingClient(clientsPayload, clientIp, clientMac);

      final ids = <String>{
        clientIp.trim(),
        if (clientMac != null && clientMac.trim().isNotEmpty)
          clientMac.trim().toLowerCase(),
        if (existing != null && existing['ids'] is List)
          ...(existing['ids'] as List).map((e) => e.toString()),
      }.where((e) => e.isNotEmpty).toList();

      final data = <String, dynamic>{
        'name': (existing?['name']?.toString().isNotEmpty ?? false)
            ? existing!['name']
            : (deviceName.trim().isNotEmpty ? deviceName.trim() : clientIp),
        'ids': ids,
        'use_global_settings': existing?['use_global_settings'] ?? true,
        'filtering_enabled': existing?['filtering_enabled'] ?? true,
        'parental_enabled': existing?['parental_enabled'] ?? false,
        'safebrowsing_enabled': existing?['safebrowsing_enabled'] ?? false,
        'safesearch': existing?['safesearch'] ?? {'enabled': false},
        'use_global_blocked_services': false,
        'blocked_services': serviceIds,
        'blocked_services_schedule': schedule.toAdGuardJson(),
        'upstreams': existing?['upstreams'] ?? const <String>[],
        'tags': existing?['tags'] ?? const <String>[],
        'ignore_querylog': existing?['ignore_querylog'] ?? false,
        'ignore_statistics': existing?['ignore_statistics'] ?? false,
      };

      if (existing != null && existing['name'] != null) {
        final res = await _httpClient
            .post(
              Uri.parse('$_activeAdGuardBaseUrl/control/clients/update'),
              headers: {'Content-Type': 'application/json'},
              body: json.encode({'name': existing['name'], 'data': data}),
            )
            .timeout(const Duration(seconds: 4));
        return res.statusCode == 200;
      } else {
        final res = await _httpClient
            .post(
              Uri.parse('$_activeAdGuardBaseUrl/control/clients/add'),
              headers: {'Content-Type': 'application/json'},
              body: json.encode(data),
            )
            .timeout(const Duration(seconds: 4));
        return res.statusCode == 200;
      }
    } catch (_) {
      return false;
    }
  }

  /// Statistik trafik WAN 24×7 dari collector PC pendamping (`/api/stats`):
  /// `{available, today:{in,out}, last7d, last30d, chart24h:[{t,in,out}]}`.
  Future<Map<String, dynamic>?> getTrafficStats() async {
    try {
      final res = await _httpClient
          .get(Uri.parse('$_activeBaseUrl/api/stats'))
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final decoded = json.decode(res.body);
        if (decoded is Map<String, dynamic>) return decoded;
      }
    } catch (_) {}
    return null;
  }

  /// Jeda atau lanjutkan internet untuk perangkat tertentu berdasarkan MAC.
  Future<bool> toggleDevicePause({
    required String mac,
    required bool shouldPause,
  }) async {
    try {
      final res = await _httpClient
          .post(
            Uri.parse('$_activeBaseUrl/api/action/device-toggle-pause'),
            headers: {'Content-Type': 'application/json'},
            body: json.encode({
              'mac': mac,
              'paused': shouldPause,
            }),
          )
          .timeout(AppConstants.companionRequestTimeout);
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // ─────────────────────────────────────────────
  // Anti-VPN & DNS Stats (AdGuard Home)
  // ─────────────────────────────────────────────

  /// Ambil status deteksi VPN dari AdGuard Home query log (port 8090 atau langsung port 3000).
  Future<Map<String, dynamic>?> getVpnStatus() async {
    if (_hasCompanion8090) {
      try {
        final res = await _httpClient
            .get(Uri.parse('$_activeBaseUrl/api/vpn-status'))
            .timeout(const Duration(seconds: 3));
        if (res.statusCode == 200) {
          final decoded = json.decode(res.body);
          if (decoded is Map<String, dynamic> && decoded.containsKey('enabled')) {
            return decoded;
          }
        }
      } catch (_) {}
    }

    try {
      final results = await Future.wait([
        _getAdGuardJson('/control/filtering/status'),
        _getAdGuardJson('/control/querylog?limit=250'),
      ]);
      final filterStatus = results[0];
      final queryLog = results[1];
      if (filterStatus == null && queryLog == null) return null;

      final currentRules =
          (filterStatus?['user_rules'] as List?)?.map((e) => e.toString()).toList() ??
              [];
      final enabled = _vpnBlockRules.any((r) => currentRules.contains(r));

      final activeVpnClients = <String, dynamic>{};
      final logItems = queryLog?['data'];
      if (logItems is List) {
        for (final item in logItems) {
          if (item is! Map) continue;
          final q = item['question'];
          final qName = q is Map ? (q['name']?.toString().toLowerCase() ?? '') : '';
          final client = item['client']?.toString() ?? '';
          if (qName.isEmpty || client.isEmpty) continue;
          if (_vpnSignatures.any((rx) => rx.hasMatch(qName))) {
            activeVpnClients[client] = {
              'detectedDomain': qName,
              'lastSeen': item['time'],
              'status': item['reason'] == 'FilteredBlackList' ? 'blocked' : 'active',
            };
          }
        }
      }

      return {
        'enabled': enabled,
        'vpnClients': activeVpnClients,
      };
    } catch (_) {}
    return null;
  }

  /// Toggle pemblokiran domain-domain VPN komersial (port 8090 atau langsung port 3000).
  Future<bool> setAntiVpnEnabled(bool enable) async {
    if (_hasCompanion8090) {
      try {
        final res = await _httpClient
            .post(
              Uri.parse('$_activeBaseUrl/api/action/anti-vpn-toggle'),
              headers: {'Content-Type': 'application/json'},
              body: json.encode({'enable': enable}),
            )
            .timeout(const Duration(seconds: 3));
        if (res.statusCode == 200) return true;
      } catch (_) {}
    }

    return _mutateAdGuardUserRules((rules) {
      if (enable) {
        for (final r in _vpnBlockRules) {
          if (!rules.contains(r)) rules.add(r);
        }
      } else {
        rules = rules.where((r) => !_vpnBlockRules.contains(r)).toList();
      }
      return rules;
    });
  }

  // ─────────────────────────────────────────────
  // Konfigurasi Wi-Fi (Fase 1 / Fase 2 bridge)
  // ─────────────────────────────────────────────

  /// Menerapkan perubahan SSID / Password via endpoint /api/action/wifi-config.
  Future<Map<String, dynamic>?> updateWifiConfig({
    required int id,
    String? ssid,
    String? psk,
  }) async {
    try {
      final res = await _httpClient
          .post(
            Uri.parse('$_activeBaseUrl/api/action/wifi-config'),
            headers: {'Content-Type': 'application/json'},
            body: json.encode({
              'id': id,
              if (ssid != null && ssid.isNotEmpty) 'ssid': ssid,
              if (psk != null && psk.isNotEmpty) 'psk': psk,
            }),
          )
          .timeout(AppConstants.companionRequestTimeout);
      if (res.statusCode == 200) {
        return json.decode(res.body);
      }
    } catch (_) {}
    return null;
  }

  void dispose() {
    _httpClient.close();
  }
}

class CompanionHealthResult {
  final bool isAvailable;
  final String connectionType;
  final String? clientIp;
  final String? error;

  const CompanionHealthResult({
    required this.isAvailable,
    required this.connectionType,
    this.clientIp,
    this.error,
  });
}
