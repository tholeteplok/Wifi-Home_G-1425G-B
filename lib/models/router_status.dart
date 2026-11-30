/// Status satu port fisik LAN Ethernet (LAN 1–4) pada router Nokia G-1425G-B.
class LanPortStatus {
  final int port;
  final bool isUp;
  final String speed; // '1000', '100', '10', 'Auto'
  final String duplex; // 'Full', 'Half', 'Auto'
  final int bytesReceived;
  final int bytesSent;

  const LanPortStatus({
    required this.port,
    required this.isUp,
    this.speed = 'Auto',
    this.duplex = 'Auto',
    this.bytesReceived = 0,
    this.bytesSent = 0,
  });

  String get speedLabel => isUp ? '$speed Mbps ($duplex)' : 'Tidak Terhubung';

  Map<String, dynamic> toJson() {
    return {
      'port': port,
      'isUp': isUp,
      'speed': speed,
      'duplex': duplex,
      'bytesReceived': bytesReceived,
      'bytesSent': bytesSent,
    };
  }

  factory LanPortStatus.fromJson(Map<String, dynamic> json) {
    return LanPortStatus(
      port: (json['port'] as num?)?.toInt() ?? 0,
      isUp: json['isUp'] as bool? ?? false,
      speed: json['speed']?.toString() ?? 'Auto',
      duplex: json['duplex']?.toString() ?? 'Auto',
      bytesReceived: (json['bytesReceived'] as num?)?.toInt() ?? 0,
      bytesSent: (json['bytesSent'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Model status router dan kesehatan hardware Nokia G-1425G-B secara keseluruhan.
class RouterStatus {
  final String? modelName;
  final String? firmwareVersion;
  final String? ipAddress;

  // Identitas & Metrik Hardware (/device_status.cgi)
  final String? serialNumber;
  final String? hardwareVersion;
  final String? chipset;
  final int? uptimeSeconds;
  final double? cpuTemp;
  final int? memTotalKb;
  final int? memFreeKb;

  // Metrik Optik GPON lanjutan
  final double? gponTxPower;
  final double? gponTemp;

  /// Jumlah perangkat aktif terhubung.
  final int deviceCount;

  /// Trafik WAN hari ini/kumulatif (bytes masuk/keluar).
  final int? trafficInBytes;
  final int? trafficOutBytes;

  /// Trafik per pita Wi-Fi dari /statistics.cgi
  final int? wifi24BytesReceived;
  final int? wifi24BytesSent;
  final int? wifi5BytesReceived;
  final int? wifi5BytesSent;

  /// Status Port LAN 1–4 dari /lan_status.cgi
  final List<LanPortStatus> lanPorts;

  const RouterStatus({
    this.modelName,
    this.firmwareVersion,
    this.ipAddress,
    this.serialNumber,
    this.hardwareVersion,
    this.chipset,
    this.uptimeSeconds,
    this.cpuTemp,
    this.memTotalKb,
    this.memFreeKb,
    this.gponTxPower,
    this.gponTemp,
    this.deviceCount = 0,
    this.trafficInBytes,
    this.trafficOutBytes,
    this.wifi24BytesReceived,
    this.wifi24BytesSent,
    this.wifi5BytesReceived,
    this.wifi5BytesSent,
    this.lanPorts = const [],
  });

  String get trafficInFormatted => formatBytes(trafficInBytes);
  String get trafficOutFormatted => formatBytes(trafficOutBytes);

  int? get memUsagePercent {
    if (memTotalKb == null || memFreeKb == null || memTotalKb == 0) return null;
    final used = memTotalKb! - memFreeKb!;
    return ((used / memTotalKb!) * 100).round().clamp(0, 100);
  }

  String get uptimeFormatted {
    if (uptimeSeconds == null) return '--';
    final d = Duration(seconds: uptimeSeconds!);
    if (d.inDays > 0) {
      return '${d.inDays}h ${d.inHours.remainder(24)}j';
    }
    if (d.inHours > 0) {
      return '${d.inHours}j ${d.inMinutes.remainder(60)}m';
    }
    return '${d.inMinutes}m';
  }

  int get wifi24TotalBytes =>
      (wifi24BytesReceived ?? 0) + (wifi24BytesSent ?? 0);

  int get wifi5TotalBytes => (wifi5BytesReceived ?? 0) + (wifi5BytesSent ?? 0);

  int get lanTotalBytes => lanPorts.fold<int>(
        0,
        (sum, p) => sum + p.bytesReceived + p.bytesSent,
      );

  static String formatBytes(int? bytes) {
    if (bytes == null) return '--';
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)}GB';
  }

  Map<String, dynamic> toJson() {
    return {
      if (modelName != null) 'modelName': modelName,
      if (firmwareVersion != null) 'firmwareVersion': firmwareVersion,
      if (ipAddress != null) 'ipAddress': ipAddress,
      if (serialNumber != null) 'serialNumber': serialNumber,
      if (hardwareVersion != null) 'hardwareVersion': hardwareVersion,
      if (chipset != null) 'chipset': chipset,
      if (uptimeSeconds != null) 'uptimeSeconds': uptimeSeconds,
      if (cpuTemp != null) 'cpuTemp': cpuTemp,
      if (memTotalKb != null) 'memTotalKb': memTotalKb,
      if (memFreeKb != null) 'memFreeKb': memFreeKb,
      if (gponTxPower != null) 'gponTxPower': gponTxPower,
      if (gponTemp != null) 'gponTemp': gponTemp,
      'deviceCount': deviceCount,
      if (trafficInBytes != null) 'trafficInBytes': trafficInBytes,
      if (trafficOutBytes != null) 'trafficOutBytes': trafficOutBytes,
      if (wifi24BytesReceived != null)
        'wifi24BytesReceived': wifi24BytesReceived,
      if (wifi24BytesSent != null) 'wifi24BytesSent': wifi24BytesSent,
      if (wifi5BytesReceived != null) 'wifi5BytesReceived': wifi5BytesReceived,
      if (wifi5BytesSent != null) 'wifi5BytesSent': wifi5BytesSent,
      'lanPorts': lanPorts.map((p) => p.toJson()).toList(),
    };
  }

  factory RouterStatus.fromJson(Map<String, dynamic> json) {
    final portsRaw = json['lanPorts'];
    final lanPorts = portsRaw is List
        ? portsRaw
            .whereType<Map<String, dynamic>>()
            .map(LanPortStatus.fromJson)
            .toList()
        : const <LanPortStatus>[];
    return RouterStatus(
      modelName: json['modelName'] as String?,
      firmwareVersion: json['firmwareVersion'] as String?,
      ipAddress: json['ipAddress'] as String?,
      serialNumber: json['serialNumber'] as String?,
      hardwareVersion: json['hardwareVersion'] as String?,
      chipset: json['chipset'] as String?,
      uptimeSeconds: (json['uptimeSeconds'] as num?)?.toInt(),
      cpuTemp: (json['cpuTemp'] as num?)?.toDouble(),
      memTotalKb: (json['memTotalKb'] as num?)?.toInt(),
      memFreeKb: (json['memFreeKb'] as num?)?.toInt(),
      gponTxPower: (json['gponTxPower'] as num?)?.toDouble(),
      gponTemp: (json['gponTemp'] as num?)?.toDouble(),
      deviceCount: (json['deviceCount'] as num?)?.toInt() ?? 0,
      trafficInBytes: (json['trafficInBytes'] as num?)?.toInt(),
      trafficOutBytes: (json['trafficOutBytes'] as num?)?.toInt(),
      wifi24BytesReceived: (json['wifi24BytesReceived'] as num?)?.toInt(),
      wifi24BytesSent: (json['wifi24BytesSent'] as num?)?.toInt(),
      wifi5BytesReceived: (json['wifi5BytesReceived'] as num?)?.toInt(),
      wifi5BytesSent: (json['wifi5BytesSent'] as num?)?.toInt(),
      lanPorts: lanPorts,
    );
  }
}
