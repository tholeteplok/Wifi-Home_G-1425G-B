import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/core/theme/app_theme.dart';
import 'package:hifi_app/data/parental_provider.dart';
import 'package:hifi_app/data/router_provider.dart';
import 'package:hifi_app/features/dashboard/dashboard_screen.dart';
import 'package:hifi_app/features/dashboard/home_scaffold.dart';
import 'package:hifi_app/features/settings/settings_screen.dart';
import 'package:hifi_app/features/stats/hub_stats_screen.dart';
import 'package:hifi_app/models/device.dart';
import 'package:hifi_app/models/group.dart';
import 'package:hifi_app/models/router_status.dart';
import 'package:hifi_app/models/service_schedule.dart';
import 'package:hifi_app/models/wan_status.dart';
import 'package:hifi_app/models/wifi_config.dart';
import 'package:hifi_app/widgets/action_button.dart';
import 'package:hifi_app/widgets/hero_banner_card.dart';
import 'package:hifi_app/widgets/router_dns_card.dart';
import 'package:hifi_app/widgets/status_card.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

class _FakeRouterNotifier extends StateNotifier<RouterDashboardState>
    implements RouterStateNotifier {
  _FakeRouterNotifier(super.state);

  @override
  Future<void> refresh({bool isSilent = false, bool forceFull = false}) async {}

  @override
  Future<void> pollTraffic() async {}

  @override
  Future<void> setDeviceFriendlyName(String mac, String newName) async {}

  @override
  Future<void> setDeviceGroup(String mac, int groupId) async {}

  @override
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
  }) async =>
      true;

  @override
  Future<bool> toggleWifiBand(WifiConfig wifi, bool enable) async => true;

  @override
  Future<bool> toggleGuestWifi({
    required bool enable,
    String? ssid,
    String? psk,
  }) async =>
      true;

  @override
  Future<bool> toggleSmartWifi(bool enable) async => true;

  @override
  Future<bool> updateWifiChannel({
    required WifiConfig wifi,
    required bool autoChannel,
    int? channel,
  }) async =>
      true;

  @override
  Future<bool> updateWifiSecurity({
    required WifiConfig wifi,
    required String securityMode,
    String? encryptionMode,
  }) async =>
      true;

  @override
  Future<PingDiagnosticResult> runDiagnosticsPing() async =>
      const PingDiagnosticResult(routerLatencyMs: 2, internetLatencyMs: 14);

  @override
  Future<void> rebootRouter() async {}

  @override
  void clearError() {}
}

class _FakeParentalNotifier extends StateNotifier<ParentalDashboardState>
    implements ParentalStateNotifier {
  _FakeParentalNotifier(super.state);

  @override
  void clearError() {}

  @override
  Future<void> refresh() async {}

  @override
  Future<DnsActivitySnapshot> fetchDnsActivity({String? clientIp}) async =>
      const DnsActivitySnapshot();

  @override
  Future<bool> addBlockedUrlGlobal(String url) async => true;

  @override
  Future<bool> configureRouterAdGuardDns({
    required bool enable,
    bool allowReboot = false,
  }) async =>
      true;

  @override
  Future<bool> removeAdGuardDomainBlock(String domain) async => true;

  @override
  Future<List<AdGuardServiceItem>> loadAllAdGuardServices() async => const [];

  @override
  Future<ServiceScheduleConfig?> loadServiceSchedule({
    String? clientIp,
    String? clientMac,
  }) async =>
      null;

  @override
  Future<bool> saveServiceSchedule({
    Device? device,
    required List<String> serviceIds,
    required ServiceBlockSchedule schedule,
  }) async =>
      true;

  @override
  Future<bool> toggleLunarClientPack({
    required bool enable,
    String? clientIp,
  }) async =>
      true;

  @override
  Future<bool> toggleGroupPause(int groupId, bool shouldPause) async => true;

  @override
  Future<bool> toggleDevicePause(String mac, bool shouldPause) async => true;

  @override
  Future<bool> setDurationLimit(String mac, int minutes) async => true;

  @override
  Future<bool> cancelDurationLimit(String mac) async => true;

  @override
  Future<bool> setBedtimeSchedule({
    required int groupId,
    required String startTime,
    required String endTime,
    required String days,
    required bool enable,
  }) async =>
      true;

  @override
  Future<bool> moveDevice({
    required int deviceOid,
    required int fromGroupOid,
    required int toGroupOid,
  }) async =>
      true;

  @override
  Future<bool> moveDeviceByMac({
    required String mac,
    required int toGroupOid,
  }) async =>
      true;

  @override
  Future<bool> addBlockedUrl({
    required int groupOid,
    required String url,
  }) async =>
      true;

  @override
  Future<bool> deleteBlockedUrl({
    required int groupOid,
    required int urlOid,
  }) async =>
      true;

  @override
  Future<bool> createGroup(String name) async => true;

  @override
  Future<bool> toggleAntiVpn(bool enable) async => true;
}

void main() {
  testWidgets('HomeScaffold renders 5 tabs and switches properly in Light & Dark theme',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          routerStateProvider.overrideWith(
            (_) => _FakeRouterNotifier(
              const RouterDashboardState(
                wanStatus: WanStatus(
                  isConnected: true,
                  publicIp: '10.249.201.182',
                  gponRxPower: -19.2,
                ),
                routerStatus: RouterStatus(
                  modelName: 'Nokia G-1425G-B',
                  deviceCount: 1,
                ),
                devices: [
                  Device(
                    mac: '26:9f:8b:a3:ba:cc',
                    ip: '192.168.1.69',
                    hostname: 'POCO-M7-Pro-5G',
                    band: DeviceBand.wifi5ghz,
                    isActive: true,
                  ),
                ],
                wifiConfigs: [
                  WifiConfig(
                    id: 1,
                    band: WifiBand.ghz24,
                    ssid: 'Narel_wifi',
                    psk: 'Rahasia123',
                  ),
                  WifiConfig(
                    id: 5,
                    band: WifiBand.ghz5,
                    ssid: 'Narel_wifi',
                    psk: 'Rahasia123',
                  ),
                ],
              ),
            ),
          ),
          parentalStateProvider.overrideWith(
            (_) => _FakeParentalNotifier(
              const ParentalDashboardState(
                isRouterOnline: true,
                isServiceOnline: true,
                dnsTopApps: [
                  {'name': 'YouTube', 'count': 42},
                ],
                groups: [
                  DeviceGroup(oid: 1, name: 'HomeGroup', isHomeGroup: true),
                  DeviceGroup(
                    oid: 2,
                    name: 'Anak',
                    hasInternet: true,
                    deviceMacs: ['26:9f:8b:a3:ba:cc'],
                  ),
                  DeviceGroup(oid: 4, name: 'Paused', hasInternet: false),
                ],
              ),
            ),
          ),
        ],
        child: SolarIconTheme(
          style: SolarIconStyle.lineDuotone,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.dark,
            home: const HomeScaffold(),
          ),
        ),
      ),
    );

    await tester.pump();

    // Tab 1: Beranda
    final beranda = find.byType(DashboardScreen);
    expect(find.text('Home Wi-Fi'), findsOneWidget);
    expect(
      find.descendant(of: beranda, matching: find.byType(HeroBannerCard)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: beranda,
        matching: find.byType(QuickActionSquareCard),
      ),
      findsNWidgets(3),
    );
    expect(
      find.descendant(of: beranda, matching: find.text('Uji Speed')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: beranda,
        matching: find.byType(AppCompactStatusStrip),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: beranda,
        matching: find.textContaining('Optik Rx: -19.2 dBm'),
      ),
      findsOneWidget,
    );
    expect(find.text('Optik Baik'), findsOneWidget);
    expect(find.text('Online Sekarang (1)'), findsOneWidget);

    // Ketukan perangkat di Online Sekarang langsung membuka DeviceDetailSheet
    // dan me-resolve grup asli dari ParentalDashboardState serta menyaring Paused di Pindah Grup
    await tester.tap(
      find.descendant(of: beranda, matching: find.text('POCO-M7-Pro-5G')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Umum'), findsNothing);
    expect(find.text('Grup Parental'), findsOneWidget);
    expect(find.text('Anak'), findsWidgets);
    expect(find.text('Pantau Web & Aplikasi Perangkat Ini'), findsOneWidget);
    expect(find.text('Pindah Grup'), findsOneWidget);
    expect(find.text('Jeda Akses'), findsOneWidget);

    await tester.tap(find.text('Pindah Grup'));
    await tester.pumpAndSettle();
    expect(find.text('Pindah Grup Parental'), findsOneWidget);
    expect(find.text('Rumah'), findsOneWidget);
    expect(find.text('Dijeda'), findsNothing);
    Navigator.of(tester.element(find.text('Pindah Grup Parental'))).pop();
    await tester.pumpAndSettle();

    // Tab 2: Perangkat
    await tester.tap(find.text('Perangkat'));
    await tester.pump();
    expect(find.text('Per Grup Profil'), findsOneWidget);

    // Tab 3: Wi-Fi (tanpa ikon QR duplikat di AppBar)
    await tester.tap(find.text('Wi-Fi'));
    await tester.pump();
    expect(find.text('NAMA JARINGAN (SSID)'), findsOneWidget);
    expect(find.text('Smart Wi-Fi'), findsOneWidget);
    expect(find.byTooltip('Bagikan QR Wi-Fi'), findsNothing);

    // Tab 4: Kontrol
    await tester.tap(find.text('Kontrol'));
    await tester.pump();
    expect(find.text('Kontrol Keluarga'), findsOneWidget);

    // Tab 5: Hub
    await tester.tap(find.text('Hub'));
    await tester.pump();
    final hub = find.byType(HubStatsScreen);
    expect(
      find.descendant(of: hub, matching: find.text('Penggunaan Data')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: hub,
        matching: find.text('Aplikasi Terpopuler (AdGuard DNS)'),
      ),
      findsNothing,
    );

    await tester.tap(find.text('Hub & Diagnostik'));
    await tester.pump();
    expect(
      find.descendant(
        of: hub,
        matching: find.text('Perbaikan Cepat & Diagnostik'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: hub, matching: find.text('DNS Router & AdGuard')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: hub, matching: find.byType(RouterDnsCard)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: hub, matching: find.text('Tampilan & Akun')),
      findsNothing,
    );
    expect(
      find.descendant(of: hub, matching: find.text('Keluar dari Router')),
      findsNothing,
    );

    await tester.tap(find.byTooltip('Pengaturan'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Tema Aplikasi'), findsOneWidget);
    expect(find.text('Spesifikasi Firmware & Hardware'), findsOneWidget);
    expect(find.text('Keluar dari Router'), findsOneWidget);
  });
}
