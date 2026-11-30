import 'dart:math' as math;
import 'dart:typed_data';

import '../../core/constants/app_constants.dart';
import '../../models/device.dart';
import '../../models/group.dart';
import '../../models/router_status.dart';
import '../../models/wan_status.dart';
import '../../models/wifi_config.dart';
import 'nokia_crypto.dart';

/// Hasil parsing konfigurasi DHCP & DNS dari `/lan_ipv4.cgi`.
class LanIpv4DnsConfig {
  final String primaryDns;
  final String secondaryDns;
  final Map<String, String> formFields;
  final bool requiresRebootOnDnsChange;
  final bool isDnsLockedByIsp;

  const LanIpv4DnsConfig({
    required this.primaryDns,
    required this.secondaryDns,
    required this.formFields,
    this.requiresRebootOnDnsChange = false,
    this.isDnsLockedByIsp = false,
  });

  bool get isAdGuardActive => primaryDns == AppConstants.companionLanHost;
}

/// Hasil parsing /device_status.cgi (Hardware & Optik GPON).
class ParsedDeviceStatus {
  final RouterStatus routerStatus;
  final double? gponRxPower;
  final double? gponTxPower;
  final double? gponTemp;

  const ParsedDeviceStatus({
    required this.routerStatus,
    this.gponRxPower,
    this.gponTxPower,
    this.gponTemp,
  });
}

/// Hasil parsing /parental_control.cgi (Profil Grup & Perangkat).
class ParsedParentalControl {
  final List<DeviceGroup> groups;
  final List<Device> devices;

  const ParsedParentalControl({
    required this.groups,
    required this.devices,
  });
}

/// Parser HTML/JS dari halaman CGI router Nokia G-1425G-B.
///
/// Nokia tidak memakai JSON API — semua data terbenam dalam HTML sebagai
/// variabel JavaScript. Parser ini menggunakan balanced scanner & regex defensif:
/// kegagalan satu field TIDAK boleh menjatuhkan seluruh layar.
class NokiaParser {
  NokiaParser._();

  // ─────────────────────────────────────────────
  // WAN STATUS
  // ─────────────────────────────────────────────

  /// Parse /show_wan_status.cgi?ipv4, /overview.cgi, atau /statistics.cgi -> WanStatus.
  static WanStatus parseWanStatus(String html) {
    bool isConnected = false;
    String? publicIp;
    Duration? uptime;
    String? connectionType;

    try {
      // 1. Cek var wan_conns (dari /statistics.cgi) — prioritaskan koneksi INTERNET
      final wanConnsBlock = _extractVarBlock(html, 'wan_conns', '[', ']');
      if (wanConnsBlock != null) {
        final internetMatch = RegExp(
          r'\{[^{}]*Name\s*:\s*["\x27][^"\x27]*INTERNET[^"\x27]*["\x27][\s\S]*?\}(?=\s*[,\]]|\s*\}\])',
          caseSensitive: false,
        ).firstMatch(wanConnsBlock);

        final targetSlice = internetMatch?.group(0) ?? wanConnsBlock;
        final connSt = _extractField(targetSlice, ['ConnectionStatus']);
        if (connSt != null) {
          isConnected = connSt.toLowerCase() == 'connected';
        }
        final ip = _extractField(targetSlice, ['ExternalIPAddress']);
        if (ip != null && _isValidIpv4(ip)) {
          publicIp = ip;
        }
        connectionType = _extractField(targetSlice, ['ConnectionType']);
      }

      // 2. Cek var WanStatus = {"gwwanup":1,"ExternalIPAddress":"..."} (dari /overview.cgi)
      final wanStatusBlock = _extractVarBlock(html, 'WanStatus', '{', '}');
      if (wanStatusBlock != null) {
        final gwUp = _extractField(wanStatusBlock, ['gwwanup']);
        if (gwUp != null) {
          isConnected = gwUp == '1';
        }
        final extIp = _extractField(wanStatusBlock, ['ExternalIPAddress']);
        if (extIp != null && _isValidIpv4(extIp)) {
          publicIp = extIp;
        }
      }

      // 3. Fallback pola standar /show_wan_status.cgi?ipv4 & test format
      if (!isConnected) {
        final statusMatch =
            RegExp(r'ConnectionStatus["\x27\s:]+([^"<,\s}\x27]+)')
                .firstMatch(html);
        if (statusMatch != null) {
          isConnected = statusMatch.group(1)?.toLowerCase() == 'connected';
        }
      }

      if (publicIp == null) {
        final ipMatch = RegExp(
          r'ExternalIPAddress["\x27\s:]*["\x27]?([0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3})',
        ).firstMatch(html);
        publicIp = ipMatch?.group(1);
      }

      final uptimeMatch =
          RegExp(r'\bUp?[Tt]ime["\x27\s:]+(\d+)').firstMatch(html);
      if (uptimeMatch != null) {
        final secs = int.tryParse(uptimeMatch.group(1) ?? '');
        if (secs != null) uptime = Duration(seconds: secs);
      }

      connectionType ??= RegExp(
        r'ConnectionType["\x27\s:]*["\x27]?([^"<,\s}\x27]+)',
      ).firstMatch(html)?.group(1);
    } catch (_) {}

    return WanStatus(
      isConnected: isConnected,
      publicIp: publicIp,
      uptime: uptime,
      connectionType: connectionType,
    );
  }

  /// Parse daya optik Rx (dBm) dari /wan_status.cgi?gpon atau /device_status.cgi.
  static double? parseGponRxPower(String html) {
    try {
      final match = RegExp(r'RXPower["\x27\s:]*["\x27]?(-?[\d.]+)')
          .firstMatch(html);
      if (match != null) {
        final raw = double.tryParse(match.group(1) ?? '');
        if (raw == null) return null;
        return _normalizeGponDbm(raw);
      }
    } catch (_) {}
    return null;
  }

  static double _normalizeGponDbm(double raw, {bool isTx = false}) {
    // Jika firmware mengembalikan dBm langsung (negatif atau <= 20)
    if (raw <= 20) return raw;
    // Jika raw DDM integer positif (mis. 1129 -> 0.1 uW = 10*log10(raw/10000) = -9.47 dBm,
    // atau TXPower 182490 -> 0.01 uW = 10*log10(raw/100000) = +2.61 dBm)
    final divisor = (isTx && raw > 20000) ? 100000.0 : 10000.0;
    if (raw <= 0) return raw;
    return 10.0 * (math.log(raw / divisor) / math.ln10);
  }

  // ─────────────────────────────────────────────
  // DEVICE STATUS & HARDWARE (/device_status.cgi)
  // ─────────────────────────────────────────────

  /// Parse /device_status.cgi -> metrik hardware + optik GPON lengkap.
  static ParsedDeviceStatus parseDeviceStatus(
    String html, {
    RouterStatus? base,
  }) {
    String? model = base?.modelName;
    String? firmware = base?.firmwareVersion;
    String? serial = base?.serialNumber;
    String? hardware = base?.hardwareVersion;
    String? chipset = base?.chipset;
    int? uptimeSeconds = base?.uptimeSeconds;
    double? cpuTemp = base?.cpuTemp;
    int? memTotalKb = base?.memTotalKb;
    int? memFreeKb = base?.memFreeKb;
    double? gponRx;
    double? gponTx;
    double? gponTemp;

    try {
      final devBlock = _extractVarBlock(html, 'dev_info', '{', '}');
      if (devBlock != null) {
        model = _extractField(devBlock, ['ModelName', 'ProductClass']) ?? model;
        firmware =
            _extractField(devBlock, ['SoftwareVersion', 'FirmwareVersion']) ??
                firmware;
        serial = _extractField(devBlock, ['SerialNumber']) ?? serial;
        hardware = _extractField(devBlock, ['HardwareVersion']) ?? hardware;
        chipset = _extractField(devBlock, ['X_ASB_COM_Chipset']) ?? chipset;
        final up = int.tryParse(_extractField(devBlock, ['UpTime']) ?? '');
        if (up != null) uptimeSeconds = up;
      }

      final memBlock = _extractVarBlock(html, 'mem_info', '{', '}');
      if (memBlock != null) {
        memTotalKb =
            int.tryParse(_extractField(memBlock, ['Total']) ?? '') ?? memTotalKb;
        memFreeKb =
            int.tryParse(_extractField(memBlock, ['Free']) ?? '') ?? memFreeKb;
      }

      final cpuMatch =
          RegExp(r'CPUTemp["\x27\s:]*["\x27]?([\d.]+)').firstMatch(html);
      if (cpuMatch != null) {
        cpuTemp = double.tryParse(cpuMatch.group(1) ?? '') ?? cpuTemp;
      }

      final gponBlock = _extractVarBlock(html, 'gpon_status', '{', '}');
      if (gponBlock != null) {
        final rxRaw = double.tryParse(
          RegExp(r'\bRXPower\s*:\s*["\x27]?(-?[\d.]+)')
                  .firstMatch(gponBlock)
                  ?.group(1) ??
              '',
        );
        if (rxRaw != null) gponRx = _normalizeGponDbm(rxRaw);

        final txRaw = double.tryParse(
          RegExp(r'\bTXPower\s*:\s*["\x27]?(-?[\d.]+)')
                  .firstMatch(gponBlock)
                  ?.group(1) ??
              '',
        );
        if (txRaw != null) gponTx = _normalizeGponDbm(txRaw, isTx: true);

        final tempRaw = double.tryParse(
          RegExp(r'\bTransceiverTemperature\s*:\s*["\x27]?(-?[\d.]+)')
                  .firstMatch(gponBlock)
                  ?.group(1) ??
              '',
        );
        if (tempRaw != null) {
          gponTemp = tempRaw > 500 ? tempRaw / 256.0 : tempRaw;
        }
      }
    } catch (_) {}

    return ParsedDeviceStatus(
      routerStatus: RouterStatus(
        modelName: model ?? 'Nokia G-1425G-B',
        firmwareVersion: firmware,
        ipAddress: base?.ipAddress ?? '192.168.1.254',
        serialNumber: serial,
        hardwareVersion: hardware,
        chipset: chipset,
        uptimeSeconds: uptimeSeconds,
        cpuTemp: cpuTemp,
        memTotalKb: memTotalKb,
        memFreeKb: memFreeKb,
        gponTxPower: gponTx,
        gponTemp: gponTemp,
        deviceCount: base?.deviceCount ?? 0,
        trafficInBytes: base?.trafficInBytes,
        trafficOutBytes: base?.trafficOutBytes,
        wifi24BytesReceived: base?.wifi24BytesReceived,
        wifi24BytesSent: base?.wifi24BytesSent,
        wifi5BytesReceived: base?.wifi5BytesReceived,
        wifi5BytesSent: base?.wifi5BytesSent,
        lanPorts: base?.lanPorts ?? const [],
      ),
      gponRxPower: gponRx,
      gponTxPower: gponTx,
      gponTemp: gponTemp,
    );
  }

  // ─────────────────────────────────────────────
  // PERANGKAT TERHUBUNG
  // ─────────────────────────────────────────────

  /// Parse daftar perangkat dari /lan_status.cgi?wlan, /overview.cgi, /parental_control.cgi,
  /// atau format test legacy `var Station = [...]`.
  static List<Device> parseLanDevices(String html) {
    final devices = <Device>[];
    final aliasMap = <String, String>{};
    final aliasHostMap = <String, String>{};

    try {
      // Ekstrak alias_cfg (jika tersedia di /lan_status.cgi?wlan)
      final aliasBlock = _extractVarBlock(html, 'alias_cfg', '[', ']');
      if (aliasBlock != null) {
        for (final objStr in _splitTopLevelObjects(aliasBlock)) {
          final mac = _extractField(objStr, ['MACAddress', 'Mac', 'mac'])
              ?.toLowerCase();
          final alias = _extractField(objStr, ['HostAlias']);
          final hostName = _extractField(objStr, ['HostName', 'hostname']);
          if (mac != null && mac.isNotEmpty) {
            if (alias != null && alias.isNotEmpty) {
              aliasMap[mac] = alias;
            }
            if (hostName != null &&
                hostName.isNotEmpty &&
                !hostName.startsWith('Unknown_')) {
              aliasHostMap[mac] = hostName;
            }
          }
        }
      }

      // Sumber 1: var device_cfg = [...] (/lan_status.cgi?wlan) atau var deviceCfg = [...] (/parental_control.cgi)
      String? arrayBlock = _extractVarBlock(html, 'device_cfg', '[', ']') ??
          _extractVarBlock(html, 'deviceCfg', '[', ']');
      var isOverviewDeviceList = false;

      // Sumber 2: "Device_list":[...] (/overview.cgi — hanya berisi perangkat online saat ini)
      if (arrayBlock == null) {
        final devListIdx = html.indexOf('"Device_list"');
        if (devListIdx >= 0) {
          final bracketStart = html.indexOf('[', devListIdx);
          if (bracketStart >= 0) {
            arrayBlock = _extractBalanced(html, bracketStart, '[', ']');
            isOverviewDeviceList = arrayBlock != null;
          }
        }
      }

      // Sumber 3: Legacy test format `var Station = [...]`
      if (arrayBlock == null) {
        final legacyMatch =
            RegExp(r'var\s+\w*[Ss]tation\w*\s*=\s*(\[[\s\S]*?\]);')
                .firstMatch(html);
        arrayBlock = legacyMatch?.group(1);
        isOverviewDeviceList = arrayBlock != null;
      }

      final seenMacs = <String>{};
      if (arrayBlock != null) {
        for (final objStr in _splitTopLevelObjects(arrayBlock)) {
          final device = _parseStationObject(
            objStr,
            aliasMap: aliasMap,
            defaultActiveIfMissing: isOverviewDeviceList,
          );
          if (device != null && seenMacs.add(device.mac)) {
            devices.add(device);
          }
        }
      }

      // Gabungkan riwayat perangkat yang pernah terhubung (alias_cfg) sebagai Offline
      if (aliasBlock != null) {
        for (final objStr in _splitTopLevelObjects(aliasBlock)) {
          final mac = _extractField(objStr, ['MACAddress', 'Mac', 'mac'])
              ?.toLowerCase();
          if (mac == null || mac.isEmpty || !seenMacs.add(mac)) continue;
          final alias = aliasMap[mac];
          final hostName = aliasHostMap[mac];
          devices.add(
            Device(
              mac: mac,
              hostname: hostName,
              friendlyName: alias,
              band: DeviceBand.unknown,
              isActive: false,
            ),
          );
        }
      }
    } catch (_) {}

    return devices;
  }

  /// Hapus nested array (mis. `lan_statusV6:[...]`) sebelum membaca field top-level
  /// agar field `Active` di dalam sub-objek tidak menimpa `Active` milik perangkat utama.
  static String _stripNestedArrays(String obj) {
    final buf = StringBuffer();
    int bracketDepth = 0;
    String? inQuote;
    bool escaped = false;

    for (int i = 0; i < obj.length; i++) {
      final ch = obj[i];
      if (escaped) {
        if (bracketDepth == 0) buf.write(ch);
        escaped = false;
        continue;
      }
      if (ch == r'\' && inQuote != null) {
        if (bracketDepth == 0) buf.write(ch);
        escaped = true;
        continue;
      }
      if (ch == '"' || ch == "'") {
        if (inQuote == null) {
          inQuote = ch;
        } else if (inQuote == ch) {
          inQuote = null;
        }
        if (bracketDepth == 0) buf.write(ch);
        continue;
      }
      if (inQuote == null) {
        if (ch == '[') {
          bracketDepth++;
          continue;
        }
        if (ch == ']' && bracketDepth > 0) {
          bracketDepth--;
          continue;
        }
      }
      if (bracketDepth == 0) {
        buf.write(ch);
      }
    }
    return buf.toString();
  }

  static Device? _parseStationObject(
    String obj, {
    Map<String, String> aliasMap = const {},
    bool defaultActiveIfMissing = false,
  }) {
    try {
      final topObj = _stripNestedArrays(obj);
      String? mac = _extractField(topObj, ['MACAddress', 'Mac', 'mac']);
      if (mac == null || mac.isEmpty) return null;

      mac = mac.toLowerCase();
      final ip = _extractField(topObj, ['IPAddress', 'ip', 'IP']);
      var hostname = _extractField(topObj, ['HostName', 'hostname', 'Name']);
      if (hostname != null && hostname.startsWith('Unknown_')) {
        hostname = null;
      }

      final bandStr = _extractField(
        topObj,
        ['InterfaceType', 'Band', 'band', 'Radio'],
      );
      final signalStr = _extractField(topObj, ['Signal', 'RSSI', 'rssi']);
      final activeStr = _extractField(topObj, ['Active', 'active', 'Status']);

      final band = _mapDeviceBand(bandStr);
      final signal = int.tryParse(signalStr ?? '');
      final bool isActive;
      if (activeStr == null) {
        isActive = defaultActiveIfMissing;
      } else {
        final lower = activeStr.toLowerCase();
        isActive = activeStr == '1' || lower == 'true' || lower == 'online';
      }

      final alias = aliasMap[mac];

      return Device(
        mac: mac,
        ip: ip,
        hostname: (hostname != null && hostname.isNotEmpty) ? hostname : null,
        friendlyName: (alias != null && alias.isNotEmpty) ? alias : null,
        band: band,
        isActive: isActive,
        signalStrength: signal,
      );
    } catch (_) {
      return null;
    }
  }

  static DeviceBand _mapDeviceBand(String? bandStr) {
    if (bandStr == null || bandStr.isEmpty) return DeviceBand.unknown;
    final lower = bandStr.toLowerCase();
    if (lower.contains('eth') || lower == '0') {
      return DeviceBand.wired;
    }
    if (lower.contains('11ac') ||
        lower.contains('11ax') ||
        lower.contains('5g') ||
        lower.contains('5')) {
      return DeviceBand.wifi5ghz;
    }
    if (lower.contains('2.4') ||
        lower.contains('24') ||
        lower.contains('11n') ||
        lower.contains('11g') ||
        lower.contains('11b') ||
        lower.contains('802.11')) {
      return DeviceBand.wifi24ghz;
    }
    return DeviceBand.unknown;
  }

  // ─────────────────────────────────────────────
  // LAN PORTS (/lan_status.cgi?lan)
  // ─────────────────────────────────────────────

  /// Parse status fisik Port LAN 1–4 dari `var lan_ether = { ... }`.
  static List<LanPortStatus> parseLanPorts(String html) {
    final ports = <LanPortStatus>[];
    try {
      final etherBlock = _extractVarBlock(html, 'lan_ether', '{', '}');
      if (etherBlock == null) return ports;

      final entries = _splitTopLevelMapEntries(etherBlock);
      for (final entry in entries.entries) {
        final portNum = int.tryParse(entry.key);
        if (portNum == null) continue;
        final body = entry.value;
        final statusStr = _extractField(body, ['Status']) ?? '';
        final isUp = statusStr.toLowerCase() == 'up';
        final speed = _extractField(
              body,
              ['X_ALU_COM_CurMaxBitRate', 'MaxBitRate'],
            ) ??
            'Auto';
        final duplex = _extractField(
              body,
              ['X_ALU_COM_CurDuplexMode', 'DuplexMode'],
            ) ??
            'Auto';
        final rx = int.tryParse(_extractField(body, ['BytesReceived']) ?? '') ?? 0;
        final tx = int.tryParse(_extractField(body, ['BytesSent']) ?? '') ?? 0;

        ports.add(
          LanPortStatus(
            port: portNum,
            isUp: isUp,
            speed: speed,
            duplex: duplex,
            bytesReceived: rx,
            bytesSent: tx,
          ),
        );
      }
      ports.sort((a, b) => a.port.compareTo(b.port));
    } catch (_) {}
    return ports;
  }

  // ─────────────────────────────────────────────
  // ROUTER STATUS (/overview.cgi)
  // ─────────────────────────────────────────────

  /// Parse /overview.cgi -> RouterStatus dasar.
  static RouterStatus parseOverview(String html) {
    String? model;
    String? firmware;

    try {
      final modelMatch =
          RegExp(r'(?:ModelName|ProductClass)["\x27\s:]*["\x27]?([^"<,\n}\x27]+)')
              .firstMatch(html);
      model = modelMatch?.group(1)?.trim();

      final fwMatch = RegExp(
        r'[Ff]irmware[Vv]ersion["\x27\s:]*["\x27]?([^"<,\n}\x27]+)',
      ).firstMatch(html);
      firmware = fwMatch?.group(1)?.trim();
    } catch (_) {}

    return RouterStatus(
      modelName: model ?? 'Nokia G-1425G-B',
      firmwareVersion: firmware,
      ipAddress: '192.168.1.254',
    );
  }

  // ─────────────────────────────────────────────
  // WLAN CONFIG (/wlan_config.cgi)
  // ─────────────────────────────────────────────

  /// Parse /wlan_config.cgi atau /wlan_config.cgi?v=11ac -> list WifiConfig.
  ///
  /// Menggunakan balanced-brace scanner agar sub-objek bersarang seperti `psks:{1:{...}}`
  /// tidak memotong blok entri. Jika [decKey] dan [decIv] disediakan,
  /// sandi Wi-Fi (`PreSharedKey`) otomatis didekripsi.
  static List<WifiConfig> parseWlanConfig(
    String html,
    WifiBand band, {
    Uint8List? decKey,
    Uint8List? decIv,
  }) {
    final configs = <WifiConfig>[];

    try {
      final configBlock = _extractVarBlock(html, 'wlan_config', '{', '}');
      if (configBlock == null) return configs;

      final entries = _splitTopLevelMapEntries(configBlock);
      for (final mapEntry in entries.entries) {
        final id = int.tryParse(mapEntry.key);
        if (id == null) continue;

        final entry = mapEntry.value;
        final ssid = _extractField(entry, ['SSID']);
        if (ssid == null || ssid.isEmpty) continue;

        final enable = _extractField(entry, ['Enable']);
        final channel = _extractField(entry, ['ChannelsInUse', 'Channel']);
        final autoCh = _extractField(entry, ['AutoChannelEnable']);
        final adv = _extractField(entry, ['SSIDAdvertisementEnabled']);
        final iso = _extractField(entry, ['IsolationEnable']);
        final sync5g = _extractField(entry, ['X_ALU_COM_Sync_SSID_to_5G']);
        final beaconType = _extractField(entry, ['BeaconType']);
        final wpaEnc = _extractField(entry, ['WPAEncryptionModes']);

        // Ekstrak & dekripsi PreSharedKey
        String? psk;
        final pskMatch = RegExp(r'PreSharedKey\s*:\s*["\x27]([^"\x27]+)["\x27]')
            .firstMatch(entry);
        if (pskMatch != null) {
          final rawPsk = pskMatch.group(1)!.trim();
          if (decKey != null && decIv != null && rawPsk.isNotEmpty) {
            final decrypted = NokiaCrypto.aesDecrypt(decKey, decIv, rawPsk);
            if (decrypted.isNotEmpty && decrypted != rawPsk) {
              psk = decrypted;
            }
          }
        }

        configs.add(
          WifiConfig(
            id: id,
            band: band,
            ssid: ssid,
            psk: psk,
            isEnabled: enable != '0',
            channel: channel,
            autoChannel: autoCh != '0',
            isAdvertised: adv != '0',
            isIsolation: iso == '1',
            securityMode: _formatSecurityMode(beaconType),
            encryptionMode: _formatEncryptionMode(wpaEnc),
            syncTo5G: sync5g == '1',
          ),
        );
      }
    } catch (_) {}

    return configs;
  }

  static String _formatSecurityMode(String? beaconType) {
    switch (beaconType) {
      case '11i':
        return 'WPA2 Personal';
      case 'WPAand11i':
        return 'WPA/WPA2 Personal';
      case 'WPA3':
        return 'WPA3 Personal';
      case '11iandWPA3':
        return 'WPA2/WPA3 Personal';
      case 'None':
        return 'Terbuka (Open)';
      default:
        return 'WPA2 Personal';
    }
  }

  static String _formatEncryptionMode(String? enc) {
    if (enc == null) return 'AES';
    if (enc.contains('TKIPandAES')) return 'TKIP/AES';
    if (enc.contains('AES')) return 'AES';
    return enc;
  }

  // ─────────────────────────────────────────────
  // STATISTIK TRAFIK (/statistics.cgi)
  // ─────────────────────────────────────────────

  /// Parse statistik trafik WAN & Wi-Fi dari /statistics.cgi.
  /// Mengembalikan map `{inBytes, outBytes, wifi24In, wifi24Out, wifi5In, wifi5Out}`.
  static Map<String, int>? parseTrafficStats(String html) {
    try {
      int totalIn = 0;
      int totalOut = 0;
      bool foundWan = false;

      // 1. Format asli Nokia: var wan_conns = [...]
      final wanConnsBlock = _extractVarBlock(html, 'wan_conns', '[', ']');
      if (wanConnsBlock != null) {
        final rxMatches = RegExp(r'EthernetBytesReceived\s*:\s*(\d+)')
            .allMatches(wanConnsBlock);
        final txMatches =
            RegExp(r'EthernetBytesSent\s*:\s*(\d+)').allMatches(wanConnsBlock);
        for (final m in rxMatches) {
          totalIn += int.tryParse(m.group(1) ?? '') ?? 0;
          foundWan = true;
        }
        for (final m in txMatches) {
          totalOut += int.tryParse(m.group(1) ?? '') ?? 0;
          foundWan = true;
        }
      }

      // 2. Fallback format sederhana / unit test
      if (!foundWan) {
        final inMatch =
            RegExp(r'BytesReceived["\x27\s:]+(\d+)').firstMatch(html);
        final outMatch =
            RegExp(r'BytesSent["\x27\s:]+(\d+)').firstMatch(html);
        if (inMatch != null && outMatch != null) {
          totalIn = int.parse(inMatch.group(1)!);
          totalOut = int.parse(outMatch.group(1)!);
          foundWan = true;
        }
      }

      // 3. Per-radio Wi-Fi bytes dari var wlan_status
      int wifi24In = 0;
      int wifi24Out = 0;
      int wifi5In = 0;
      int wifi5Out = 0;
      final wlanStatBlock = _extractVarBlock(html, 'wlan_status', '{', '}');
      if (wlanStatBlock != null) {
        final entries = _splitTopLevelMapEntries(wlanStatBlock);
        for (final e in entries.entries) {
          final id = int.tryParse(e.key);
          if (id == null) continue;
          final rx = int.tryParse(
                RegExp(r'BytesReceived\s*:\s*(\d+)')
                        .firstMatch(e.value)
                        ?.group(1) ??
                    '',
              ) ??
              0;
          final tx = int.tryParse(
                RegExp(r'BytesSent\s*:\s*(\d+)')
                        .firstMatch(e.value)
                        ?.group(1) ??
                    '',
              ) ??
              0;
          if (id >= 1 && id <= 4) {
            wifi24In += rx;
            wifi24Out += tx;
          } else if (id >= 5 && id <= 8) {
            wifi5In += rx;
            wifi5Out += tx;
          }
        }
      }

      if (!foundWan &&
          wifi24In == 0 &&
          wifi24Out == 0 &&
          wifi5In == 0 &&
          wifi5Out == 0) {
        return null;
      }

      return {
        'inBytes': totalIn,
        'outBytes': totalOut,
        'wifi24In': wifi24In,
        'wifi24Out': wifi24Out,
        'wifi5In': wifi5In,
        'wifi5Out': wifi5Out,
      };
    } catch (_) {
      return null;
    }
  }

  // ─────────────────────────────────────────────
  // PARENTAL CONTROL (/parental_control.cgi)
  // ─────────────────────────────────────────────

  /// Parse profil grup, jadwal tidur, filter URL, dan perangkat dari /parental_control.cgi.
  static ParsedParentalControl parseParentalControl(String html) {
    final groups = <DeviceGroup>[];
    final devices = parseLanDevices(html);

    try {
      final pcBlock = _extractVarBlock(html, 'parentalCtrlList', '{', '}');
      if (pcBlock == null) {
        return ParsedParentalControl(groups: groups, devices: devices);
      }

      final npcIdx = pcBlock.indexOf('NPCProfileList');
      if (npcIdx < 0) {
        return ParsedParentalControl(groups: groups, devices: devices);
      }

      final listStart = pcBlock.indexOf('[', npcIdx);
      if (listStart < 0) {
        return ParsedParentalControl(groups: groups, devices: devices);
      }

      final npcArrayStr = _extractBalanced(pcBlock, listStart, '[', ']');
      if (npcArrayStr == null) {
        return ParsedParentalControl(groups: groups, devices: devices);
      }

      for (final profileObj in _splitTopLevelObjects(npcArrayStr)) {
        final oid = int.tryParse(_extractField(profileObj, ['_oid']) ?? '') ?? 0;
        final name = _extractField(profileObj, ['Name']) ?? 'Grup';
        final access = _extractField(profileObj, ['AccessInternet']);
        final homeGroup = _extractField(profileObj, ['HomeGroup']);

        // Devices di profil ini
        final macs = <String>[];
        final rawDevs = <Map<String, dynamic>>[];
        final devArr = _extractNamedArray(profileObj, 'Device');
        if (devArr != null) {
          for (final devObj in _splitTopLevelObjects(devArr)) {
            final dOid = int.tryParse(_extractField(devObj, ['_oid']) ?? '');
            final dMac = _extractField(devObj, ['MACAddress'])?.toLowerCase();
            final dIp = _extractField(devObj, ['X_ASB_COM_IPAddress']);
            final dSt = int.tryParse(
                  _extractField(devObj, ['X_ASB_COM_Status']) ?? '',
                ) ??
                1;
            if (dMac != null && dMac.isNotEmpty) {
              macs.add(dMac);
              rawDevs.add({
                '_oid': dOid,
                'MACAddress': dMac,
                'X_ASB_COM_IPAddress': dIp,
                'X_ASB_COM_Status': dSt,
              });
            }
          }
        }

        // Schedule (Bedtime)
        GroupSchedule? schedule;
        final schedArr = _extractNamedArray(profileObj, 'Schedule');
        if (schedArr != null) {
          for (final sObj in _splitTopLevelObjects(schedArr)) {
            final isBed = _extractField(sObj, ['IsBedtime']);
            if (isBed == '1' || schedule == null) {
              final sOid = int.tryParse(_extractField(sObj, ['_oid']) ?? '');
              final start = _extractField(sObj, ['StartTime']) ?? '22:00';
              final end = _extractField(sObj, ['EndTime']) ?? '06:00';
              final en = _extractField(sObj, ['Enable']) == '1';
              final daysStr =
                  _extractField(sObj, ['DayOfWeek']) ?? '0,1,2,3,4,5,6';
              final dayTokens = daysStr.split(',').map((e) => e.trim()).toSet();

              schedule = GroupSchedule(
                oid: sOid,
                startTime: _normalizeTime(start),
                endTime: _normalizeTime(end),
                activeDays: [
                  dayTokens.contains('1'),
                  dayTokens.contains('2'),
                  dayTokens.contains('3'),
                  dayTokens.contains('4'),
                  dayTokens.contains('5'),
                  dayTokens.contains('6'),
                  dayTokens.contains('0') || dayTokens.contains('7'),
                ],
                isEnabled: en,
              );
              if (isBed == '1') break;
            }
          }
        }

        // UrlFilter
        bool urlFilterEnabled = false;
        int blockedUrlCount = 0;
        final blockedUrls = <Map<String, dynamic>>[];
        final urlFilterArr = _extractNamedArray(profileObj, 'UrlFilter');
        if (urlFilterArr != null) {
          for (final ufObj in _splitTopLevelObjects(urlFilterArr)) {
            urlFilterEnabled =
                _extractField(ufObj, ['UrlFilterEnable']) == '1' ||
                    urlFilterEnabled;
            blockedUrlCount += int.tryParse(
                  _extractField(ufObj, ['BlockedUrlNumber']) ?? '',
                ) ??
                0;
            final urlAddrArr = _extractNamedArray(ufObj, 'UrlAddress');
            if (urlAddrArr != null) {
              for (final uObj in _splitTopLevelObjects(urlAddrArr)) {
                final uOid = int.tryParse(_extractField(uObj, ['_oid']) ?? '');
                final addr = _extractField(uObj, ['Address']);
                if (addr != null && addr.isNotEmpty) {
                  blockedUrls.add({'oid': uOid, 'address': addr});
                }
              }
            }
          }
        }

        groups.add(
          DeviceGroup(
            oid: oid,
            name: name,
            hasInternet: access != '0',
            isHomeGroup: homeGroup == '1',
            deviceMacs: macs,
            rawDevices: rawDevs,
            sleepSchedule: schedule,
            urlFilterEnabled: urlFilterEnabled,
            blockedUrlCount: blockedUrlCount,
            blockedUrls: blockedUrls,
          ),
        );
      }
    } catch (_) {}

    return ParsedParentalControl(groups: groups, devices: devices);
  }

  static String _normalizeTime(String t) {
    final parts = t.split(':');
    if (parts.length != 2) return t;
    final h = parts[0].trim().padLeft(2, '0');
    final m = parts[1].trim().padLeft(2, '0');
    return '$h:$m';
  }

  // ─────────────────────────────────────────────
  // Session & Security Tokens
  // ─────────────────────────────────────────────

  /// Deteksi apakah halaman adalah halaman login (sesi mati).
  static bool isLoginPage(String html) {
    return html.contains('loginform') ||
        html.contains('js_glb/crypto_page.js') ||
        (html.contains('var pubkey') && html.contains('login.cgi'));
  }

  /// Ekstrak `csrf_token` dari HTML halaman router.
  static String? extractCsrfToken(String html) {
    return RegExp(r'csrf_token=([a-zA-Z0-9]+)').firstMatch(html)?.group(1) ??
        RegExp(r'name="csrf_token"\s+value="([a-zA-Z0-9]+)"')
            .firstMatch(html)
            ?.group(1);
  }

  /// Ekstrak `var pubkey` PEM dari HTML halaman router.
  static String? extractPubkey(String html) {
    final match = RegExp(r"var pubkey\s*=\s*'([^']+)'").firstMatch(html);
    if (match == null) return null;
    return match
        .group(1)!
        .replaceAll(r'\\n', '\n')
        .replaceAll(r'\n', '\n')
        .replaceAll(r'\', '');
  }

  /// Ekstrak konfigurasi DHCP & DNS dari `/lan_ipv4.cgi` (`var ipv4_config = {...}`).
  static LanIpv4DnsConfig parseLanIpv4DnsConfig(String html) {
    String primaryDns = AppConstants.defaultRouterIp;
    String secondaryDns = '';

    final cfgBlock = _extractVarBlock(html, 'ipv4_config', '{', '}');
    final intfBlock = _extractVarBlock(html, 'ipv4_intf', '{', '}');
    if (cfgBlock != null) {
      final dnsRaw = _extractField(cfgBlock, ['DNSServers']) ?? '';
      final parts = dnsRaw
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (parts.isNotEmpty) primaryDns = parts[0];
      if (parts.length > 1) secondaryDns = parts[1];
    }

    final extractedIp = _extractField(intfBlock ?? '', ['IPInterfaceIPAddress']) ??
        _extractField(cfgBlock ?? '', ['IPInterfaceIPAddress']);
    final extractedMask =
        _extractField(intfBlock ?? '', ['IPInterfaceSubnetMask']) ??
            _extractField(
              cfgBlock ?? '',
              ['IPInterfaceSubnetMask', 'SubnetMask'],
            );
    final extractedStart = _extractField(cfgBlock ?? '', ['MinAddress']);
    final extractedEnd = _extractField(cfgBlock ?? '', ['MaxAddress']);
    final rawLease = _extractField(cfgBlock ?? '', ['DHCPLeaseTime']);
    final rawLeaseInt = rawLease != null ? int.tryParse(rawLease) : null;
    final extractedLease = rawLeaseInt != null && rawLeaseInt > 1440
        ? (rawLeaseInt ~/ 60).toString()
        : rawLease;

    final requiresRebootOnDnsChange =
        _extractField(cfgBlock ?? '', ['X_ASB_COM_RebootONTAfterDNSChange']) ==
            '1';
    final isDnsLockedByIsp = RegExp(
      r'function\s+DisableInputElements\s*\(\s*\)\s*\{[^}]*(?:disable_lanipv4|disableLanDns)\s*\(',
      caseSensitive: false,
    ).hasMatch(html);

    final defaultedKeys = <String>{
      if (extractedIp == null) 'ethIpAddress',
      if (extractedMask == null) 'ethSubnetMask',
      'dhcpEnable',
      if (extractedStart == null) 'dhcpEthStart',
      if (extractedEnd == null) 'dhcpEthEnd',
      if (extractedLease == null) 'dhcpLeasedTime',
    };

    final formFields = <String, String>{
      'ethIpAddress': extractedIp ?? AppConstants.defaultRouterIp,
      'ethSubnetMask': extractedMask ?? AppConstants.defaultSubnetMask,
      'dhcpEnable': 'on',
      'dhcpEthStart': extractedStart ?? AppConstants.defaultDhcpStart,
      'dhcpEthEnd': extractedEnd ?? AppConstants.defaultDhcpEnd,
      'dhcpLeasedTime': extractedLease ?? AppConstants.defaultDhcpLeaseMinutes,
      'firstDns': primaryDns,
      'secondDns': secondaryDns,
      'isReboot_1': '0',
    };

    void put(String k, String v) {
      if (!formFields.containsKey(k) || defaultedKeys.remove(k)) {
        formFields[k] = v;
      }
    }

    // Baca input tersembunyi/tambahan dari HTML jika ada agar form identik dengan web asli
    final inputRx = RegExp(r'<input\b([^>]+)>', caseSensitive: false);
    final nameRx = RegExp(r'''name\s*=\s*["']([^"']+)["']''', caseSensitive: false);
    final valRx = RegExp(r'''value\s*=\s*["']([^"']*)["']''', caseSensitive: false);
    final typeRx = RegExp(r'''type\s*=\s*["']([^"']+)["']''', caseSensitive: false);

    for (final m in inputRx.allMatches(html)) {
      final attrs = m.group(1) ?? '';
      if (RegExp(r'\bdisabled\b', caseSensitive: false).hasMatch(attrs)) {
        continue;
      }
      final name = nameRx.firstMatch(attrs)?.group(1);
      if (name == null || name.isEmpty || name == 'csrf_token') continue;
      final type = (typeRx.firstMatch(attrs)?.group(1) ?? 'text').toLowerCase();
      if ((type == 'checkbox' || type == 'radio') &&
          !RegExp(r'\bchecked\b', caseSensitive: false).hasMatch(attrs)) {
        continue;
      }
      final val = valRx.firstMatch(attrs)?.group(1);
      if (val != null && val.isNotEmpty) {
        put(name, val);
      } else if (type == 'checkbox' || type == 'radio') {
        put(name, 'on');
      }
    }

    // Baca semua elemen <select name="...">...</select> beserta <option selected>
    final selectRx = RegExp(
      r'''<select\b([^>]*)>([\s\S]*?)</select>''',
      caseSensitive: false,
    );
    final optRx = RegExp(
      r'''<option\b([^>]*)>''',
      caseSensitive: false,
    );
    for (final sm in selectRx.allMatches(html)) {
      final sAttrs = sm.group(1) ?? '';
      if (RegExp(r'\bdisabled\b', caseSensitive: false).hasMatch(sAttrs)) {
        continue;
      }
      final sName = nameRx.firstMatch(sAttrs)?.group(1);
      if (sName == null || sName.isEmpty) continue;
      final body = sm.group(2) ?? '';
      String? selectedVal;
      String? firstVal;
      for (final om in optRx.allMatches(body)) {
        final oAttrs = om.group(1) ?? '';
        final oVal = valRx.firstMatch(oAttrs)?.group(1);
        if (oVal == null) continue;
        firstVal ??= oVal;
        if (RegExp(r'\bselected\b', caseSensitive: false).hasMatch(oAttrs)) {
          selectedVal = oVal;
          break;
        }
      }
      final chosen = selectedVal ?? firstVal;
      if (chosen != null) {
        put(sName, chosen);
      }
    }

    return LanIpv4DnsConfig(
      primaryDns: primaryDns,
      secondaryDns: secondaryDns,
      formFields: formFields,
      requiresRebootOnDnsChange: requiresRebootOnDnsChange,
      isDnsLockedByIsp: isDnsLockedByIsp,
    );
  }

  /// Ekstrak field mentah untuk konfigurasi form `/wlan_config.cgi`.
  static Map<String, String> extractWlanRawFields(String html, int targetId) {
    final result = <String, String>{};
    final configBlock = _extractVarBlock(html, 'wlan_config', '{', '}');
    if (configBlock == null) return result;
    final entries = _splitTopLevelMapEntries(configBlock);
    final entry = entries['$targetId'];
    if (entry == null) return result;

    const keys = [
      'RadioEnabled',
      'Standard',
      'X_CT_COM_ChannelWidth',
      'Channel',
      'AutoChannelEnable',
      'TransmitPower',
      'X_ASB_COM_BaseCfg_GlobalMaxAssoc',
      'X_ASB_COM_VirtualIfCfg_MaxAssoc',
      'SSID',
      'Enable',
      'SSIDAdvertisementEnabled',
      'X_ASB_COM_routeMode',
      'IsolationEnable',
      'BeaconType',
      'WPAAuthenticationMode',
      'WPAEncryptionModes',
      'WPSEnable',
      'WPSMode',
      'X_ALU_COM_Sync_SSID_to_5G',
    ];
    for (final k in keys) {
      final val = _extractField(entry, [k]);
      if (val != null) result[k] = val;
    }
    return result;
  }

  // ─────────────────────────────────────────────
  // Balanced Scanner & Helpers
  // ─────────────────────────────────────────────

  static String? _extractVarBlock(
    String html,
    String varName,
    String openChar,
    String closeChar,
  ) {
    final pattern = RegExp('var\\s+$varName\\s*=');
    final match = pattern.firstMatch(html);
    if (match == null) return null;
    final startIdx = html.indexOf(openChar, match.end);
    if (startIdx < 0) return null;
    return _extractBalanced(html, startIdx, openChar, closeChar);
  }

  static String? _extractNamedArray(String block, String fieldName) {
    final pattern = RegExp('["\x27]?$fieldName["\x27]?\\s*:');
    final match = pattern.firstMatch(block);
    if (match == null) return null;
    final startIdx = block.indexOf('[', match.end);
    if (startIdx < 0) return null;
    return _extractBalanced(block, startIdx, '[', ']');
  }

  static String? _extractBalanced(
    String source,
    int openIndex,
    String openChar,
    String closeChar,
  ) {
    int depth = 0;
    String? inQuote;
    bool escaped = false;

    for (int i = openIndex; i < source.length; i++) {
      final ch = source[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (ch == r'\' && inQuote != null) {
        escaped = true;
        continue;
      }
      if (ch == '"' || ch == "'") {
        if (inQuote == null) {
          inQuote = ch;
        } else if (inQuote == ch) {
          inQuote = null;
        }
        continue;
      }
      if (inQuote != null) continue;

      if (ch == openChar) {
        depth++;
      } else if (ch == closeChar) {
        depth--;
        if (depth == 0) {
          return source.substring(openIndex, i + 1);
        }
      }
    }
    return null;
  }

  static List<String> _splitTopLevelObjects(String arrayStr) {
    final objs = <String>[];
    int i = 0;
    while (i < arrayStr.length) {
      final idx = arrayStr.indexOf('{', i);
      if (idx < 0) break;
      final obj = _extractBalanced(arrayStr, idx, '{', '}');
      if (obj == null) break;
      objs.add(obj);
      i = idx + obj.length;
    }
    return objs;
  }

  static Map<String, String> _splitTopLevelMapEntries(String mapBlock) {
    final result = <String, String>{};
    // Pastikan kita scan di dalam kurung kurawal terluar
    final innerStart = mapBlock.indexOf('{');
    if (innerStart < 0) return result;

    int i = innerStart + 1;
    final entryKeyPattern = RegExp(r'["\x27]?(\d+)["\x27]?\s*:\s*\{');
    while (i < mapBlock.length) {
      final match = entryKeyPattern.matchAsPrefix(mapBlock, i) ??
          entryKeyPattern.firstMatch(mapBlock.substring(i));
      if (match == null) break;

      final absMatchStart =
          entryKeyPattern.matchAsPrefix(mapBlock, i) != null
              ? i
              : i + match.start;
      final braceIdx = mapBlock.indexOf('{', absMatchStart);
      if (braceIdx < 0) break;

      final obj = _extractBalanced(mapBlock, braceIdx, '{', '}');
      if (obj == null) break;
      result[match.group(1)!] = obj;
      i = braceIdx + obj.length;
    }
    return result;
  }

  static String? _extractField(String obj, List<String> keys) {
    for (final key in keys) {
      final pattern = RegExp(
        '(?:^|[,{\\s])["\x27]?$key["\x27]?\\s*:\\s*(?:"((?:\\\\.|[^"\\\\])*)"|\x27((?:\\\\.|[^\x27\\\\])*)\x27|([^,"\'<}\\n]+))',
        multiLine: true,
      );
      final match = pattern.firstMatch(obj);
      if (match != null) {
        final raw = match.group(1) ?? match.group(2) ?? match.group(3);
        if (raw == null) return null;
        return raw
            .replaceAll(r"\'", "'")
            .replaceAll(r'\"', '"')
            .replaceAll(r'\\', r'\')
            .trim();
      }
    }
    return null;
  }

  static bool _isValidIpv4(String ip) {
    return ip.isNotEmpty && ip != '0.0.0.0' && RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(ip);
  }
}
