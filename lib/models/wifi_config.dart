/// Konfigurasi satu radio/SSID Wi-Fi pada router Nokia G-1425G-B.
class WifiConfig {
  final int id;
  final WifiBand band;
  final String ssid;
  final String? psk; // plaintext hasil dekripsi PreSharedKey, null jika open/gagal dekrip
  final bool isEnabled;
  final String? channel;
  final bool autoChannel;
  final bool isAdvertised; // SSID broadcast
  final bool isIsolation; // AP / Client isolation
  final String securityMode;
  final String encryptionMode;
  final bool syncTo5G; // X_ALU_COM_Sync_SSID_to_5G (Smart Wi-Fi)

  const WifiConfig({
    required this.id,
    required this.band,
    required this.ssid,
    this.psk,
    this.isEnabled = true,
    this.channel,
    this.autoChannel = true,
    this.isAdvertised = true,
    this.isIsolation = false,
    this.securityMode = 'WPA2 Personal',
    this.encryptionMode = 'AES',
    this.syncTo5G = false,
  });

  /// Slot ID 2 (2.4 GHz) dan 6 (5 GHz) pada Nokia G-1425G-B dipakai untuk Guest Wi-Fi terisolasi.
  bool get isGuestSlot => id == 2 || id == 6;

  /// Slot utama: ID 1 (2.4 GHz) dan ID 5 (5 GHz).
  bool get isPrimarySlot => id == 1 || id == 5;

  WifiConfig copyWith({
    String? ssid,
    String? psk,
    bool? isEnabled,
    String? channel,
    bool? autoChannel,
    bool? isAdvertised,
    bool? isIsolation,
    String? securityMode,
    String? encryptionMode,
    bool? syncTo5G,
  }) {
    return WifiConfig(
      id: id,
      band: band,
      ssid: ssid ?? this.ssid,
      psk: psk ?? this.psk,
      isEnabled: isEnabled ?? this.isEnabled,
      channel: channel ?? this.channel,
      autoChannel: autoChannel ?? this.autoChannel,
      isAdvertised: isAdvertised ?? this.isAdvertised,
      isIsolation: isIsolation ?? this.isIsolation,
      securityMode: securityMode ?? this.securityMode,
      encryptionMode: encryptionMode ?? this.encryptionMode,
      syncTo5G: syncTo5G ?? this.syncTo5G,
    );
  }

  static String _escapeQrField(String value) {
    return value
        .replaceAll(r'\', r'\\')
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,')
        .replaceAll(':', r'\:')
        .replaceAll('"', r'\"');
  }

  /// Format QR WiFi standar untuk dipindai perangkat lain.
  /// Format: `WIFI:T:WPA;S:<ssid>;P:<password>;;` atau `WIFI:T:nopass;S:<ssid>;;`
  String get qrWifiString {
    final escapedSsid = _escapeQrField(ssid);
    final hasPsk = psk != null && psk!.isNotEmpty;
    if (!hasPsk) {
      return 'WIFI:T:nopass;S:$escapedSsid;;';
    }
    final escapedPsk = _escapeQrField(psk!);
    return 'WIFI:T:WPA;S:$escapedSsid;P:$escapedPsk;;';
  }
}

enum WifiBand {
  ghz24,
  ghz5;

  String get label {
    switch (this) {
      case WifiBand.ghz24:
        return '2.4 GHz';
      case WifiBand.ghz5:
        return '5 GHz';
    }
  }
}
