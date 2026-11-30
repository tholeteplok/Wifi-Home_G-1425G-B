import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/app_constants.dart';
import '../models/device.dart';
import '../models/group.dart';
import '../models/service_schedule.dart';
import 'nokia/nokia_client.dart';
import 'nokia/nokia_parser.dart';
import 'router_provider.dart';
import 'service/companion_client.dart';
import 'storage/secure_storage.dart';

/// MAC server rumah yang diproteksi agar tidak terjeda tanpa sengaja (opsional via `--dart-define`).
bool _isProtectedServerMac(String mac) =>
    AppConstants.protectedServerMac.isNotEmpty &&
    mac.toLowerCase() == AppConstants.protectedServerMac.toLowerCase();

// ─────────────────────────────────────────────
// Provider
// ─────────────────────────────────────────────

final parentalStateProvider =
    StateNotifierProvider<ParentalStateNotifier, ParentalDashboardState>((ref) {
  final companion = ref.watch(companionClientProvider);
  final nokia = ref.watch(nokiaClientProvider);
  final storage = ref.watch(secureStorageProvider);
  return ParentalStateNotifier(
    companion,
    nokiaClient: nokia,
    storage: storage,
  );
});

// ─────────────────────────────────────────────
// State Model
// ─────────────────────────────────────────────

/// Snapshot aktivitas DNS (aplikasi & domain yang diakses), baik global maupun per perangkat.
class DnsActivitySnapshot {
  final List<Map<String, dynamic>> topApps;
  final List<Map<String, dynamic>> topDomains;
  final DateTime? updatedAt;

  const DnsActivitySnapshot({
    this.topApps = const [],
    this.topDomains = const [],
    this.updatedAt,
  });

  bool get isEmpty => topApps.isEmpty && topDomains.isEmpty;

  Map<String, dynamic> toJson() {
    return {
      'topApps': topApps,
      'topDomains': topDomains,
      if (updatedAt != null) 'updatedAtMs': updatedAt!.millisecondsSinceEpoch,
    };
  }

  factory DnsActivitySnapshot.fromJson(Map<String, dynamic> json) {
    final appsRaw = json['topApps'];
    final domainsRaw = json['topDomains'];
    final ms = (json['updatedAtMs'] as num?)?.toInt();
    return DnsActivitySnapshot(
      topApps: appsRaw is List
          ? appsRaw
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : const [],
      topDomains: domainsRaw is List
          ? domainsRaw
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : const [],
      updatedAt: ms != null ? DateTime.fromMillisecondsSinceEpoch(ms) : null,
    );
  }
}

class ParentalDashboardState {
  final bool isRouterOnline;
  final bool isServiceOnline;
  final String serviceConnectionType;
  final bool isLoading;
  final bool isDnsLoading;
  final String? errorMessage;
  final List<DeviceGroup> groups;
  final bool antiVpnEnabled;
  final bool lunarClientBlocked;
  final Map<String, dynamic> vpnClients;
  final List<Map<String, dynamic>> dnsTopApps;
  final List<Map<String, dynamic>> dnsTopDomains;
  final DateTime? dnsUpdatedAt;
  final Map<String, DnsActivitySnapshot> deviceDnsActivity;
  final String? routerPrimaryDns;
  final String? routerSecondaryDns;
  final bool routerDnsRequiresReboot;
  final bool routerDnsLockedByIsp;
  final Set<String> adGuardBlockedDomains;
  final Map<String, dynamic> activeLimits;

  const ParentalDashboardState({
    this.isRouterOnline = false,
    this.isServiceOnline = false,
    this.serviceConnectionType = 'unreachable',
    this.isLoading = false,
    this.isDnsLoading = false,
    this.errorMessage,
    this.groups = const [],
    this.antiVpnEnabled = false,
    this.lunarClientBlocked = false,
    this.vpnClients = const {},
    this.dnsTopApps = const [],
    this.dnsTopDomains = const [],
    this.dnsUpdatedAt,
    this.deviceDnsActivity = const {},
    this.routerPrimaryDns,
    this.routerSecondaryDns,
    this.routerDnsRequiresReboot = false,
    this.routerDnsLockedByIsp = false,
    this.adGuardBlockedDomains = const {},
    this.activeLimits = const {},
  });

  bool get hasAnyControl => isRouterOnline || isServiceOnline;

  bool get isRouterDnsPointingToAdGuard =>
      routerPrimaryDns == AppConstants.companionLanHost;

  int get totalBlockedUrls => groups.fold<int>(
        0,
        (sum, g) => sum + g.blockedUrls.length,
      );

  int get totalBlockedHits => groups.fold<int>(
        0,
        (sum, g) => sum + g.blockedUrlCount,
      );

  /// Cari grup parental asli router (`NPCProfileList`) untuk [device].
  /// Mencocokkan MAC pada grup router lebih dulu, lalu fallback ke [Device.groupId].
  DeviceGroup? groupForDevice(Device device) {
    final macLower = device.mac.toLowerCase();
    for (final g in groups) {
      if (g.deviceMacs.any((m) => m.toLowerCase() == macLower)) {
        return g;
      }
    }
    if (device.groupId != null) {
      return groups.where((g) => g.oid == device.groupId).firstOrNull;
    }
    return null;
  }

  /// OID grup ter-resolusi untuk [device] (sumber utama router, fallback lokal).
  int? resolvedGroupOid(Device device) =>
      groupForDevice(device)?.oid ?? device.groupId;

  /// Label grup ramah untuk [device] dari grup asli router, atau fallback [Device.groupLabel].
  String resolvedGroupLabel(Device device) =>
      groupForDevice(device)?.displayName ?? device.groupLabel;

  /// Normalisasi domain agar perbandingan subdomain / `www.` / URL konsisten.
  static String normalizeDomain(String raw) {
    var clean = raw.trim().toLowerCase();
    clean = clean.replaceFirst(RegExp(r'^https?://'), '');
    clean = clean.split('/').first;
    clean = clean.split(':').first;
    if (clean.startsWith('www.')) {
      clean = clean.substring(4);
    }
    return clean;
  }

  /// Daftar grup yang sudah memblokir [rawDomain] (cocok persis atau parent/subdomain).
  List<DeviceGroup> blockedGroupsForDomain(String rawDomain) {
    final clean = normalizeDomain(rawDomain);
    if (clean.isEmpty) return const [];
    final matched = <DeviceGroup>[];
    for (final g in groups) {
      final hasMatch = g.blockedUrls.any((item) {
        final addr = normalizeDomain(item['address']?.toString() ?? '');
        if (addr.isEmpty) return false;
        return addr == clean ||
            clean.endsWith('.$addr') ||
            addr.endsWith('.$clean');
      });
      if (hasMatch) matched.add(g);
    }
    return matched;
  }

  bool isDomainBlockedInAdGuard(String rawDomain) {
    final clean = normalizeDomain(rawDomain);
    if (clean.isEmpty) return false;
    return adGuardBlockedDomains.any(
      (b) => b == clean || clean.endsWith('.$b') || b.endsWith('.$clean'),
    );
  }

  bool isDomainBlocked(String rawDomain) =>
      blockedGroupsForDomain(rawDomain).isNotEmpty ||
      isDomainBlockedInAdGuard(rawDomain);

  ParentalDashboardState copyWith({
    bool? isRouterOnline,
    bool? isServiceOnline,
    String? serviceConnectionType,
    bool? isLoading,
    bool? isDnsLoading,
    String? errorMessage,
    List<DeviceGroup>? groups,
    bool? antiVpnEnabled,
    bool? lunarClientBlocked,
    Map<String, dynamic>? vpnClients,
    List<Map<String, dynamic>>? dnsTopApps,
    List<Map<String, dynamic>>? dnsTopDomains,
    DateTime? dnsUpdatedAt,
    Map<String, DnsActivitySnapshot>? deviceDnsActivity,
    String? routerPrimaryDns,
    String? routerSecondaryDns,
    bool? routerDnsRequiresReboot,
    bool? routerDnsLockedByIsp,
    Set<String>? adGuardBlockedDomains,
    Map<String, dynamic>? activeLimits,
  }) {
    return ParentalDashboardState(
      isRouterOnline: isRouterOnline ?? this.isRouterOnline,
      isServiceOnline: isServiceOnline ?? this.isServiceOnline,
      serviceConnectionType: serviceConnectionType ?? this.serviceConnectionType,
      isLoading: isLoading ?? this.isLoading,
      isDnsLoading: isDnsLoading ?? this.isDnsLoading,
      errorMessage: errorMessage,
      groups: groups ?? this.groups,
      antiVpnEnabled: antiVpnEnabled ?? this.antiVpnEnabled,
      lunarClientBlocked: lunarClientBlocked ?? this.lunarClientBlocked,
      vpnClients: vpnClients ?? this.vpnClients,
      dnsTopApps: dnsTopApps ?? this.dnsTopApps,
      dnsTopDomains: dnsTopDomains ?? this.dnsTopDomains,
      dnsUpdatedAt: dnsUpdatedAt ?? this.dnsUpdatedAt,
      deviceDnsActivity: deviceDnsActivity ?? this.deviceDnsActivity,
      routerPrimaryDns: routerPrimaryDns ?? this.routerPrimaryDns,
      routerSecondaryDns: routerSecondaryDns ?? this.routerSecondaryDns,
      routerDnsRequiresReboot:
          routerDnsRequiresReboot ?? this.routerDnsRequiresReboot,
      routerDnsLockedByIsp: routerDnsLockedByIsp ?? this.routerDnsLockedByIsp,
      adGuardBlockedDomains:
          adGuardBlockedDomains ?? this.adGuardBlockedDomains,
      activeLimits: activeLimits ?? this.activeLimits,
    );
  }
}

// ─────────────────────────────────────────────
// Notifier (Mode Hybrid Otomatis: Direct Router + Companion PC)
// ─────────────────────────────────────────────

class ParentalStateNotifier extends StateNotifier<ParentalDashboardState> {
  static const String _dnsCacheKey = 'cached_dns_activity_v1';

  final CompanionClient _client;
  final NokiaClient? _nokiaClient;
  final SecureStorageService? _storage;
  List<dynamic> _rawGroupList = [];
  bool _isRefreshing = false;

  ParentalStateNotifier(
    this._client, {
    NokiaClient? nokiaClient,
    SecureStorageService? storage,
  })  : _nokiaClient = nokiaClient,
        _storage = storage,
        super(const ParentalDashboardState()) {
    unawaited(_hydrateDnsCache());
  }

  Future<void> _hydrateDnsCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_dnsCacheKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = json.decode(raw);
      if (decoded is! Map<String, dynamic>) return;

      final globalMap = decoded['global'];
      final globalSnap = globalMap is Map<String, dynamic>
          ? DnsActivitySnapshot.fromJson(globalMap)
          : const DnsActivitySnapshot();

      final byIpRaw = decoded['byIp'];
      final byIp = <String, DnsActivitySnapshot>{};
      if (byIpRaw is Map) {
        for (final entry in byIpRaw.entries) {
          if (entry.value is Map) {
            byIp[entry.key.toString()] = DnsActivitySnapshot.fromJson(
              Map<String, dynamic>.from(entry.value as Map),
            );
          }
        }
      }

      if (state.dnsTopApps.isEmpty &&
          state.dnsTopDomains.isEmpty &&
          (!globalSnap.isEmpty || byIp.isNotEmpty)) {
        state = state.copyWith(
          dnsTopApps: globalSnap.topApps,
          dnsTopDomains: globalSnap.topDomains,
          dnsUpdatedAt: globalSnap.updatedAt,
          deviceDnsActivity: byIp,
        );
      }
    } catch (_) {}
  }

  Future<void> _saveDnsCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final globalSnap = DnsActivitySnapshot(
        topApps: state.dnsTopApps,
        topDomains: state.dnsTopDomains,
        updatedAt: state.dnsUpdatedAt,
      );
      final byIpJson = <String, dynamic>{};
      for (final e in state.deviceDnsActivity.entries) {
        byIpJson[e.key] = e.value.toJson();
      }
      await prefs.setString(
        _dnsCacheKey,
        json.encode({
          'global': globalSnap.toJson(),
          'byIp': byIpJson,
        }),
      );
    } catch (_) {}
  }

  Future<RouterCredentials?> _loadCreds() async {
    try {
      return await _storage?.loadCredentials();
    } catch (_) {
      return null;
    }
  }

  Future<void> refresh() async {
    if (_isRefreshing) return;
    _isRefreshing = true;
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      List<DeviceGroup> groups = [];
      bool routerOnline = false;

      // 1. Jalankan baca /parental_control.cgi router & cek kesehatan PC pendamping secara paralel
      final creds = await _loadCreds();
      final routerFuture = (_nokiaClient != null && creds != null)
          ? _nokiaClient
              .get(
                '/parental_control.cgi',
                username: creds.username,
                password: creds.password,
              )
              .then<String?>((v) => v)
              .catchError((_) => null)
          : Future<String?>.value(null);
      final healthFuture = _client.checkHealth();

      final results = await Future.wait([routerFuture, healthFuture]);
      final html = results[0] as String?;
      final health = results[1] as CompanionHealthResult;

      if (html != null) {
        final parsed = NokiaParser.parseParentalControl(html);
        if (parsed.groups.isNotEmpty) {
          groups = parsed.groups;
          routerOnline = true;
        }
      }

      // 2. Cek Layanan Pendamping PC (opsional untuk timer, anti-VPN, & AdGuard DNS)
      // Catatan: tetap pertahankan cache dnsTopApps/dnsTopDomains bila PC offline.
      if (!health.isAvailable) {
        state = state.copyWith(
          isRouterOnline: routerOnline,
          isServiceOnline: false,
          serviceConnectionType: health.connectionType,
          isLoading: false,
          groups: groups,
          errorMessage: routerOnline
              ? null
              : (health.error ??
                  'Router & PC rumah (${AppConstants.companionDisplayHost}) tidak terjangkau.'),
        );
        return;
      }

      // Companion online — ambil ekstra fitur secara paralel
      final companionPayloads = await Future.wait<dynamic>([
        _client.getParentalData(),
        _client.getLimits(),
        _client.getVpnStatus(),
        _client.getDnsStats(),
        _client.isLunarClientBlocked(),
      ]);
      final parentalData = companionPayloads[0] as Map<String, dynamic>?;
      _rawGroupList = (parentalData?['groups'] as List<dynamic>?) ?? [];
      if (groups.isEmpty && _rawGroupList.isNotEmpty) {
        groups = _parseGroups(parentalData);
      }

      final limitsData = companionPayloads[1] as Map<String, dynamic>?;
      final vpnData = companionPayloads[2] as Map<String, dynamic>?;
      final dnsData = companionPayloads[3] as Map<String, dynamic>?;
      final lunarBlocked = companionPayloads[4] == true;

      final hasDnsPayload = dnsData != null;
      final nextTopApps = hasDnsPayload
          ? List<Map<String, dynamic>>.from(dnsData['topApps'] ?? [])
          : state.dnsTopApps;
      final nextTopDomains = hasDnsPayload
          ? List<Map<String, dynamic>>.from(dnsData['topDomains'] ?? [])
          : state.dnsTopDomains;
      final nextDnsUpdatedAt =
          hasDnsPayload ? DateTime.now() : state.dnsUpdatedAt;

      state = state.copyWith(
        isRouterOnline: routerOnline,
        isServiceOnline: true,
        serviceConnectionType: health.connectionType,
        isLoading: false,
        groups: groups,
        activeLimits: limitsData?['limits'] is Map<String, dynamic>
            ? Map<String, dynamic>.from(limitsData!['limits'])
            : (limitsData ?? {}),
        antiVpnEnabled: vpnData?['enabled'] == true,
        lunarClientBlocked: lunarBlocked,
        vpnClients: Map<String, dynamic>.from(vpnData?['vpnClients'] ?? {}),
        dnsTopApps: nextTopApps,
        dnsTopDomains: nextTopDomains,
        dnsUpdatedAt: nextDnsUpdatedAt,
        errorMessage: null,
      );
      if (hasDnsPayload) {
        unawaited(_saveDnsCache());
      }
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Gagal memuat data kontrol: $e',
      );
    } finally {
      _isRefreshing = false;
    }
  }

  /// Ambil aktivitas web & aplikasi terbaru dari AdGuard Home (global atau per-IP perangkat),
  /// sekaligus membaca daftar blokir AdGuard & status DNS DHCP router Nokia.
  Future<DnsActivitySnapshot> fetchDnsActivity({String? clientIp}) async {
    final ip =
        (clientIp != null && clientIp.trim().isNotEmpty) ? clientIp.trim() : null;
    state = state.copyWith(isDnsLoading: true);

    try {
      if (!state.isServiceOnline) {
        await _client.checkHealth();
      }

      final dnsFuture = _client.getDnsStats(clientIp: ip);
      final blockedFuture = _client.getAdGuardBlockedDomains(clientIp: ip);
      final dnsResults = await Future.wait([dnsFuture, blockedFuture]);
      final res = dnsResults[0] as Map<String, dynamic>?;
      final aghBlocked = dnsResults[1] as Set<String>;

      String? routerDns = state.routerPrimaryDns;
      String? routerSecDns = state.routerSecondaryDns;
      bool routerDnsRequiresReboot = state.routerDnsRequiresReboot;
      bool routerDnsLockedByIsp = state.routerDnsLockedByIsp;
      if (routerDns == null && _nokiaClient != null) {
        final creds = await _loadCreds();
        if (creds != null) {
          try {
            final cfg = await _nokiaClient.getLanIpv4DnsConfig(
              username: creds.username,
              password: creds.password,
            );
            routerDns = cfg?.primaryDns;
            routerSecDns = cfg?.secondaryDns;
            if (cfg != null) {
              routerDnsRequiresReboot = cfg.requiresRebootOnDnsChange;
              routerDnsLockedByIsp = cfg.isDnsLockedByIsp;
            }
          } catch (_) {}
        }
      }

      if (res != null &&
          (res['topApps'] is List || res['topDomains'] is List)) {
        final topApps = List<Map<String, dynamic>>.from(res['topApps'] ?? []);
        final topDomains =
            List<Map<String, dynamic>>.from(res['topDomains'] ?? []);
        final snap = DnsActivitySnapshot(
          topApps: topApps,
          topDomains: topDomains,
          updatedAt: DateTime.now(),
        );

        if (ip == null) {
          state = state.copyWith(
            isServiceOnline: true,
            isDnsLoading: false,
            dnsTopApps: topApps,
            dnsTopDomains: topDomains,
            dnsUpdatedAt: snap.updatedAt,
            adGuardBlockedDomains: aghBlocked,
            routerPrimaryDns: routerDns,
            routerSecondaryDns: routerSecDns,
            routerDnsRequiresReboot: routerDnsRequiresReboot,
            routerDnsLockedByIsp: routerDnsLockedByIsp,
          );
        } else {
          final updatedMap =
              Map<String, DnsActivitySnapshot>.from(state.deviceDnsActivity)
                ..[ip] = snap;
          state = state.copyWith(
            isServiceOnline: true,
            isDnsLoading: false,
            deviceDnsActivity: updatedMap,
            adGuardBlockedDomains: aghBlocked,
            routerPrimaryDns: routerDns,
            routerSecondaryDns: routerSecDns,
            routerDnsRequiresReboot: routerDnsRequiresReboot,
            routerDnsLockedByIsp: routerDnsLockedByIsp,
          );
        }
        await _saveDnsCache();
        return snap;
      }

      if (aghBlocked.isNotEmpty || routerDns != null) {
        state = state.copyWith(
          adGuardBlockedDomains:
              aghBlocked.isNotEmpty ? aghBlocked : state.adGuardBlockedDomains,
          routerPrimaryDns: routerDns,
          routerSecondaryDns: routerSecDns,
          routerDnsRequiresReboot: routerDnsRequiresReboot,
          routerDnsLockedByIsp: routerDnsLockedByIsp,
        );
      }
    } catch (_) {}

    state = state.copyWith(isDnsLoading: false);
    if (ip == null) {
      return DnsActivitySnapshot(
        topApps: state.dnsTopApps,
        topDomains: state.dnsTopDomains,
        updatedAt: state.dnsUpdatedAt,
      );
    }
    return state.deviceDnsActivity[ip] ?? const DnsActivitySnapshot();
  }

  /// Segarkan hanya data grup dari router (cepat, tanpa probe PC pendamping).
  /// Dipakai untuk verifikasi hasil aksi; jatuh ke refresh penuh bila router gagal dibaca.
  Future<void> _refreshGroups() async {
    final creds = await _loadCreds();
    if (_nokiaClient != null && creds != null) {
      try {
        final html = await _nokiaClient.get(
          '/parental_control.cgi',
          username: creds.username,
          password: creds.password,
        );
        final parsed = NokiaParser.parseParentalControl(html);
        if (parsed.groups.isNotEmpty) {
          state = state.copyWith(
            groups: parsed.groups,
            isRouterOnline: true,
            errorMessage: null,
          );
          return;
        }
      } catch (_) {}
    }
    await refresh();
  }

  bool _groupHasProtectedServer(int groupId) {
    final g = state.groups.where((e) => e.oid == groupId).firstOrNull;
    if (g == null) return false;
    return g.deviceMacs.any(_isProtectedServerMac);
  }

  /// Toggle jeda internet per grup (Hybrid: langsung router atau via PC).
  Future<bool> toggleGroupPause(int groupId, bool shouldPause) async {
    if (shouldPause && _groupHasProtectedServer(groupId)) {
      state = state.copyWith(
        errorMessage:
            'Profil ini memuat server rumah (${AppConstants.companionDisplayHost}) sehingga diproteksi dari jeda.',
      );
      return false;
    }

    bool success = false;
    if (state.isServiceOnline && _client.hasCompanion8090) {
      success = await _client.setGroupInternetAccess(
        groupId: groupId,
        enableInternet: !shouldPause,
      );
    }

    if (!success && _nokiaClient != null) {
      final creds = await _loadCreds();
      if (creds != null) {
        try {
          await _nokiaClient.setGroupInternet(
            groupId,
            !shouldPause,
            username: creds.username,
            password: creds.password,
          );
          success = true;
        } catch (e) {
          state = state.copyWith(errorMessage: '$e');
        }
      }
    }

    if (success) await refresh();
    return success;
  }

  static const String _pauseOriginsKey = 'device_pause_origins';

  /// Grup tempat [mac] berada saat ini (berdasarkan hasil parse router), null bila tak ada.
  DeviceGroup? _groupOfMac(String mac) {
    for (final g in state.groups) {
      if (g.deviceMacs.any((m) => m.toLowerCase() == mac)) return g;
    }
    return null;
  }

  /// Verifikasi hasil aksi dari state router terbaru.
  /// `null` = tidak bisa diverifikasi (data grup kosong atau MAC tak terdaftar), `true/false` = hasil nyata.
  bool? _verifyDevicePaused(String mac, bool shouldPause) {
    if (state.groups.isEmpty) return null;
    final g = _groupOfMac(mac);
    if (g == null) return shouldPause ? false : null;
    return g.isPaused == shouldPause;
  }

  Future<Map<String, int>> _loadPauseOrigins() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_pauseOriginsKey);
      if (raw == null) return {};
      final decoded = json.decode(raw) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, (v as num).toInt()));
    } catch (_) {
      return {};
    }
  }

  Future<void> _savePauseOrigin(String mac, int? groupOid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = await _loadPauseOrigins();
      if (groupOid == null) {
        map.remove(mac);
      } else {
        map[mac] = groupOid;
      }
      await prefs.setString(_pauseOriginsKey, json.encode(map));
    } catch (_) {}
  }

  /// Tentukan grup tujuan saat melanjutkan: grup asal tersimpan → asset origins → grup rumah.
  Future<DeviceGroup?> _resolveResumeGroup(
    String mac,
    DeviceGroup pausedGroup,
  ) async {
    bool usable(DeviceGroup g) => g.oid != pausedGroup.oid && !g.isPaused;

    final origins = await _loadPauseOrigins();
    final saved = origins[mac];
    if (saved != null) {
      final g = state.groups.where((e) => e.oid == saved).firstOrNull;
      if (g != null && usable(g)) return g;
    }

    try {
      final jsonStr =
          await rootBundle.loadString('assets/data/device_origins.json');
      final map = json.decode(jsonStr) as Map<String, dynamic>;
      final v = map[mac];
      if (v is int) {
        final g = state.groups.where((e) => e.oid == v).firstOrNull;
        if (g != null && usable(g)) return g;
      }
    } catch (_) {}

    return state.groups.where((g) => g.isHomeGroup && usable(g)).firstOrNull ??
        state.groups.where(usable).firstOrNull;
  }

  /// Jeda/lanjutkan satu perangkat tertentu berdasarkan MAC.
  /// Hasil diverifikasi dari data router terbaru; kegagalan dilaporkan eksplisit.
  Future<bool> toggleDevicePause(String mac, bool shouldPause) async {
    final cleanMac = mac.toLowerCase().trim();
    if (_isProtectedServerMac(cleanMac) && shouldPause) {
      state = state.copyWith(
        errorMessage:
            'Perangkat server (${AppConstants.companionDisplayHost}) diproteksi dan tidak dapat dijeda.',
      );
      return false;
    }

    if (state.isServiceOnline && _client.hasCompanion8090) {
      final ok = await _client.toggleDevicePause(
        mac: cleanMac,
        shouldPause: shouldPause,
      );
      if (ok) {
        await refresh();
        if (_verifyDevicePaused(cleanMac, shouldPause) != false) return true;
      }
    }

    // Langsung ke router Nokia via grup "Paused" (protokol sama dengan PWA)
    final creds = await _loadCreds();
    if (_nokiaClient == null || creds == null) {
      state = state.copyWith(
        errorMessage: 'Kredensial router tidak tersedia. Silakan login ulang.',
      );
      return false;
    }

    try {
      // Data grup harus segar sebelum menentukan posisi perangkat
      await _refreshGroups();

      var pausedGroup = state.groups
          .where((g) => g.name.toLowerCase() == 'paused')
          .firstOrNull;
      if (pausedGroup == null) {
        await _nokiaClient.createParentalGroup(
          name: 'Paused',
          username: creds.username,
          password: creds.password,
        );
        await _refreshGroups();
        pausedGroup = state.groups
            .where((g) => g.name.toLowerCase() == 'paused')
            .firstOrNull;
      }
      if (pausedGroup == null) {
        state = state.copyWith(
          errorMessage:
              'Router tidak membuat grup "Paused". Jeda perangkat tidak dapat diterapkan.',
        );
        return false;
      }
      if (pausedGroup.hasInternet) {
        await _nokiaClient.setGroupInternet(
          pausedGroup.oid,
          false,
          username: creds.username,
          password: creds.password,
        );
        await _refreshGroups();
        pausedGroup = state.groups
                .where((g) => g.oid == pausedGroup!.oid)
                .firstOrNull ??
            pausedGroup;
      }

      final current = _groupOfMac(cleanMac);
      if (shouldPause) {
        if (current != null && current.oid != pausedGroup.oid) {
          await _savePauseOrigin(cleanMac, current.oid);
        }
        final moved = await moveDeviceByMac(
          mac: cleanMac,
          toGroupOid: pausedGroup.oid,
        );
        if (!moved) return false;
      } else {
        final target = await _resolveResumeGroup(cleanMac, pausedGroup);
        if (target == null) {
          state = state.copyWith(
            errorMessage: 'Tidak ada grup tujuan untuk melanjutkan perangkat.',
          );
          return false;
        }
        final moved = await moveDeviceByMac(
          mac: cleanMac,
          toGroupOid: target.oid,
        );
        if (!moved) return false;
        await _savePauseOrigin(cleanMac, null);
      }

      if (_verifyDevicePaused(cleanMac, shouldPause) == false) {
        state = state.copyWith(
          errorMessage:
              'Router tidak menerapkan ${shouldPause ? "jeda" : "pemulihan"} akses perangkat. Coba lagi.',
        );
        return false;
      }
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: '$e');
      return false;
    }
  }

  Future<bool> setDurationLimit(String mac, int minutes) async {
    if (!_client.hasCompanion8090) {
      state = state.copyWith(
        errorMessage:
            'Batas durasi membutuhkan layanan nokia_service (port 8090) di PC rumah yang sedang offline.',
      );
      return false;
    }
    final success = await _client.setDurationLimit(mac: mac, minutes: minutes);
    if (success) await refresh();
    return success;
  }

  Future<bool> cancelDurationLimit(String mac) async {
    if (!_client.hasCompanion8090) {
      state = state.copyWith(
        errorMessage:
            'Batas durasi membutuhkan layanan nokia_service (port 8090) di PC rumah yang sedang offline.',
      );
      return false;
    }
    final success = await _client.cancelDurationLimit(mac: mac);
    if (success) await refresh();
    return success;
  }

  /// Pasang jadwal tidur (Hybrid: via PC jika online, atau langsung ke `/parental_control.cgi`).
  Future<bool> setBedtimeSchedule({
    required int groupId,
    required String startTime,
    required String endTime,
    required String days,
    required bool enable,
  }) async {
    if (enable && _groupHasProtectedServer(groupId)) {
      state = state.copyWith(
        errorMessage:
            'Jadwal tidur ditolak karena grup ini memuat server ${AppConstants.companionDisplayHost}.',
      );
      return false;
    }

    bool success = false;
    if (state.isServiceOnline && _client.hasCompanion8090) {
      success = await _client.setSchedule(
        groupId: groupId,
        startTime: startTime,
        endTime: endTime,
        days: days,
        enable: enable,
      );
    }

    if (!success && _nokiaClient != null) {
      final creds = await _loadCreds();
      if (creds != null) {
        try {
          final existingGroup =
              state.groups.where((g) => g.oid == groupId).firstOrNull;
          await _nokiaClient.setBedtimeScheduleDirect(
            groupOid: groupId,
            existingScheduleOid: existingGroup?.sleepSchedule?.oid,
            startTime: startTime,
            endTime: endTime,
            days: days,
            enable: enable,
            username: creds.username,
            password: creds.password,
          );
          success = true;
        } catch (e) {
          state = state.copyWith(errorMessage: '$e');
        }
      }
    }

    if (success) await refresh();
    return success;
  }

  Future<bool> moveDevice({
    required int deviceOid,
    required int fromGroupOid,
    required int toGroupOid,
  }) async {
    bool success = false;
    if (state.isServiceOnline && _client.hasCompanion8090) {
      success = await _client.moveDevice(
        deviceOid: deviceOid,
        fromGroupOid: fromGroupOid,
        toGroupOid: toGroupOid,
      );
    }

    if (!success && _nokiaClient != null) {
      final creds = await _loadCreds();
      if (creds != null) {
        try {
          await _nokiaClient.moveDeviceGroup(
            deviceOid: deviceOid,
            fromGroupOid: fromGroupOid,
            toGroupOid: toGroupOid,
            username: creds.username,
            password: creds.password,
          );
          success = true;
        } catch (e) {
          state = state.copyWith(errorMessage: '$e');
        }
      }
    }

    if (success) await _refreshGroups();
    return success;
  }

  /// Pindahkan perangkat berdasarkan MAC address (mendukung mode router langsung & companion).
  Future<bool> moveDeviceByMac({
    required String mac,
    required int toGroupOid,
  }) async {
    final cleanMac = mac.toLowerCase().trim();
    int? deviceOid;
    int? fromGroupOid;

    // 1. Cari di state.groups (hasil direct router parse)
    for (final g in state.groups) {
      for (final d in g.rawDevices) {
        if (d['MACAddress']?.toString().toLowerCase().trim() == cleanMac) {
          deviceOid = d['_oid'] is int
              ? d['_oid'] as int
              : int.tryParse(d['_oid']?.toString() ?? '');
          fromGroupOid = g.oid;
          break;
        }
      }
      if (deviceOid != null) break;
    }

    // 2. Fallback di _rawGroupList (hasil companion)
    if (deviceOid == null) {
      for (final g in _rawGroupList) {
        if (g is Map<String, dynamic>) {
          final devices = g['Device'] as List<dynamic>? ?? [];
          for (final d in devices) {
            if (d is Map<String, dynamic> &&
                d['MACAddress']?.toString().toLowerCase().trim() == cleanMac) {
              deviceOid = d['_oid'] is int
                  ? d['_oid'] as int
                  : int.tryParse(d['_oid'].toString());
              fromGroupOid = g['_oid'] is int
                  ? g['_oid'] as int
                  : int.tryParse(g['_oid'].toString());
              break;
            }
          }
        }
        if (deviceOid != null) break;
      }
    }

    if (deviceOid != null && fromGroupOid != null) {
      if (fromGroupOid == toGroupOid) return true;
      final moved = await moveDevice(
        deviceOid: deviceOid,
        fromGroupOid: fromGroupOid,
        toGroupOid: toGroupOid,
      );
      return moved ? _confirmMoved(cleanMac, toGroupOid) : false;
    }

    // 3. Jika belum terdaftar di profil mana pun, tambahkan ke toGroupOid via router
    if (_nokiaClient != null) {
      final creds = await _loadCreds();
      if (creds != null) {
        try {
          await _nokiaClient.addDeviceToGroup(
            mac: cleanMac,
            groupOid: toGroupOid,
            username: creds.username,
            password: creds.password,
          );
          await _refreshGroups();
          return _confirmMoved(cleanMac, toGroupOid);
        } catch (e) {
          state = state.copyWith(errorMessage: '$e');
        }
      }
    }
    return false;
  }

  /// Pastikan router benar-benar menaruh [mac] di grup [toGroupOid].
  /// Bila data grup tak tersedia (tak bisa diverifikasi) dianggap berhasil.
  bool _confirmMoved(String mac, int toGroupOid) {
    if (state.groups.isEmpty) return true;
    final g = _groupOfMac(mac);
    if (g != null && g.oid == toGroupOid) return true;
    state = state.copyWith(
      errorMessage: 'Router tidak menerapkan perpindahan grup. Coba lagi.',
    );
    return false;
  }

  Future<bool> _ensureAdGuardReady() async {
    if (state.isServiceOnline) return true;
    final health = await _client.checkHealth();
    if (health.isAvailable) {
      state = state.copyWith(isServiceOnline: true);
      return true;
    }
    return false;
  }

  /// Tambah domain ke daftar blokir URL native Nokia + AdGuard DNS (blokir ganda HTTP/HTTPS).
  Future<bool> addBlockedUrl({
    required int groupOid,
    required String url,
  }) async {
    final cleanUrl = ParentalDashboardState.normalizeDomain(url);
    if (cleanUrl.isEmpty) return false;

    await _ensureAdGuardReady();
    final aghOk = await _client.setAdGuardDomainBlocked(
      domain: cleanUrl,
      blocked: true,
    );
    if (aghOk) {
      final nextAgh = Set<String>.from(state.adGuardBlockedDomains)
        ..add(cleanUrl);
      state = state.copyWith(adGuardBlockedDomains: nextAgh);
    }

    final creds = await _loadCreds();
    if (_nokiaClient == null || creds == null) return aghOk;

    try {
      await _nokiaClient.addBlockedUrl(
        groupOid: groupOid,
        url: cleanUrl,
        username: creds.username,
        password: creds.password,
      );
      await refresh();
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: '$e');
      return aghOk;
    }
  }

  /// Blokir domain secara Global ke seluruh profil grup aktif + AdGuard DNS.
  Future<bool> addBlockedUrlGlobal(String url) async {
    final cleanUrl = ParentalDashboardState.normalizeDomain(url);
    if (cleanUrl.isEmpty) return false;

    await _ensureAdGuardReady();
    final aghOk = await _client.setAdGuardDomainBlocked(
      domain: cleanUrl,
      blocked: true,
    );
    if (aghOk) {
      final nextAgh = Set<String>.from(state.adGuardBlockedDomains)
        ..add(cleanUrl);
      state = state.copyWith(adGuardBlockedDomains: nextAgh);
    }

    final targets =
        state.groups.where((g) => g.name.toLowerCase() != 'paused').toList();
    final creds = await _loadCreds();
    if (targets.isEmpty || _nokiaClient == null || creds == null) {
      return aghOk;
    }

    try {
      for (final g in targets) {
        final already = g.blockedUrls.any(
          (item) =>
              ParentalDashboardState.normalizeDomain(
                item['address']?.toString() ?? '',
              ) ==
              cleanUrl,
        );
        if (!already) {
          await _nokiaClient.addBlockedUrl(
            groupOid: g.oid,
            url: cleanUrl,
            username: creds.username,
            password: creds.password,
          );
        }
      }
      await refresh();
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: '$e');
      return aghOk;
    }
  }

  /// Hapus domain blokir URL native Nokia (serta dari AdGuard bila tak ada grup lain yang memblokir).
  Future<bool> deleteBlockedUrl({
    required int groupOid,
    required int urlOid,
  }) async {
    final creds = await _loadCreds();
    if (_nokiaClient == null || creds == null) return false;

    String? removedDomain;
    final grp = state.groups.where((g) => g.oid == groupOid).firstOrNull;
    if (grp != null) {
      final entry =
          grp.blockedUrls.where((u) => u['oid'] == urlOid).firstOrNull;
      if (entry != null) {
        removedDomain = ParentalDashboardState.normalizeDomain(
          entry['address']?.toString() ?? '',
        );
      }
    }

    try {
      await _nokiaClient.deleteBlockedUrl(
        groupOid: groupOid,
        urlOid: urlOid,
        username: creds.username,
        password: creds.password,
      );
      await refresh();

      if (removedDomain != null &&
          removedDomain.isNotEmpty &&
          state.blockedGroupsForDomain(removedDomain).isEmpty) {
        await _ensureAdGuardReady();
        final aghOk = await _client.setAdGuardDomainBlocked(
          domain: removedDomain,
          blocked: false,
        );
        if (aghOk) {
          final nextAgh = Set<String>.from(state.adGuardBlockedDomains)
            ..remove(removedDomain);
          state = state.copyWith(adGuardBlockedDomains: nextAgh);
        } else {
          state = state.copyWith(
            errorMessage:
                'URL dihapus di router, namun gagal menghapus aturan "$removedDomain" di AdGuard Home.',
          );
        }
      }
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: '$e');
      return false;
    }
  }

  /// Hapus blokir domain di AdGuard Home port 3000.
  Future<bool> removeAdGuardDomainBlock(String domain) async {
    final clean = ParentalDashboardState.normalizeDomain(domain);
    if (clean.isEmpty) return false;
    await _ensureAdGuardReady();
    final ok = await _client.setAdGuardDomainBlocked(
      domain: clean,
      blocked: false,
    );
    if (ok) {
      final nextAgh = Set<String>.from(state.adGuardBlockedDomains)
        ..remove(clean);
      state = state.copyWith(adGuardBlockedDomains: nextAgh);
    }
    return ok;
  }

  void clearError() => state = state.copyWith(errorMessage: null);

  /// Arahkan Primary & Secondary DHCP DNS Router Nokia ke AdGuard Home (`AppConstants.companionLanHost`)
  /// agar seluruh perangkat Wi-Fi rumah otomatis tercatat dan blokir URL tidak bocor ke DNS lain.
  Future<bool> configureRouterAdGuardDns({
    required bool enable,
    bool allowReboot = false,
  }) async {
    final creds = await _loadCreds();
    if (_nokiaClient == null || creds == null) return false;

    final targetPrimary = enable
        ? AppConstants.companionLanHost
        : AppConstants.defaultRouterIp;
    final targetSecondary =
        enable ? AppConstants.companionLanHost : AppConstants.fallbackSecondaryDns;

    try {
      await _nokiaClient.updateLanIpv4Dns(
        primaryDns: targetPrimary,
        secondaryDns: targetSecondary,
        username: creds.username,
        password: creds.password,
        allowReboot: allowReboot,
      );
      final verify = await _nokiaClient.getLanIpv4DnsConfig(
        username: creds.username,
        password: creds.password,
      );
      final applied = verify != null &&
          verify.primaryDns == targetPrimary &&
          (!enable || verify.secondaryDns == targetSecondary);
      final secText = (verify == null || verify.secondaryDns.isEmpty)
          ? 'otomatis'
          : verify.secondaryDns;
      final failMsg = (verify?.isDnsLockedByIsp == true)
          ? 'Akun router saat ini (userAdmin) dikunci ISP untuk ubah DNS DHCP otomatis. Gunakan akun superadmin di web router (${AppConstants.defaultRouterIp}) atau aktifkan DHCP Server di AdGuard Home.'
          : 'Router belum menerapkan DNS $targetPrimary (saat ini: ${verify?.primaryDns ?? "tidak terbaca"} / $secText).';

      state = state.copyWith(
        routerPrimaryDns: verify?.primaryDns ?? state.routerPrimaryDns,
        routerSecondaryDns: verify?.secondaryDns ?? state.routerSecondaryDns,
        routerDnsRequiresReboot:
            verify?.requiresRebootOnDnsChange ?? state.routerDnsRequiresReboot,
        routerDnsLockedByIsp:
            verify?.isDnsLockedByIsp ?? state.routerDnsLockedByIsp,
        errorMessage: applied ? null : failMsg,
      );
      return applied;
    } catch (e) {
      state = state.copyWith(errorMessage: '$e');
      return false;
    }
  }

  /// Ambil daftar 139+ layanan bawaan AdGuard Home untuk layar jadwal blokir.
  Future<List<AdGuardServiceItem>> loadAllAdGuardServices() async {
    if (!state.isServiceOnline) {
      await _client.checkHealth();
    }
    return _client.getAllAdGuardServices();
  }

  /// Muat jadwal blokir layanan AdGuard Home (Global jika [clientIp] null, atau Per Perangkat).
  Future<ServiceScheduleConfig?> loadServiceSchedule({
    String? clientIp,
    String? clientMac,
  }) async {
    if (!state.isServiceOnline) {
      final health = await _client.checkHealth();
      if (!health.isAvailable) return null;
    }
    if (clientIp != null && clientIp.trim().isNotEmpty) {
      return _client.getClientServiceSchedule(
        clientIp: clientIp.trim(),
        clientMac: clientMac,
      );
    }
    return _client.getGlobalServiceSchedule();
  }

  /// Simpan jadwal blokir layanan (Global atau Per Perangkat) langsung ke AdGuard Home.
  Future<bool> saveServiceSchedule({
    Device? device,
    required List<String> serviceIds,
    required ServiceBlockSchedule schedule,
  }) async {
    if (!state.isServiceOnline) {
      final health = await _client.checkHealth();
      if (!health.isAvailable) {
        state = state.copyWith(
          errorMessage:
              'AdGuard Home (${AppConstants.companionDisplayHost}:3000) tidak terjangkau saat ini.',
        );
        return false;
      }
    }

    final ip = device?.ip?.trim();
    if (device != null && ip != null && ip.isNotEmpty) {
      final ok = await _client.updateClientServiceSchedule(
        deviceName: device.displayName,
        clientIp: ip,
        clientMac: device.mac,
        serviceIds: serviceIds,
        schedule: schedule,
      );
      if (!ok) {
        state = state.copyWith(
          errorMessage: 'Gagal menyimpan jadwal perangkat ke AdGuard Home.',
        );
      }
      return ok;
    }

    final ok = await _client.updateGlobalServiceSchedule(
      serviceIds: serviceIds,
      schedule: schedule,
    );
    if (!ok) {
      state = state.copyWith(
        errorMessage: 'Gagal menyimpan jadwal global ke AdGuard Home.',
      );
    }
    return ok;
  }

  /// Blokir/buka paket domain Lunar Client (`lunarclient.com`, `lunarclient.gg`, `moonsworth.com`).
  Future<bool> toggleLunarClientPack({
    required bool enable,
    String? clientIp,
  }) async {
    if (!state.isServiceOnline) {
      final health = await _client.checkHealth();
      if (!health.isAvailable) return false;
    }
    final ok = await _client.setLunarClientBlocked(
      blocked: enable,
      clientIp: clientIp,
    );
    if (ok && (clientIp == null || clientIp.trim().isEmpty)) {
      state = state.copyWith(lunarClientBlocked: enable);
    }
    return ok;
  }

  /// Buat profil grup parental control baru langsung di router Nokia.
  Future<bool> createGroup(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return false;
    final creds = await _loadCreds();
    if (_nokiaClient == null || creds == null) return false;

    try {
      await _nokiaClient.createParentalGroup(
        name: clean,
        username: creds.username,
        password: creds.password,
      );
      await refresh();
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: '$e');
      return false;
    }
  }

  /// Toggle saklar Anti-VPN (Companion AdGuard Home).
  Future<bool> toggleAntiVpn(bool enable) async {
    await _ensureAdGuardReady();
    final success = await _client.setAntiVpnEnabled(enable);
    if (success) {
      state = state.copyWith(antiVpnEnabled: enable);
    }
    return success;
  }

  List<DeviceGroup> _parseGroups(Map<String, dynamic>? data) {
    if (data == null || data['groups'] == null) return [];

    final rawList = data['groups'] as List<dynamic>;
    return rawList.map((g) {
      final oid = g['_oid'] is int
          ? g['_oid'] as int
          : int.tryParse(g['_oid'].toString()) ?? 0;
      final name = g['Name']?.toString() ?? 'Grup';
      final hasInternet = g['AccessInternet'] != 0;
      final isHome = g['HomeGroup'] == 1;

      final deviceList = g['Device'] as List<dynamic>? ?? [];
      final rawDevs = <Map<String, dynamic>>[];
      final macs = <String>[];
      for (final d in deviceList) {
        if (d is Map<String, dynamic>) {
          final m = d['MACAddress']?.toString().toLowerCase() ?? '';
          if (m.isNotEmpty) {
            macs.add(m);
            rawDevs.add(d);
          }
        }
      }

      GroupSchedule? schedule;
      final schedList = g['Schedule'] as List<dynamic>? ?? [];
      final bedtime = schedList.firstWhere(
        (s) => s['IsBedtime'] == 1,
        orElse: () => null,
      );
      if (bedtime != null) {
        final daysStr = bedtime['DayOfWeek']?.toString() ?? '1,2,3,4,5,6,7';
        final dayList = daysStr.split(',').map((x) => x.trim()).toSet();
        schedule = GroupSchedule(
          oid: bedtime['_oid'] is int
              ? bedtime['_oid'] as int
              : int.tryParse(bedtime['_oid']?.toString() ?? ''),
          startTime: bedtime['StartTime']?.toString() ?? '22:00',
          endTime: bedtime['EndTime']?.toString() ?? '06:00',
          activeDays: [
            dayList.contains('1'),
            dayList.contains('2'),
            dayList.contains('3'),
            dayList.contains('4'),
            dayList.contains('5'),
            dayList.contains('6'),
            dayList.contains('0') || dayList.contains('7'),
          ],
          isEnabled: bedtime['Enable'] == 1,
        );
      }

      bool urlFilterEnabled = false;
      int blockedUrlCount = 0;
      final blockedUrls = <Map<String, dynamic>>[];
      final urlFilterList = g['UrlFilter'] as List<dynamic>? ?? [];
      for (final uf in urlFilterList) {
        if (uf is Map<String, dynamic>) {
          if (uf['UrlFilterEnable'] == 1) urlFilterEnabled = true;
          blockedUrlCount += (uf['BlockedUrlNumber'] is int)
              ? uf['BlockedUrlNumber'] as int
              : int.tryParse(uf['BlockedUrlNumber']?.toString() ?? '') ?? 0;
          final addrs = uf['UrlAddress'] as List<dynamic>? ?? [];
          for (final a in addrs) {
            if (a is Map<String, dynamic> && a['Address'] != null) {
              blockedUrls.add({
                'oid': a['_oid'],
                'address': a['Address'].toString(),
              });
            }
          }
        }
      }

      return DeviceGroup(
        oid: oid,
        name: name,
        hasInternet: hasInternet,
        isHomeGroup: isHome,
        deviceMacs: macs,
        rawDevices: rawDevs,
        sleepSchedule: schedule,
        urlFilterEnabled: urlFilterEnabled,
        blockedUrlCount: blockedUrlCount,
        blockedUrls: blockedUrls,
      );
    }).toList();
  }
}
