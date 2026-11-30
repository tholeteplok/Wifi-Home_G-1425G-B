/// Model perangkat yang terhubung ke jaringan Nokia G-1425G-B.
class Device {
  final String mac;
  final String? ip;
  final String? hostname;

  /// Nama yang diberikan pengguna (disimpan lokal, tidak ke router).
  final String? friendlyName;

  final DeviceBand band;
  final bool isActive;
  final int? signalStrength; // dBm atau 0-100 tergantung firmware

  /// Apakah perangkat ini baru pertama kali terlihat.
  final bool isNew;

  /// Apakah terdeteksi menggunakan VPN (dari AdGuard/layanan pendamping).
  final bool hasVpn;

  /// ID grup parental (dari device_origins.json atau router).
  final int? groupId;

  const Device({
    required this.mac,
    this.ip,
    this.hostname,
    this.friendlyName,
    this.band = DeviceBand.unknown,
    this.isActive = true,
    this.signalStrength,
    this.isNew = false,
    this.hasVpn = false,
    this.groupId,
  });

  /// Nama tampil: friendlyName → hostname → MAC (fallback)
  String get displayName {
    if (friendlyName != null && friendlyName!.isNotEmpty) return friendlyName!;
    if (hostname != null && hostname!.isNotEmpty) return hostname!;
    return mac.toUpperCase();
  }

  /// Nama grup ramah
  String get groupLabel {
    switch (groupId) {
      case 1:
        return 'Rumah';
      case 2:
        return 'Anak';
      case 3:
        return 'Tamu';
      default:
        return groupId != null ? 'Grup $groupId' : 'Belum masuk grup';
    }
  }

  /// Salin dengan field yang diubah.
  Device copyWith({
    String? friendlyName,
    bool? isNew,
    bool? hasVpn,
    int? groupId,
  }) {
    return Device(
      mac: mac,
      ip: ip,
      hostname: hostname,
      friendlyName: friendlyName ?? this.friendlyName,
      band: band,
      isActive: isActive,
      signalStrength: signalStrength,
      isNew: isNew ?? this.isNew,
      hasVpn: hasVpn ?? this.hasVpn,
      groupId: groupId ?? this.groupId,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'mac': mac,
      if (ip != null) 'ip': ip,
      if (hostname != null) 'hostname': hostname,
      if (friendlyName != null) 'friendlyName': friendlyName,
      'band': band.name,
      'isActive': isActive,
      if (signalStrength != null) 'signalStrength': signalStrength,
      'isNew': isNew,
      'hasVpn': hasVpn,
      if (groupId != null) 'groupId': groupId,
    };
  }

  factory Device.fromJson(Map<String, dynamic> json) {
    final bandStr = json['band']?.toString() ?? 'unknown';
    final band = DeviceBand.values.where((b) => b.name == bandStr).firstOrNull ??
        DeviceBand.unknown;
    return Device(
      mac: (json['mac'] ?? '').toString(),
      ip: json['ip'] as String?,
      hostname: json['hostname'] as String?,
      friendlyName: json['friendlyName'] as String?,
      band: band,
      isActive: json['isActive'] as bool? ?? true,
      signalStrength: (json['signalStrength'] as num?)?.toInt(),
      isNew: json['isNew'] as bool? ?? false,
      hasVpn: json['hasVpn'] as bool? ?? false,
      groupId: (json['groupId'] as num?)?.toInt(),
    );
  }
}

enum DeviceBand {
  wifi24ghz,
  wifi5ghz,
  wired,
  unknown;

  String get label {
    switch (this) {
      case DeviceBand.wifi24ghz:
        return '2.4 GHz';
      case DeviceBand.wifi5ghz:
        return '5 GHz';
      case DeviceBand.wired:
        return 'Kabel';
      case DeviceBand.unknown:
        return '--';
    }
  }
}
