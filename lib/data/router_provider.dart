import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/app_constants.dart';
import '../models/device.dart';
import '../models/router_status.dart';
import '../models/wan_status.dart';
import '../models/wifi_config.dart';
import 'nokia/nokia_client.dart';
import 'nokia/nokia_parser.dart';
import 'service/companion_client.dart';
import 'service/speedtest_service.dart';
import 'storage/secure_storage.dart';
import 'traffic_monitor.dart';

// ─────────────────────────────────────────────
// Providers
// ─────────────────────────────────────────────

final secureStorageProvider = Provider<SecureStorageService>((ref) {
  return SecureStorageService();
});

final nokiaClientProvider = Provider<NokiaClient>((ref) {
  final client = NokiaClient();
  ref.onDispose(() => client.dispose());
  return client;
});

final companionClientProvider = Provider<CompanionClient>((ref) {
  final client = CompanionClient();
  ref.onDispose(() => client.dispose());
  return client;
});

final speedtestServiceProvider = Provider<SpeedtestService>((ref) {
  final companion = ref.watch(companionClientProvider);
  final service = SpeedtestService(companionClient: companion);
  ref.onDispose(() => service.dispose());
  return service;
});

final routerStateProvider =
    StateNotifierProvider<RouterStateNotifier, RouterDashboardState>((ref) {
  final client = ref.watch(nokiaClientProvider);
  final storage = ref.watch(secureStorageProvider);
  final companion = ref.watch(companionClientProvider);
  final traffic = ref.read(trafficMonitorProvider.notifier);
  return RouterStateNotifier(
    client,
    storage,
    companionClient: companion,
    trafficMonitor: traffic,
  );
});

// ─────────────────────────────────────────────
// Models
// ─────────────────────────────────────────────

class PingDiagnosticResult {
  final int? routerLatencyMs;
  final int? internetLatencyMs;

  const PingDiagnosticResult({
    this.routerLatencyMs,
    this.internetLatencyMs,
  });

  bool get isRouterReachable => routerLatencyMs != null;
  bool get isInternetReachable => internetLatencyMs != null;
}

class RouterDashboardState {
  final bool isLoading;
  final bool isRebooting;
  final String? errorMessage;
  final WanStatus wanStatus;
  final RouterStatus routerStatus;
  final List<Device> devices;
  final List<WifiConfig> wifiConfigs;
  final bool smartWifiEnabled;
  final DateTime? lastRefreshed;

  const RouterDashboardState({
    this.isLoading = false,
    this.isRebooting = false,
    this.errorMessage,
    this.wanStatus = const WanStatus(isConnected: false),
    this.routerStatus = const RouterStatus(),
    this.devices = const [],
    this.wifiConfigs = const [],
    this.smartWifiEnabled = false,
    this.lastRefreshed,
  });

  int get count24Ghz =>
      devices.where((d) => d.band == DeviceBand.wifi24ghz && d.isActive).length;
  int get count5Ghz =>
      devices.where((d) => d.band == DeviceBand.wifi5ghz && d.isActive).length;
  int get countWired =>
      devices.where((d) => d.band == DeviceBand.wired && d.isActive).length;
  int get activeDeviceCount => devices.where((d) => d.isActive).length;

  WifiConfig? get primary24Ghz => wifiConfigs
      .where((w) => w.band == WifiBand.ghz24 && w.id == 1)
      .firstOrNull;

  WifiConfig? get primary5Ghz => wifiConfigs
      .where((w) => w.band == WifiBand.ghz5 && w.id == 5)
      .firstOrNull;

  WifiConfig? get guestWifi => wifiConfigs
      .where((w) => w.band == WifiBand.ghz24 && w.id == 2)
      .firstOrNull;

  RouterDashboardState copyWith({
    bool? isLoading,
    bool? isRebooting,
    String? errorMessage,
    WanStatus? wanStatus,
    RouterStatus? routerStatus,
    List<Device>? devices,
    List<WifiConfig>? wifiConfigs,
    bool? smartWifiEnabled,
    DateTime? lastRefreshed,
  }) {
    return RouterDashboardState(
      isLoading: isLoading ?? this.isLoading,
      isRebooting: isRebooting ?? this.isRebooting,
      errorMessage: errorMessage,
      wanStatus: wanStatus ?? this.wanStatus,
      routerStatus: routerStatus ?? this.routerStatus,
      devices: devices ?? this.devices,
      wifiConfigs: wifiConfigs ?? this.wifiConfigs,
      smartWifiEnabled: smartWifiEnabled ?? this.smartWifiEnabled,
      lastRefreshed: lastRefreshed ?? this.lastRefreshed,
    );
  }
}

// ─────────────────────────────────────────────
// StateNotifier
// ─────────────────────────────────────────────

class RouterStateNotifier extends StateNotifier<RouterDashboardState> {
  static const String _cacheKey = 'cached_router_snapshot_v1';

  final NokiaClient _client;
  final SecureStorageService _storage;
  final CompanionClient? _companionClient;
  final TrafficMonitorNotifier? _trafficMonitor;
  Timer? _refreshTimer;
  Timer? _rebootTimer;
  bool _rebootPollBusy = false;
  Map<String, dynamic>? _cachedOriginMap;
  DateTime? _lastCompanionTrafficSync;
  DateTime? _lastStaticFetch;
  bool _isRefreshing = false;

  RouterStateNotifier(
    this._client,
    this._storage, {
    CompanionClient? companionClient,
    TrafficMonitorNotifier? trafficMonitor,
  })  : _companionClient = companionClient,
        _trafficMonitor = trafficMonitor,
        super(const RouterDashboardState()) {
    unawaited(_hydrateFromCache());
    _startPeriodicRefresh();
  }

  /// Muat snapshot terakhir dari SharedPreferences agar Beranda tampil instan (< 0.2s).
  Future<void> _hydrateFromCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = json.decode(raw);
      if (decoded is! Map<String, dynamic>) return;
      if (state.devices.isNotEmpty) return;

      final wanMap = decoded['wanStatus'];
      final routerMap = decoded['routerStatus'];
      final devsRaw = decoded['devices'];
      final refreshedMs = (decoded['lastRefreshedMs'] as num?)?.toInt();

      final devices = devsRaw is List
          ? devsRaw.whereType<Map<String, dynamic>>().map(Device.fromJson).toList()
          : const <Device>[];
      final wanStatus = wanMap is Map<String, dynamic>
          ? WanStatus.fromJson(wanMap)
          : state.wanStatus;
      final routerStatus = routerMap is Map<String, dynamic>
          ? RouterStatus.fromJson(routerMap)
          : state.routerStatus;

      if (devices.isEmpty && routerStatus.modelName == null) return;

      state = state.copyWith(
        isLoading: false,
        wanStatus: wanStatus,
        routerStatus: routerStatus,
        devices: devices,
        lastRefreshed: refreshedMs != null
            ? DateTime.fromMillisecondsSinceEpoch(refreshedMs)
            : state.lastRefreshed,
      );
    } catch (_) {}
  }

  Future<void> _saveToCache(RouterDashboardState s) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = json.encode({
        'wanStatus': s.wanStatus.toJson(),
        'routerStatus': s.routerStatus.toJson(),
        'devices': s.devices.map((d) => d.toJson()).toList(),
        if (s.lastRefreshed != null)
          'lastRefreshedMs': s.lastRefreshed!.millisecondsSinceEpoch,
      });
      await prefs.setString(_cacheKey, payload);
    } catch (_) {}
  }

  /// Ambil hanya `/statistics.cgi` untuk laju live (dipanggil cepat saat tab Hub aktif).
  Future<void> pollTraffic() async {
    if (state.isRebooting || _trafficMonitor == null) return;
    try {
      final creds = await _storage.loadCredentials();
      if (creds == null) return;
      final html = await _client.get(
        '/statistics.cgi',
        username: creds.username,
        password: creds.password,
      );
      await _feedTraffic(NokiaParser.parseTrafficStats(html));
    } catch (_) {}
  }

  Future<void> _feedTraffic(Map<String, int>? traffic) async {
    final monitor = _trafficMonitor;
    if (monitor == null || traffic == null) return;
    final rx = traffic['inBytes'];
    final tx = traffic['outBytes'];
    if (rx == null || tx == null) return;
    await monitor.recordSample(inBytes: rx, outBytes: tx);
    _syncCompanionTraffic();
  }

  /// Sinkron data 24×7 dari PC pendamping (di latar, tidak menahan refresh).
  void _syncCompanionTraffic() {
    final companion = _companionClient;
    final monitor = _trafficMonitor;
    if (companion == null || monitor == null) return;
    final last = _lastCompanionTrafficSync;
    final now = DateTime.now();
    if (last != null && now.difference(last) < const Duration(seconds: 60)) {
      return;
    }
    _lastCompanionTrafficSync = now;
    companion.getTrafficStats().then(monitor.applyCompanionStats).catchError(
          (Object _) => monitor.applyCompanionStats(null),
        );
  }

  void _startPeriodicRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(
      AppConstants.dashboardRefreshInterval,
      (_) => refresh(isSilent: true),
    );
  }

  Future<String?> _tryGet(String path, String username, String password) async {
    try {
      return await _client.get(path, username: username, password: password);
    } catch (_) {
      return null;
    }
  }

  /// Fast-path opsional lewat PC pendamping (`/api/snapshot` 1× request JSON).
  Future<bool> _tryApplyCompanionSnapshot() async {
    final companion = _companionClient;
    if (companion == null) return false;
    final health = await companion.checkHealth();
    if (!health.isAvailable) return false;

    final snap = await companion.getRouterSnapshot();
    if (snap == null) return false;

    final devsRaw = snap['devices'];
    final wanMap = snap['wanStatus'];
    final routerMap = snap['routerStatus'];
    if (devsRaw is! List ||
        (wanMap is! Map<String, dynamic> && routerMap is! Map<String, dynamic>)) {
      return false;
    }

    var devices =
        devsRaw.whereType<Map<String, dynamic>>().map(Device.fromJson).toList();
    devices = await _enrichDevicesWithMetadata(devices);

    final wanStatus = wanMap is Map<String, dynamic>
        ? WanStatus.fromJson(wanMap)
        : state.wanStatus;
    final routerStatus = routerMap is Map<String, dynamic>
        ? RouterStatus.fromJson(routerMap)
        : state.routerStatus;

    if (routerStatus.trafficInBytes != null &&
        routerStatus.trafficOutBytes != null) {
      await _feedTraffic({
        'inBytes': routerStatus.trafficInBytes!,
        'outBytes': routerStatus.trafficOutBytes!,
      });
    }

    state = state.copyWith(
      isLoading: false,
      wanStatus: wanStatus,
      routerStatus: routerStatus,
      devices: devices,
      lastRefreshed: DateTime.now(),
      errorMessage: null,
    );
    await _saveToCache(state);
    return true;
  }

  /// Ambil data router terpadu (1× sync utama Perangkat + Statistik, plus throttling data statis).
  /// - Jalur cepat: `/api/snapshot` dari PC pendamping bila tersedia.
  /// - Jalur langsung: `/overview.cgi` + `/lan_status.cgi?wlan` + `/statistics.cgi` -> emit 1× bersamaan.
  /// - Data statis (`/device_status.cgi`, `/lan_status.cgi?lan`, `/wlan_config.cgi`): tiap 2 menit atau [forceFull].
  Future<void> refresh({bool isSilent = false, bool forceFull = false}) async {
    if (state.isRebooting || _isRefreshing) return;
    _isRefreshing = true;

    if (!isSilent && state.devices.isEmpty) {
      state = state.copyWith(isLoading: true, errorMessage: null);
    }

    try {
      // 1. Coba snapshot 1× request dari server pendamping (jika aktif & mendukung /api/snapshot)
      if (!forceFull &&
          await _tryApplyCompanionSnapshot() &&
          state.wifiConfigs.isNotEmpty) {
        return;
      }

      final creds = await _storage.loadCredentials();
      if (creds == null) {
        state = state.copyWith(
          isLoading: false,
          errorMessage: 'Kredensial belum tersimpan. Silakan login.',
        );
        return;
      }

      // ─── FASE 1 TERPADU: Overview + Perangkat + Statistik Trafik ───
      final overviewHtml = await _client.get(
        '/overview.cgi',
        username: creds.username,
        password: creds.password,
      );
      final parsedOverview = NokiaParser.parseOverview(overviewHtml);
      final overviewWan = NokiaParser.parseWanStatus(overviewHtml);
      final overviewDevices = NokiaParser.parseLanDevices(overviewHtml);

      final lanWlanHtml = await _tryGet(
        '/lan_status.cgi?wlan',
        creds.username,
        creds.password,
      );
      final statsHtml = await _tryGet(
        '/statistics.cgi',
        creds.username,
        creds.password,
      );

      var devices = lanWlanHtml != null
          ? NokiaParser.parseLanDevices(lanWlanHtml)
          : <Device>[];
      if (devices.isEmpty) {
        devices = overviewDevices;
      } else if (overviewDevices.isNotEmpty) {
        final existingMacs = devices.map((d) => d.mac.toLowerCase()).toSet();
        for (final od in overviewDevices) {
          if (!existingMacs.contains(od.mac.toLowerCase())) {
            devices.add(od);
          }
        }
      }

      devices = await _enrichDevicesWithMetadata(devices);

      final statsWan =
          statsHtml != null ? NokiaParser.parseWanStatus(statsHtml) : null;
      final traffic =
          statsHtml != null ? NokiaParser.parseTrafficStats(statsHtml) : null;
      await _feedTraffic(traffic);

      final primaryWan = WanStatus(
        isConnected: (statsWan?.isConnected ?? false) || overviewWan.isConnected,
        publicIp: statsWan?.publicIp ??
            overviewWan.publicIp ??
            state.wanStatus.publicIp,
        uptime: overviewWan.uptime ?? state.wanStatus.uptime,
        connectionType: statsWan?.connectionType ??
            overviewWan.connectionType ??
            state.wanStatus.connectionType,
        gponRxPower: state.wanStatus.gponRxPower,
        gponTxPower: state.wanStatus.gponTxPower,
        gponTemp: state.wanStatus.gponTemp,
      );

      final statsLanPorts = statsHtml != null
          ? NokiaParser.parseLanPorts(statsHtml)
          : const <LanPortStatus>[];

      final primaryRouter = RouterStatus(
        modelName: parsedOverview.modelName ?? state.routerStatus.modelName,
        firmwareVersion:
            parsedOverview.firmwareVersion ?? state.routerStatus.firmwareVersion,
        ipAddress: parsedOverview.ipAddress ?? creds.routerIp,
        serialNumber: state.routerStatus.serialNumber,
        hardwareVersion: state.routerStatus.hardwareVersion,
        chipset: state.routerStatus.chipset,
        uptimeSeconds: state.routerStatus.uptimeSeconds,
        cpuTemp: state.routerStatus.cpuTemp,
        memTotalKb: state.routerStatus.memTotalKb,
        memFreeKb: state.routerStatus.memFreeKb,
        gponTxPower: state.routerStatus.gponTxPower,
        gponTemp: state.routerStatus.gponTemp,
        deviceCount: devices.length,
        trafficInBytes:
            traffic?['inBytes'] ?? state.routerStatus.trafficInBytes,
        trafficOutBytes:
            traffic?['outBytes'] ?? state.routerStatus.trafficOutBytes,
        wifi24BytesReceived:
            traffic?['wifi24In'] ?? state.routerStatus.wifi24BytesReceived,
        wifi24BytesSent:
            traffic?['wifi24Out'] ?? state.routerStatus.wifi24BytesSent,
        wifi5BytesReceived:
            traffic?['wifi5In'] ?? state.routerStatus.wifi5BytesReceived,
        wifi5BytesSent:
            traffic?['wifi5Out'] ?? state.routerStatus.wifi5BytesSent,
        lanPorts: statsLanPorts.isNotEmpty
            ? statsLanPorts
            : state.routerStatus.lanPorts,
      );

      // Emit terpadu 1× agar Perangkat & Statistik langsung muncul bersamaan
      state = state.copyWith(
        isLoading: false,
        wanStatus: primaryWan,
        routerStatus: primaryRouter,
        devices: devices,
        lastRefreshed: DateTime.now(),
        errorMessage: null,
      );
      await _saveToCache(state);

      // ─── FASE 2 (THROTTLED): Hardware, Optik GPON, Port LAN & Config Wi-Fi ───
      final now = DateTime.now();
      final needsStatic = forceFull ||
          state.wifiConfigs.isEmpty ||
          _lastStaticFetch == null ||
          now.difference(_lastStaticFetch!) > const Duration(minutes: 2);
      if (!needsStatic) return;

      final deviceStatusHtml = await _tryGet(
        '/device_status.cgi',
        creds.username,
        creds.password,
      );
      final lanPortsHtml = await _tryGet(
        '/lan_status.cgi?lan',
        creds.username,
        creds.password,
      );
      final wlan24Html = await _tryGet(
        '/wlan_config.cgi',
        creds.username,
        creds.password,
      );
      final wlan5Html = await _tryGet(
        '/wlan_config.cgi?v=11ac',
        creds.username,
        creds.password,
      );

      final parsedDev = deviceStatusHtml != null
          ? NokiaParser.parseDeviceStatus(deviceStatusHtml, base: parsedOverview)
          : ParsedDeviceStatus(routerStatus: parsedOverview);

      var gponRx = parsedDev.gponRxPower;
      if (gponRx == null) {
        final gponHtml = await _tryGet(
          '/wan_status.cgi?gpon',
          creds.username,
          creds.password,
        );
        if (gponHtml != null) {
          gponRx = NokiaParser.parseGponRxPower(gponHtml);
        }
      }

      final wanStatus = WanStatus(
        isConnected: primaryWan.isConnected,
        publicIp: primaryWan.publicIp,
        uptime: parsedDev.routerStatus.uptimeSeconds != null
            ? Duration(seconds: parsedDev.routerStatus.uptimeSeconds!)
            : primaryWan.uptime,
        connectionType: primaryWan.connectionType,
        gponRxPower: gponRx ?? state.wanStatus.gponRxPower,
        gponTxPower: parsedDev.gponTxPower ?? state.wanStatus.gponTxPower,
        gponTemp: parsedDev.gponTemp ?? state.wanStatus.gponTemp,
      );

      final lanPorts = lanPortsHtml != null
          ? NokiaParser.parseLanPorts(lanPortsHtml)
          : primaryRouter.lanPorts;

      final decKey = _client.sessionKeys?.decKeyBytes;
      final decIv = _client.sessionKeys?.decIvBytes;
      final configs24 = wlan24Html != null
          ? NokiaParser.parseWlanConfig(
              wlan24Html,
              WifiBand.ghz24,
              decKey: decKey,
              decIv: decIv,
            )
          : state.wifiConfigs.where((w) => w.band == WifiBand.ghz24).toList();
      final configs5 = wlan5Html != null
          ? NokiaParser.parseWlanConfig(
              wlan5Html,
              WifiBand.ghz5,
              decKey: decKey,
              decIv: decIv,
            )
          : state.wifiConfigs.where((w) => w.band == WifiBand.ghz5).toList();
      final allWifi = [...configs24, ...configs5];

      final c24Main = configs24.where((w) => w.id == 1).firstOrNull;
      final c5Main = configs5.where((w) => w.id == 5).firstOrNull;
      final isSynced = c24Main != null &&
          c5Main != null &&
          c24Main.ssid == c5Main.ssid &&
          c24Main.psk == c5Main.psk;

      final routerStatus = RouterStatus(
        modelName: parsedDev.routerStatus.modelName ?? primaryRouter.modelName,
        firmwareVersion: parsedDev.routerStatus.firmwareVersion ??
            primaryRouter.firmwareVersion,
        ipAddress: parsedDev.routerStatus.ipAddress ?? creds.routerIp,
        serialNumber:
            parsedDev.routerStatus.serialNumber ?? state.routerStatus.serialNumber,
        hardwareVersion: parsedDev.routerStatus.hardwareVersion ??
            state.routerStatus.hardwareVersion,
        chipset: parsedDev.routerStatus.chipset ?? state.routerStatus.chipset,
        uptimeSeconds:
            parsedDev.routerStatus.uptimeSeconds ?? state.routerStatus.uptimeSeconds,
        cpuTemp: parsedDev.routerStatus.cpuTemp ?? state.routerStatus.cpuTemp,
        memTotalKb:
            parsedDev.routerStatus.memTotalKb ?? state.routerStatus.memTotalKb,
        memFreeKb:
            parsedDev.routerStatus.memFreeKb ?? state.routerStatus.memFreeKb,
        gponTxPower: parsedDev.gponTxPower ?? state.routerStatus.gponTxPower,
        gponTemp: parsedDev.gponTemp ?? state.routerStatus.gponTemp,
        deviceCount: devices.length,
        trafficInBytes: primaryRouter.trafficInBytes,
        trafficOutBytes: primaryRouter.trafficOutBytes,
        wifi24BytesReceived: primaryRouter.wifi24BytesReceived,
        wifi24BytesSent: primaryRouter.wifi24BytesSent,
        wifi5BytesReceived: primaryRouter.wifi5BytesReceived,
        wifi5BytesSent: primaryRouter.wifi5BytesSent,
        lanPorts: lanPorts,
      );

      _lastStaticFetch = DateTime.now();

      state = state.copyWith(
        isLoading: false,
        wanStatus: wanStatus,
        routerStatus: routerStatus,
        devices: devices,
        wifiConfigs: allWifi,
        smartWifiEnabled: isSynced,
        lastRefreshed: DateTime.now(),
        errorMessage: null,
      );
      await _saveToCache(state);
    } catch (e) {
      if (!isSilent) {
        state = state.copyWith(
          isLoading: false,
          errorMessage: 'Gagal menyegarkan data: $e',
        );
      }
    } finally {
      _isRefreshing = false;
    }
  }

  /// Memperkaya data perangkat dengan nama ramah, device_origins.json, dan deteksi perangkat baru.
  static const String _prefDeviceNamesByHost = 'device_names_by_host';
  static const String _prefDeviceNamesByIp = 'device_names_by_ip';
  static const String _prefCustomGroupsByHost = 'custom_device_groups_by_host';
  static const String _prefCustomGroupsByIp = 'custom_device_groups_by_ip';
  static const String _prefKnownDeviceHosts = 'known_device_hosts';

  static final RegExp _macLikeRegex =
      RegExp(r'^[0-9a-f]{2}([:-][0-9a-f]{2}){5}$', caseSensitive: false);
  static final RegExp _ipv4Regex = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');

  /// Returns a normalized lowercase hostname suitable for cross-MAC matching,
  /// or null if the hostname is generic/empty/MAC-like.
  static String? normalizeHostname(String? hostname) {
    if (hostname == null) return null;
    final trimmed = hostname.trim();
    if (trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    if (lower == '--' ||
        lower == '*' ||
        lower == 'unknown' ||
        lower == 'localhost' ||
        lower.startsWith('unknown_') ||
        lower.startsWith('unknown-') ||
        _macLikeRegex.hasMatch(lower)) {
      return null;
    }
    return lower;
  }

  /// Returns a trimmed IPv4 string suitable for cross-MAC matching,
  /// or null if empty/placeholder/loopback.
  static String? normalizeIp(String? ip) {
    if (ip == null) return null;
    final trimmed = ip.trim();
    if (trimmed.isEmpty ||
        trimmed == '--' ||
        trimmed == '0.0.0.0' ||
        trimmed == '127.0.0.1' ||
        !_ipv4Regex.hasMatch(trimmed)) {
      return null;
    }
    return trimmed;
  }

  /// Deduplicates devices that share the same non-generic hostname or LAN IP
  /// (e.g. randomized MAC or 2.4 GHz / 5 GHz band switching), preferring active
  /// entries and preserving resolved friendly names and group assignments.
  static List<Device> deduplicateDevices(List<Device> devices) {
    if (devices.length <= 1) return devices;

    final Map<String, List<Device>> groups = {};
    final List<String> groupOrder = [];
    final Map<String, String> hostToGroup = {};
    final Map<String, String> ipToGroup = {};

    for (final d in devices) {
      final normHost = normalizeHostname(d.hostname);
      final normIp = normalizeIp(d.ip);

      String? groupKey;
      if (normHost != null && hostToGroup.containsKey(normHost)) {
        groupKey = hostToGroup[normHost];
      } else if (normIp != null && ipToGroup.containsKey(normIp)) {
        groupKey = ipToGroup[normIp];
      }

      groupKey ??= normHost != null
          ? 'host:$normHost'
          : (normIp != null ? 'ip:$normIp' : 'mac:${d.mac.toLowerCase()}');

      if (!groups.containsKey(groupKey)) {
        groups[groupKey] = [];
        groupOrder.add(groupKey);
      }
      groups[groupKey]!.add(d);

      if (normHost != null) hostToGroup[normHost] = groupKey;
      if (normIp != null) ipToGroup[normIp] = groupKey;
    }

    int scoreDevice(Device d) {
      int score = 0;
      if (d.isActive) score += 10000;
      if ((d.friendlyName ?? '').trim().isNotEmpty) score += 1000;
      if (normalizeIp(d.ip) != null) score += 500;
      score += d.signalStrength ?? -100;
      return score;
    }

    return groupOrder.map((key) {
      final members = groups[key]!;
      if (members.length == 1) return members.first;

      members.sort((a, b) => scoreDevice(b).compareTo(scoreDevice(a)));
      final primary = members.first;

      String? mergedName = (primary.friendlyName ?? '').trim();
      if (mergedName.isEmpty) {
        mergedName = null;
        for (final m in members) {
          final candidate = (m.friendlyName ?? '').trim();
          if (candidate.isNotEmpty) {
            mergedName = candidate;
            break;
          }
        }
      }

      int? mergedGroupId = primary.groupId;
      if (mergedGroupId == null) {
        for (final m in members) {
          if (m.groupId != null) {
            mergedGroupId = m.groupId;
            break;
          }
        }
      }

      String? mergedIp = primary.ip;
      if (normalizeIp(mergedIp) == null) {
        for (final m in members) {
          if (normalizeIp(m.ip) != null) {
            mergedIp = m.ip;
            break;
          }
        }
      }

      String? mergedHostname = primary.hostname;
      if (normalizeHostname(mergedHostname) == null) {
        for (final m in members) {
          if (normalizeHostname(m.hostname) != null) {
            mergedHostname = m.hostname;
            break;
          }
        }
      }

      final mergedIsNew = members.every((m) => m.isNew);
      final mergedHasVpn = members.any((m) => m.hasVpn);

      return Device(
        mac: primary.mac,
        ip: mergedIp,
        hostname: mergedHostname,
        friendlyName: mergedName,
        band: primary.band,
        isActive: primary.isActive,
        signalStrength: primary.signalStrength,
        isNew: mergedIsNew,
        hasVpn: mergedHasVpn,
        groupId: mergedGroupId,
      );
    }).toList();
  }

  Map<String, dynamic> _decodeJsonMap(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = json.decode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return {};
  }

  Future<List<Device>> _enrichDevicesWithMetadata(List<Device> devs) async {
    final prefs = await SharedPreferences.getInstance();

    final nameMap = _decodeJsonMap(prefs.getString(AppConstants.prefDeviceNames));
    final hostNameMap = _decodeJsonMap(prefs.getString(_prefDeviceNamesByHost));
    final ipNameMap = _decodeJsonMap(prefs.getString(_prefDeviceNamesByIp));

    final customGroupMap =
        _decodeJsonMap(prefs.getString('custom_device_groups'));
    final hostGroupMap =
        _decodeJsonMap(prefs.getString(_prefCustomGroupsByHost));
    final ipGroupMap = _decodeJsonMap(prefs.getString(_prefCustomGroupsByIp));

    if (_cachedOriginMap == null) {
      try {
        final jsonStr =
            await rootBundle.loadString('assets/data/device_origins.json');
        _cachedOriginMap = json.decode(jsonStr);
      } catch (_) {
        _cachedOriginMap = {};
      }
    }
    final originMap = _cachedOriginMap!;

    final knownMacs = prefs.getStringList('known_device_macs') ?? [];
    final knownHosts = prefs.getStringList(_prefKnownDeviceHosts) ?? [];
    final isFirstLaunch = !prefs.containsKey('known_device_macs');
    final updatedKnownMacs = Set<String>.from(knownMacs);
    final updatedKnownHosts = Set<String>.from(knownHosts);

    bool namesBackfilled = false;
    bool groupsBackfilled = false;

    final enriched = devs.map((d) {
      final macLower = d.mac.toLowerCase();
      final normHost = normalizeHostname(d.hostname);
      final normIp = normalizeIp(d.ip);

      final nameByMac = nameMap[macLower] as String?;
      final nameByHost = normHost != null ? hostNameMap[normHost] as String? : null;
      final nameByIp = normIp != null ? ipNameMap[normIp] as String? : null;
      final friendlyName = (nameByMac != null && nameByMac.isNotEmpty)
          ? nameByMac
          : ((nameByHost != null && nameByHost.isNotEmpty)
              ? nameByHost
              : nameByIp);

      if (friendlyName != null && friendlyName.isNotEmpty) {
        if ((nameByMac == null || nameByMac.isEmpty)) {
          nameMap[macLower] = friendlyName;
          namesBackfilled = true;
        }
        if (normHost != null && (nameByHost == null || nameByHost.isEmpty)) {
          hostNameMap[normHost] = friendlyName;
          namesBackfilled = true;
        }
      }

      final customByMac = customGroupMap[macLower] is int
          ? customGroupMap[macLower] as int
          : null;
      final customByHost = normHost != null && hostGroupMap[normHost] is int
          ? hostGroupMap[normHost] as int
          : null;
      final customByIp = normIp != null && ipGroupMap[normIp] is int
          ? ipGroupMap[normIp] as int
          : null;
      final customGid = customByMac ?? customByHost ?? customByIp;

      if (customGid != null) {
        if (customByMac == null) {
          customGroupMap[macLower] = customGid;
          groupsBackfilled = true;
        }
        if (normHost != null && customByHost == null) {
          hostGroupMap[normHost] = customGid;
          groupsBackfilled = true;
        }
      }

      final defaultGid =
          originMap[macLower] is int ? originMap[macLower] as int : null;
      final groupId = customGid ?? defaultGid;

      final isKnownByHost = normHost != null && knownHosts.contains(normHost);
      final isNewDevice =
          !isFirstLaunch && !knownMacs.contains(macLower) && !isKnownByHost;
      updatedKnownMacs.add(macLower);
      if (normHost != null) updatedKnownHosts.add(normHost);

      return d.copyWith(
        friendlyName: (friendlyName != null && friendlyName.isNotEmpty)
            ? friendlyName
            : d.friendlyName,
        groupId: groupId ?? d.groupId,
        isNew: isNewDevice,
      );
    }).toList();

    await prefs.setStringList('known_device_macs', updatedKnownMacs.toList());
    await prefs.setStringList(_prefKnownDeviceHosts, updatedKnownHosts.toList());
    if (namesBackfilled) {
      await prefs.setString(AppConstants.prefDeviceNames, json.encode(nameMap));
      await prefs.setString(_prefDeviceNamesByHost, json.encode(hostNameMap));
    }
    if (groupsBackfilled) {
      await prefs.setString('custom_device_groups', json.encode(customGroupMap));
      await prefs.setString(_prefCustomGroupsByHost, json.encode(hostGroupMap));
    }

    return deduplicateDevices(enriched);
  }

  Future<void> setDeviceFriendlyName(String mac, String newName) async {
    final trimmed = newName.trim();
    final macLower = mac.toLowerCase();

    Device? target;
    for (final d in state.devices) {
      if (d.mac.toLowerCase() == macLower) {
        target = d;
        break;
      }
    }
    final normHost = target != null ? normalizeHostname(target.hostname) : null;
    final normIp = target != null ? normalizeIp(target.ip) : null;

    final prefs = await SharedPreferences.getInstance();
    final macMap = _decodeJsonMap(prefs.getString(AppConstants.prefDeviceNames));
    macMap[macLower] = trimmed;
    await prefs.setString(AppConstants.prefDeviceNames, json.encode(macMap));

    if (normHost != null) {
      final hostMap = _decodeJsonMap(prefs.getString(_prefDeviceNamesByHost));
      hostMap[normHost] = trimmed;
      await prefs.setString(_prefDeviceNamesByHost, json.encode(hostMap));
    }
    if (normIp != null) {
      final ipMap = _decodeJsonMap(prefs.getString(_prefDeviceNamesByIp));
      ipMap[normIp] = trimmed;
      await prefs.setString(_prefDeviceNamesByIp, json.encode(ipMap));
    }

    final updated = state.devices.map((d) {
      final matchesMac = d.mac.toLowerCase() == macLower;
      final matchesHost =
          normHost != null && normalizeHostname(d.hostname) == normHost;
      final matchesIp = normIp != null && normalizeIp(d.ip) == normIp;
      if (matchesMac || matchesHost || matchesIp) {
        return d.copyWith(friendlyName: trimmed);
      }
      return d;
    }).toList();

    state = state.copyWith(devices: deduplicateDevices(updated));
  }

  Future<void> setDeviceGroup(String mac, int groupId) async {
    final macLower = mac.toLowerCase();

    Device? target;
    for (final d in state.devices) {
      if (d.mac.toLowerCase() == macLower) {
        target = d;
        break;
      }
    }
    final normHost = target != null ? normalizeHostname(target.hostname) : null;
    final normIp = target != null ? normalizeIp(target.ip) : null;

    final prefs = await SharedPreferences.getInstance();
    final macMap = _decodeJsonMap(prefs.getString('custom_device_groups'));
    macMap[macLower] = groupId;
    await prefs.setString('custom_device_groups', json.encode(macMap));

    if (normHost != null) {
      final hostMap = _decodeJsonMap(prefs.getString(_prefCustomGroupsByHost));
      hostMap[normHost] = groupId;
      await prefs.setString(_prefCustomGroupsByHost, json.encode(hostMap));
    }
    if (normIp != null) {
      final ipMap = _decodeJsonMap(prefs.getString(_prefCustomGroupsByIp));
      ipMap[normIp] = groupId;
      await prefs.setString(_prefCustomGroupsByIp, json.encode(ipMap));
    }

    final updated = state.devices.map((d) {
      final matchesMac = d.mac.toLowerCase() == macLower;
      final matchesHost =
          normHost != null && normalizeHostname(d.hostname) == normHost;
      final matchesIp = normIp != null && normalizeIp(d.ip) == normIp;
      if (matchesMac || matchesHost || matchesIp) {
        return d.copyWith(groupId: groupId);
      }
      return d;
    }).toList();

    state = state.copyWith(devices: deduplicateDevices(updated));
  }

  /// Memperbarui konfigurasi SSID, Kata Sandi, Kanal, dan Keamanan Wi-Fi.
  Future<bool> updateWifiConfig({
    required int id,
    required String newSsid,
    String? newPsk,
    WifiBand? band,
    bool? enable,
    bool? isolation,
    String? channel,
    bool? autoChannel,
    String? securityMode,
    String? encryptionMode,
  }) async {
    if (newSsid.trim().isEmpty) return false;
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final isSimpleSsidPskOnly = enable == null &&
          isolation == null &&
          band == null &&
          channel == null &&
          autoChannel == null &&
          securityMode == null &&
          encryptionMode == null;

      // 1. Jika lewat companion service (hanya untuk ubah SSID/PSK sederhana saat port 8090 online & PSK tersedia)
      if (_companionClient != null &&
          isSimpleSsidPskOnly &&
          newPsk != null &&
          newPsk.isNotEmpty) {
        final health = await _companionClient.checkHealth();
        if (health.isAvailable && _companionClient.hasCompanion8090) {
          final res = await _companionClient.updateWifiConfig(
            id: id,
            ssid: newSsid.trim(),
            psk: newPsk,
          );
          if (res != null && res['success'] == true) {
            await refresh();
            return true;
          }
        }
      }

      // 2. Eksekusi langsung ke router Nokia G-1425G-B
      final creds = await _storage.loadCredentials();
      if (creds == null) throw Exception('Kredensial belum tersimpan');

      final targetBand = band ?? (id >= 5 ? WifiBand.ghz5 : WifiBand.ghz24);
      await _client.updateWlanEntryDirect(
        id: id,
        band: targetBand,
        ssid: newSsid.trim(),
        psk: newPsk,
        enable: enable,
        isolation: isolation,
        channel: channel,
        autoChannel: autoChannel,
        securityMode: securityMode,
        encryptionMode: encryptionMode,
        username: creds.username,
        password: creds.password,
      );

      await refresh();
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Gagal memperbarui Wi-Fi: $e',
      );
      return false;
    }
  }

  /// Aktifkan / nonaktifkan satu pita Wi-Fi (2.4 GHz atau 5 GHz).
  Future<bool> toggleWifiBand(WifiConfig wifi, bool enable) async {
    return updateWifiConfig(
      id: wifi.id,
      newSsid: wifi.ssid,
      band: wifi.band,
      enable: enable,
    );
  }

  /// Aktifkan / atur jaringan Wi-Fi Tamu (SSID Slot 2 dengan Client Isolation aktif).
  Future<bool> toggleGuestWifi({
    required bool enable,
    String? ssid,
    String? psk,
  }) async {
    final existingGuest = state.guestWifi;
    final mainSsid = state.primary24Ghz?.ssid ?? 'Home_WiFi';
    final targetSsid = (ssid != null && ssid.trim().isNotEmpty)
        ? ssid.trim()
        : (existingGuest != null && !existingGuest.ssid.startsWith('ALHN-')
            ? existingGuest.ssid
            : '${mainSsid}_Guest');

    return updateWifiConfig(
      id: 2,
      band: WifiBand.ghz24,
      newSsid: targetSsid,
      newPsk: psk,
      enable: enable,
      isolation: true,
    );
  }

  /// Smart Wi-Fi:
  /// - ON: sinkronisasi SSID & Password pita 5 GHz (ID 5) mengikuti 2.4 GHz (ID 1).
  /// - OFF: pisahkan SSID pita 5 GHz (ID 5) dengan akhiran `_5G` di modem agar permanen.
  Future<bool> toggleSmartWifi(bool enable) async {
    final w24 = state.primary24Ghz;
    final w5 = state.primary5Ghz;
    if (w24 == null) return false;

    if (enable) {
      final ok = await updateWifiConfig(
        id: 5,
        band: WifiBand.ghz5,
        newSsid: w24.ssid,
        newPsk: w24.psk,
        enable: true,
      );
      if (ok) {
        state = state.copyWith(smartWifiEnabled: true);
      }
      return ok;
    }

    // Mode terpisah: ubah SSID 5 GHz jika masih identik dengan 2.4 GHz
    if (w5 != null && w5.ssid == w24.ssid) {
      final separatedSsid =
          w24.ssid.endsWith('_5G') ? '${w24.ssid}_5GHz' : '${w24.ssid}_5G';
      final ok = await updateWifiConfig(
        id: 5,
        band: WifiBand.ghz5,
        newSsid: separatedSsid,
        newPsk: w5.psk ?? w24.psk,
        enable: w5.isEnabled,
      );
      if (ok) {
        state = state.copyWith(smartWifiEnabled: false);
      }
      return ok;
    }

    state = state.copyWith(smartWifiEnabled: false);
    return true;
  }

  /// Ubah kanal (Auto atau manual) untuk pita Wi-Fi tertentu langsung di router Nokia.
  Future<bool> updateWifiChannel({
    required WifiConfig wifi,
    required bool autoChannel,
    int? channel,
  }) async {
    return updateWifiConfig(
      id: wifi.id,
      newSsid: wifi.ssid,
      band: wifi.band,
      autoChannel: autoChannel,
      channel: autoChannel ? 'Auto' : (channel?.toString() ?? 'Auto'),
    );
  }

  /// Ubah mode keamanan (WPA2 / WPA3 / WPA2+WPA3) langsung di router Nokia.
  Future<bool> updateWifiSecurity({
    required WifiConfig wifi,
    required String securityMode,
    String? encryptionMode,
  }) async {
    return updateWifiConfig(
      id: wifi.id,
      newSsid: wifi.ssid,
      band: wifi.band,
      securityMode: securityMode,
      encryptionMode: encryptionMode ??
          (securityMode == 'WPA3' ? 'SAE' : 'AESEncryption'),
    );
  }

  /// Uji Ping diagnostik langsung ke Router Gateway & Internet.
  Future<PingDiagnosticResult> runDiagnosticsPing() async {
    final routerMs = await _client.measureRouterLatencyMs();
    int? internetMs;
    try {
      final sw = Stopwatch()..start();
      await http
          .get(Uri.parse('https://1.1.1.1/cdn-cgi/trace'))
          .timeout(const Duration(seconds: 4));
      sw.stop();
      internetMs = sw.elapsedMilliseconds;
    } catch (_) {}

    return PingDiagnosticResult(
      routerLatencyMs: routerMs,
      internetLatencyMs: internetMs,
    );
  }

  /// Reboot router Nokia resmi via `/reboot.cgi?reboot` + polling hingga kembali online.
  Future<void> rebootRouter() async {
    final creds = await _storage.loadCredentials();
    if (creds == null) {
      state = state.copyWith(
        errorMessage: 'Kredensial router belum tersimpan. Silakan login ulang.',
      );
      return;
    }

    state = state.copyWith(isRebooting: true, errorMessage: null);

    try {
      await _client.rebootDirect(
        username: creds.username,
        password: creds.password,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        isRebooting: false,
        errorMessage: 'Perintah reboot gagal dikirim: $e',
      );
      return;
    }

    _rebootTimer?.cancel();
    _rebootPollBusy = false;
    final startTime = DateTime.now();
    _rebootTimer = Timer.periodic(AppConstants.rebootPollInterval, (timer) async {
      if (!mounted) {
        timer.cancel();
        return;
      }

      final elapsed = DateTime.now().difference(startTime);
      if (elapsed > AppConstants.rebootPollTimeout) {
        timer.cancel();
        _rebootTimer = null;
        if (!mounted) return;
        state = state.copyWith(
          isRebooting: false,
          errorMessage: 'Waktu tunggu reboot habis. Periksa koneksi Wi-Fi rumah.',
        );
        return;
      }

      // Abaikan login sukses pada fase awal saat router baru mulai turun.
      if (elapsed < AppConstants.rebootPollInterval * 3) return;

      if (_rebootPollBusy) return;
      _rebootPollBusy = true;

      final checkClient = NokiaClient(host: creds.routerIp);
      try {
        final success = await checkClient.login(creds.username, creds.password);
        if (success) {
          timer.cancel();
          _rebootTimer = null;
          _client.invalidateSession();
          if (!mounted) return;
          state = state.copyWith(isRebooting: false);
          await refresh();
        }
      } catch (_) {
      } finally {
        checkClient.dispose();
        _rebootPollBusy = false;
      }
    });
  }

  void clearError() => state = state.copyWith(errorMessage: null);

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _rebootTimer?.cancel();
    super.dispose();
  }
}
