/// Model status WAN / koneksi internet router Nokia.
class WanStatus {
  final bool isConnected;
  final String? publicIp;
  final Duration? uptime;
  final String? connectionType; // PPPoE, DHCP, IP_Routed, dsb.

  /// Status optik GPON (daya Rx dan Tx dalam dBm). Null jika tidak tersedia.
  final double? gponRxPower;
  final double? gponTxPower;
  final double? gponTemp;

  const WanStatus({
    required this.isConnected,
    this.publicIp,
    this.uptime,
    this.connectionType,
    this.gponRxPower,
    this.gponTxPower,
    this.gponTemp,
  });

  /// Apakah daya optik dalam rentang sehat (-8 hingga -27 dBm tipikal GPON).
  bool get isOpticalHealthy {
    if (gponRxPower == null) return true; // tidak ada data = tidak masalah
    return gponRxPower! >= -27 && gponRxPower! <= -8;
  }

  String get uptimeFormatted {
    if (uptime == null) return '--';
    final d = uptime!.inDays;
    final h = uptime!.inHours.remainder(24);
    final m = uptime!.inMinutes.remainder(60);
    if (d > 0) return '${d}h ${h}j';
    if (h > 0) return '${h}j ${m}m';
    return '${m}m';
  }

  Map<String, dynamic> toJson() {
    return {
      'isConnected': isConnected,
      if (publicIp != null) 'publicIp': publicIp,
      if (uptime != null) 'uptimeSeconds': uptime!.inSeconds,
      if (connectionType != null) 'connectionType': connectionType,
      if (gponRxPower != null) 'gponRxPower': gponRxPower,
      if (gponTxPower != null) 'gponTxPower': gponTxPower,
      if (gponTemp != null) 'gponTemp': gponTemp,
    };
  }

  factory WanStatus.fromJson(Map<String, dynamic> json) {
    final uptimeSec = (json['uptimeSeconds'] as num?)?.toInt();
    return WanStatus(
      isConnected: json['isConnected'] as bool? ?? false,
      publicIp: json['publicIp'] as String?,
      uptime: uptimeSec != null ? Duration(seconds: uptimeSec) : null,
      connectionType: json['connectionType'] as String?,
      gponRxPower: (json['gponRxPower'] as num?)?.toDouble(),
      gponTxPower: (json['gponTxPower'] as num?)?.toDouble(),
      gponTemp: (json['gponTemp'] as num?)?.toDouble(),
    );
  }
}
