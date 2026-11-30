/// Konstanta global aplikasi Home Wi-Fi
/// Semua nilai hardcode dikumpulkan di sini — tidak ada yang tersebar di widget.
class AppConstants {
  AppConstants._();

  // --- Router ---
  static const String routerModelName = 'Nokia G-1425G-B';
  static const String defaultRouterIp = '192.168.1.254';
  static const String defaultWifiFallbackSsid = 'Home_WiFi';
  static const String defaultGuestPsk = String.fromEnvironment(
    'DEFAULT_GUEST_PSK',
    defaultValue: 'GuestWiFi123',
  );
  static const String defaultSubnetMask = '255.255.255.0';
  static const String defaultDhcpStart = '192.168.1.64';
  static const String defaultDhcpEnd = '192.168.1.253';
  static const String defaultDhcpLeaseMinutes = '1440';
  static const int routerPort = 80;
  static const Duration requestTimeout = Duration(seconds: 10);

  // --- Layanan Pendamping (Node.js home-server) ---
  static const String companionDisplayHost = String.fromEnvironment(
    'COMPANION_HOST_LABEL',
    defaultValue: 'home-server',
  );
  static const String companionLanHost = String.fromEnvironment(
    'COMPANION_LAN_HOST',
    defaultValue: '192.168.1.100',
  );
  static const String companionTailscaleHost = String.fromEnvironment(
    'COMPANION_TAILSCALE_HOST',
    defaultValue: 'home-server.example.ts.net',
  );
  static const String companionTailscaleIp = String.fromEnvironment(
    'COMPANION_TAILSCALE_IP',
    defaultValue: '100.64.0.1',
  );
  static const String protectedServerMac = String.fromEnvironment(
    'PROTECTED_SERVER_MAC',
    defaultValue: '',
  );
  static const int companionPort = 8090;
  static const int adGuardPort = 3000;
  static const Duration companionRequestTimeout = Duration(seconds: 6);
  static const String fallbackPublicDns = '1.1.1.1';
  static const String fallbackSecondaryDns = '8.8.8.8';

  // --- Refresh ---
  /// Interval auto-refresh dashboard (PRD: ≥15 detik)
  static const Duration dashboardRefreshInterval = Duration(seconds: 15);

  /// Interval polling saat router reboot
  static const Duration rebootPollInterval = Duration(seconds: 10);

  /// Batas waktu polling reboot (4 menit)
  static const Duration rebootPollTimeout = Duration(minutes: 4);

  // --- Cache ---
  static const Duration wifiCacheTtl = Duration(seconds: 15);
  static const Duration parentalCacheTtl = Duration(seconds: 10);

  // --- Storage keys (flutter_secure_storage) ---
  static const String keyUsername = 'router_username';
  static const String keyPassword = 'router_password';
  static const String keyRouterIp = 'router_ip';
  static const String keyAppLockPin = 'app_lock_pin';
  static const String keyAppLockEnabled = 'app_lock_enabled';

  // --- SharedPreferences keys ---
  static const String prefDeviceNames = 'device_friendly_names';
  static const String prefCompanionLanIp = 'companion_lan_ip';
  static const String prefThemeMode = 'app_theme_mode';

  // --- UI ---
  static const double minTouchTarget = 48.0; // PRD: ≥48dp
}
