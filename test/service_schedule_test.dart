import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/core/theme/app_theme.dart';
import 'package:hifi_app/data/parental_provider.dart';
import 'package:hifi_app/data/router_provider.dart';
import 'package:hifi_app/features/parental/service_schedule_screen.dart';
import 'package:hifi_app/models/device.dart';
import 'package:hifi_app/models/router_status.dart';
import 'package:hifi_app/models/service_schedule.dart';
import 'package:hifi_app/models/wan_status.dart';
import 'package:hifi_app/models/wifi_config.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

class _SchedTestRouterNotifier extends StateNotifier<RouterDashboardState>
    implements RouterStateNotifier {
  _SchedTestRouterNotifier(super.state);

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

class _SchedTestParentalNotifier extends StateNotifier<ParentalDashboardState>
    implements ParentalStateNotifier {
  _SchedTestParentalNotifier(super.state);

  Device? savedDevice;
  List<String>? savedServiceIds;
  ServiceBlockSchedule? savedSchedule;
  bool? lunarPackEnabled;

  @override
  Future<List<AdGuardServiceItem>> loadAllAdGuardServices() async => const [
        AdGuardServiceItem(id: 'minecraft', name: 'Minecraft', groupId: 'gaming'),
        AdGuardServiceItem(id: 'youtube', name: 'YouTube', groupId: 'streaming'),
        AdGuardServiceItem(id: '9gag', name: '9GAG', groupId: 'social_network'),
        AdGuardServiceItem(id: 'twitch', name: 'Twitch', groupId: 'streaming'),
        AdGuardServiceItem(id: 'pinterest', name: 'Pinterest', groupId: 'social_network'),
      ];

  @override
  Future<ServiceScheduleConfig?> loadServiceSchedule({
    String? clientIp,
    String? clientMac,
  }) async =>
      ServiceScheduleConfig(
        serviceIds: const ['minecraft'],
        schedule: ServiceBlockSchedule.weekdaysBlocked(),
        lunarClientBlocked: false,
      );

  @override
  Future<bool> saveServiceSchedule({
    Device? device,
    required List<String> serviceIds,
    required ServiceBlockSchedule schedule,
  }) async {
    savedDevice = device;
    savedServiceIds = serviceIds;
    savedSchedule = schedule;
    return true;
  }

  @override
  Future<bool> toggleLunarClientPack({
    required bool enable,
    String? clientIp,
  }) async {
    lunarPackEnabled = enable;
    return true;
  }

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
  Future<bool> addBlockedUrl({required int groupOid, required String url}) async =>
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
  group('ServiceBlockSchedule AdGuard JSON Codec Tests', () {
    test('weekdaysBlocked omits mon-fri and sets sat-sun to full day allow', () {
      final sched = ServiceBlockSchedule.weekdaysBlocked();
      final json = sched.toAdGuardJson();

      expect(json['time_zone'], 'Local');
      expect(json.containsKey('mon'), isFalse);
      expect(json.containsKey('fri'), isFalse);
      expect(json['sat'], {'start': 0, 'end': ServiceBlockSchedule.maxDayMs});
      expect(json['sun'], {'start': 0, 'end': ServiceBlockSchedule.maxDayMs});

      final roundTrip = ServiceBlockSchedule.fromAdGuardJson(json);
      expect(roundTrip.preset, ServiceSchedulePreset.weekdaysBlocked);
    });

    test('weekdaysLimitedHours encodes 16:00-20:00 as 57600000-72000000 ms', () {
      final sched = ServiceBlockSchedule.weekdaysLimitedHours(
        allowedStart: '16:00',
        allowedEnd: '20:00',
      );
      final json = sched.toAdGuardJson();

      expect(json['mon'], {'start': 57600000, 'end': 72000000});
      expect(json['fri'], {'start': 57600000, 'end': 72000000});
      expect(json['sat'], {'start': 0, 'end': ServiceBlockSchedule.maxDayMs});

      final roundTrip = ServiceBlockSchedule.fromAdGuardJson(json);
      expect(roundTrip.preset, ServiceSchedulePreset.weekdaysLimitedHours);
      expect(roundTrip.allowedStart, '16:00');
      expect(roundTrip.allowedEnd, '20:00');
    });

    test('alwaysBlocked omits all 7 days', () {
      final sched = ServiceBlockSchedule.alwaysBlocked();
      final json = sched.toAdGuardJson();

      expect(json.keys.toList(), ['time_zone']);
      final roundTrip = ServiceBlockSchedule.fromAdGuardJson(json);
      expect(roundTrip.preset, ServiceSchedulePreset.alwaysBlocked);
    });
  });

  group('ServiceScheduleScreen Widget Tests', () {
    testWidgets(
        'selects apps, reveals extra services via search/expand, and saves schedule',
        (tester) async {
      tester.view.physicalSize = const Size(900, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final parentalNotifier = _SchedTestParentalNotifier(
        const ParentalDashboardState(isServiceOnline: true),
      );
      final routerNotifier = _SchedTestRouterNotifier(
        const RouterDashboardState(
          wanStatus: WanStatus(isConnected: true),
          routerStatus: RouterStatus(modelName: 'G-1425G-B'),
          devices: [
            Device(
              mac: '76:4c:2b:74:63:be',
              ip: '192.168.1.70',
              friendlyName: 'Laptop Belajar',
              isActive: true,
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            parentalStateProvider.overrideWith((ref) => parentalNotifier),
            routerStateProvider.overrideWith((ref) => routerNotifier),
          ],
          child: SolarIconTheme(
            style: SolarIconStyle.lineDuotone,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const ServiceScheduleScreen(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Jadwal Blokir Aplikasi'), findsOneWidget);
      // Lunar Client sudah dipindah ke Kontrol Keluarga
      expect(find.text('Blokir Domain Lunar Client'), findsNothing);
      // Pengungkapan progresif: populer/terpilih tampil, non-populer disembunyikan dulu
      expect(find.text('Minecraft'), findsOneWidget);
      expect(find.text('YouTube'), findsOneWidget);
      expect(find.text('9GAG'), findsNothing);
      expect(find.text('Lihat semua (5 layanan)'), findsOneWidget);

      // Cari layanan non-populer lewat kotak pencarian
      await tester.enterText(find.byType(TextField), '9gag');
      await tester.pumpAndSettle();
      expect(find.text('9GAG'), findsOneWidget);

      // Kosongkan pencarian lalu pilih YouTube dan simpan jadwal
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      await tester.tap(find.text('YouTube'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Simpan Jadwal ke AdGuard Home'));
      await tester.pumpAndSettle();

      expect(parentalNotifier.savedServiceIds, containsAll(['minecraft', 'youtube']));
      expect(
        parentalNotifier.savedSchedule?.preset,
        ServiceSchedulePreset.weekdaysBlocked,
      );
    });
  });
}
