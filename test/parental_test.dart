import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/core/theme/app_theme.dart';
import 'package:hifi_app/data/parental_provider.dart';
import 'package:hifi_app/features/parental/parental_screen.dart';
import 'package:hifi_app/models/device.dart';
import 'package:hifi_app/models/group.dart';
import 'package:hifi_app/models/service_schedule.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

class FakeParentalNotifier extends StateNotifier<ParentalDashboardState>
    implements ParentalStateNotifier {
  FakeParentalNotifier(super.state);

  @override
  Future<void> refresh() async {}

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

  @override
  void clearError() {}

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

  bool? lastLunarEnabled;
  String? lastLunarClientIp;

  @override
  Future<bool> toggleLunarClientPack({
    required bool enable,
    String? clientIp,
  }) async {
    lastLunarEnabled = enable;
    lastLunarClientIp = clientIp;
    state = state.copyWith(lunarClientBlocked: enable);
    return true;
  }
}

void main() {
  group('Parental Control Model & State Tests', () {
    test('DeviceGroup parses correctly and returns displayName', () {
      const groupHome = DeviceGroup(
        oid: 1,
        name: 'HomeGroup',
        hasInternet: true,
        isHomeGroup: true,
        deviceMacs: ['00:11:22:33:44:55'],
      );

      expect(groupHome.displayName, 'Rumah');
      expect(groupHome.isPaused, isFalse);
      expect(groupHome.isHomeGroup, isTrue);

      final bedtime = GroupSchedule(
        startTime: '20:10',
        endTime: '05:55',
        activeDays: List.filled(7, true),
        isEnabled: true,
      );
      expect(bedtime.isInBedtimeNow(DateTime(2026, 11, 20, 21, 5)), isTrue);
      expect(bedtime.isInBedtimeNow(DateTime(2026, 11, 21, 3, 0)), isTrue);
      expect(bedtime.isInBedtimeNow(DateTime(2026, 11, 20, 14, 0)), isFalse);
      expect(bedtime.isInBedtimeNow(DateTime(2026, 11, 21, 5, 55)), isFalse);

      const urlGroup = DeviceGroup(
        oid: 2,
        name: 'Anak',
        blockedUrlCount: 169,
        blockedUrls: [
          {'oid': 1, 'address': 'www.pornhub.com'},
        ],
      );
      const state = ParentalDashboardState(groups: [urlGroup]);
      expect(state.totalBlockedUrls, 1);
      expect(state.totalBlockedHits, 169);

      const groupAnak = DeviceGroup(
        oid: 2,
        name: 'Children',
        hasInternet: false,
        deviceMacs: ['aa:bb:cc:dd:ee:ff'],
        sleepSchedule: GroupSchedule(
          startTime: '21:30',
          endTime: '05:30',
          activeDays: [true, true, true, true, true, false, false],
          isEnabled: true,
        ),
        urlFilterEnabled: true,
        blockedUrlCount: 3,
      );

      expect(groupAnak.displayName, 'Anak');
      expect(groupAnak.isPaused, isTrue);
      expect(groupAnak.sleepSchedule?.startTime, '21:30');
      expect(groupAnak.sleepSchedule?.endTime, '05:30');
      expect(groupAnak.sleepSchedule?.isEnabled, isTrue);
      expect(groupAnak.urlFilterEnabled, isTrue);
      expect(groupAnak.blockedUrlCount, 3);
    });

    test('ParentalDashboardState copyWith updates properties accurately', () {
      const state = ParentalDashboardState();
      expect(state.isServiceOnline, isFalse);
      expect(state.isRouterOnline, isFalse);
      expect(state.antiVpnEnabled, isFalse);

      final updated = state.copyWith(
        isRouterOnline: true,
        isServiceOnline: true,
        serviceConnectionType: 'lan',
        antiVpnEnabled: true,
        dnsTopApps: [
          {'name': 'YouTube', 'count': 120},
          {'name': 'TikTok', 'count': 85},
        ],
        activeLimits: {
          'aa:bb:cc:dd:ee:ff': {
            'durationMinutes': 60,
            'remainingSeconds': 1800,
          }
        },
      );

      expect(updated.isRouterOnline, isTrue);
      expect(updated.isServiceOnline, isTrue);
      expect(updated.serviceConnectionType, 'lan');
      expect(updated.antiVpnEnabled, isTrue);
      expect(updated.dnsTopApps.length, 2);
      expect(updated.dnsTopApps.first['name'], 'YouTube');
      expect(updated.activeLimits['aa:bb:cc:dd:ee:ff']['remainingSeconds'], 1800);
    });

    test('ParentalDashboardState resolves router group membership before local fallback', () {
      const state = ParentalDashboardState(
        groups: [
          DeviceGroup(
            oid: 1,
            name: 'HomeGroup',
            isHomeGroup: true,
            deviceMacs: ['aa:bb:cc:dd:ee:01'],
          ),
          DeviceGroup(
            oid: 2,
            name: 'Anak',
            deviceMacs: ['9a:7f:d7:6b:e4:0c'],
          ),
        ],
      );

      // MAC ditemukan di grup Anak pada router meski groupId lokal null
      const matchedDev = Device(mac: '9A:7F:D7:6B:E4:0C');
      expect(state.resolvedGroupOid(matchedDev), 2);
      expect(state.resolvedGroupLabel(matchedDev), 'Anak');

      // Perangkat belum ada di grup mana pun
      const ungroupedDev = Device(mac: '12:34:56:78:9a:bc');
      expect(state.resolvedGroupOid(ungroupedDev), isNull);
      expect(state.resolvedGroupLabel(ungroupedDev), 'Belum masuk grup');
    });
  });

  group('ParentalScreen Widget Tests', () {
    testWidgets('ParentalScreen renders offline banner when router and companion unreachable',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            parentalStateProvider.overrideWith(
              (ref) => FakeParentalNotifier(
                const ParentalDashboardState(
                  isRouterOnline: false,
                  isServiceOnline: false,
                  errorMessage: 'PC rumah (home-server) tidak terjangkau.',
                ),
              ),
            ),
          ],
          child: SolarIconTheme(
            style: SolarIconStyle.lineDuotone,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const ParentalScreen(),
            ),
          ),
        ),
      );

      await tester.pump();

      expect(find.text('Kontrol Keluarga'), findsOneWidget);
      expect(find.text('Layanan Pendamping Offline'), findsOneWidget);
      expect(find.text('Kontrol Tidak Terjangkau'), findsOneWidget);
      expect(find.text('Jeda internet waktu keluarga'), findsNothing);
    });

    testWidgets('ParentalScreen renders direct router mode without companion PC',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            parentalStateProvider.overrideWith(
              (ref) => FakeParentalNotifier(
                const ParentalDashboardState(
                  isRouterOnline: true,
                  isServiceOnline: false,
                  groups: [
                    DeviceGroup(
                      oid: 2,
                      name: 'Anak',
                      hasInternet: true,
                      urlFilterEnabled: true,
                      blockedUrlCount: 5,
                      blockedUrls: [
                        {'oid': 1, 'address': 'example.com'},
                      ],
                      deviceMacs: ['aa:bb:cc:dd:ee:ff'],
                    ),
                  ],
                ),
              ),
            ),
          ],
          child: SolarIconTheme(
            style: SolarIconStyle.lineDuotone,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const ParentalScreen(),
            ),
          ),
        ),
      );

      await tester.pump();

      expect(find.text('Kontrol Langsung ke Router Nokia'), findsOneWidget);
      expect(find.text('DIRECT'), findsOneWidget);
      expect(find.byTooltip('Tambah Profil Grup'), findsNothing);
      expect(find.text('Anak'), findsOneWidget);
      expect(find.text('1 Situs'), findsOneWidget);
      expect(find.text('5× akses ditolak router'), findsOneWidget);
    });

    testWidgets('ParentalScreen renders group cards and DNS stats when hybrid online',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final fakeNotifier = FakeParentalNotifier(
        const ParentalDashboardState(
          isRouterOnline: true,
          isServiceOnline: true,
          serviceConnectionType: 'lan',
          groups: [
            DeviceGroup(
              oid: 1,
              name: 'HomeGroup',
              hasInternet: true,
              isHomeGroup: true,
              deviceMacs: ['00:11:22:33:44:55'],
            ),
            DeviceGroup(
              oid: 2,
              name: 'Children',
              hasInternet: false,
              deviceMacs: ['aa:bb:cc:dd:ee:ff'],
            ),
          ],
          antiVpnEnabled: true,
          dnsTopApps: [
            {'name': 'YouTube', 'count': 45},
          ],
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            parentalStateProvider.overrideWith((ref) => fakeNotifier),
          ],
          child: SolarIconTheme(
            style: SolarIconStyle.lineDuotone,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const ParentalScreen(),
            ),
          ),
        ),
      );

      await tester.pump();

      expect(
        find.textContaining('Layanan Pendamping Terhubung'),
        findsOneWidget,
      );
      expect(find.text('LAN'), findsOneWidget);
      expect(find.text('Rumah'), findsOneWidget);
      expect(find.text('Anak'), findsOneWidget);
      expect(find.text('DIJEDA'), findsOneWidget);
      expect(find.text('AKTIF'), findsWidgets);
      expect(find.text('Proteksi Anti-VPN & DoH'), findsOneWidget);
      expect(find.text('Blokir Domain Lunar Client'), findsOneWidget);
      expect(find.text('Teratas: YouTube (45 kueri)'), findsOneWidget);
      expect(find.text('Buka Pemantauan Web & Aplikasi'), findsOneWidget);
      expect(find.text('Pantau Lengkap'), findsNothing);
      expect(find.text('Jeda internet waktu keluarga'), findsNothing);

      // Uji saklar Lunar Client Global di Kontrol Keluarga
      final lunarSwitch = find.byType(Switch).last;
      await tester.ensureVisible(lunarSwitch);
      await tester.tap(lunarSwitch);
      await tester.pumpAndSettle();
      expect(fakeNotifier.lastLunarEnabled, isTrue);
      expect(fakeNotifier.lastLunarClientIp, isNull);
    });
  });
}
