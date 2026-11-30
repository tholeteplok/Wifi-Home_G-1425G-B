import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/core/theme/app_theme.dart';
import 'package:hifi_app/data/nokia/nokia_parser.dart';
import 'package:hifi_app/data/parental_provider.dart';
import 'package:hifi_app/data/router_provider.dart';
import 'package:hifi_app/data/service/companion_client.dart';
import 'package:hifi_app/features/parental/web_activity_screen.dart';
import 'package:hifi_app/models/device.dart';
import 'package:hifi_app/models/group.dart';
import 'package:hifi_app/models/router_status.dart';
import 'package:hifi_app/models/service_schedule.dart';
import 'package:hifi_app/models/wan_status.dart';
import 'package:hifi_app/models/wifi_config.dart';
import 'package:hifi_app/widgets/router_dns_card.dart';
import 'package:hifi_app/widgets/status_card.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

class _TestRouterNotifier extends StateNotifier<RouterDashboardState>
    implements RouterStateNotifier {
  _TestRouterNotifier(super.state);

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

class _TestParentalNotifier extends StateNotifier<ParentalDashboardState>
    implements ParentalStateNotifier {
  _TestParentalNotifier(super.state);

  String? lastFetchedIp;
  String? lastBlockedGlobalUrl;
  int? lastBlockedGroupOid;
  String? lastBlockedGroupUrl;

  @override
  void clearError() {}

  @override
  Future<void> refresh() async {}

  @override
  Future<DnsActivitySnapshot> fetchDnsActivity({String? clientIp}) async {
    lastFetchedIp = clientIp;
    return DnsActivitySnapshot(
      topApps: state.dnsTopApps,
      topDomains: state.dnsTopDomains,
      updatedAt: state.dnsUpdatedAt,
    );
  }

  @override
  Future<bool> addBlockedUrlGlobal(String url) async {
    lastBlockedGlobalUrl = url;
    return true;
  }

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
  Future<bool> addBlockedUrl({
    required int groupOid,
    required String url,
  }) async {
    lastBlockedGroupOid = groupOid;
    lastBlockedGroupUrl = url;
    return true;
  }

  @override
  Future<bool> deleteBlockedUrl({
    required int groupOid,
    required int urlOid,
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
  Future<bool> createGroup(String name) async => true;

  @override
  Future<bool> toggleAntiVpn(bool enable) async => true;
}

void main() {
  group('WebActivityScreen & Domain Blocking Tests', () {
    test('normalizeDomain and blockedGroupsForDomain match subdomains cleanly', () {
      expect(
        ParentalDashboardState.normalizeDomain('https://www.TikTok.com/video'),
        'tiktok.com',
      );

      const state = ParentalDashboardState(
        groups: [
          DeviceGroup(
            oid: 2,
            name: 'Children',
            blockedUrls: [
              {'oid': 10, 'address': 'tiktok.com'},
            ],
          ),
        ],
      );

      expect(state.blockedGroupsForDomain('m.tiktok.com').length, 1);
      expect(state.blockedGroupsForDomain('m.tiktok.com').first.oid, 2);
      expect(state.isDomainBlocked('youtube.com'), isFalse);
    });

    testWidgets(
        'WebActivityScreen renders global & per-device chips, marks DIBLOKIR, and opens block sheet',
        (tester) async {
      tester.view.physicalSize = const Size(900, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final parentalNotifier = _TestParentalNotifier(
        ParentalDashboardState(
          isRouterOnline: true,
          isServiceOnline: true,
          dnsUpdatedAt: DateTime(2026, 11, 25, 7, 15),
          groups: const [
            DeviceGroup(oid: 1, name: 'HomeGroup', isHomeGroup: true),
            DeviceGroup(
              oid: 2,
              name: 'Children',
              blockedUrls: [
                {'oid': 10, 'address': 'tiktok.com'},
              ],
            ),
          ],
          dnsTopApps: const [
            {'name': 'YouTube', 'type': 'Video', 'count': 120},
            {'name': 'TikTok', 'type': 'Sosial', 'count': 80},
          ],
          dnsTopDomains: const [
            {'domain': 'youtube.com', 'count': 95},
            {'domain': 'm.tiktok.com', 'count': 60},
          ],
          deviceDnsActivity: {
            '192.168.1.75': DnsActivitySnapshot(
              topApps: const [
                {'name': 'Roblox', 'type': 'Game', 'count': 42},
              ],
              topDomains: const [
                {'domain': 'roblox.com', 'count': 42},
              ],
              updatedAt: DateTime(2026, 11, 25, 7, 16),
            ),
          },
        ),
      );

      final routerNotifier = _TestRouterNotifier(
        const RouterDashboardState(
          wanStatus: WanStatus(isConnected: true),
          routerStatus: RouterStatus(modelName: 'G-1425G-B'),
          devices: [
            Device(
              mac: 'aa:bb:cc:dd:ee:01',
              ip: '192.168.1.75',
              friendlyName: 'Tablet Anak',
              groupId: 2,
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
              home: const WebActivityScreen(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Cek Global view + strip status DNS ringkas yang membuka modal RouterDnsCard
      expect(find.text('Semua Perangkat (Global)'), findsWidgets);
      expect(find.text('Tablet Anak (192.168.1.75)'), findsOneWidget);
      expect(find.byType(AppCompactStatusStrip), findsOneWidget);
      expect(find.byType(RouterDnsCard), findsNothing);
      await tester.tap(find.byType(AppCompactStatusStrip));
      await tester.pumpAndSettle();
      expect(find.text('Pengaturan DNS Router'), findsOneWidget);
      expect(find.byType(RouterDnsCard), findsOneWidget);
      Navigator.of(tester.element(find.text('Pengaturan DNS Router'))).pop();
      await tester.pumpAndSettle();

      expect(find.text('YouTube'), findsOneWidget);
      expect(find.text('youtube.com'), findsOneWidget);
      expect(find.text('m.tiktok.com'), findsOneWidget);
      expect(find.text('DIBLOKIR'), findsWidgets);

      // Buka modal blokir dari domain youtube.com
      await tester.tap(find.text('youtube.com'));
      await tester.pumpAndSettle();

      expect(find.text('Blokir Laman / Domain Web'), findsOneWidget);
      expect(find.text('Blokir Global (Semua Profil Grup)'), findsOneWidget);

      await tester.tap(find.text('Blokir Global (Semua Profil Grup)'));
      await tester.pumpAndSettle();

      expect(parentalNotifier.lastBlockedGlobalUrl, 'youtube.com');

      // Pindah ke perangkat Tablet Anak
      await tester.tap(find.text('Tablet Anak (192.168.1.75)'));
      await tester.pumpAndSettle();

      expect(parentalNotifier.lastFetchedIp, '192.168.1.75');
      expect(find.text('Roblox'), findsOneWidget);
      expect(find.text('roblox.com'), findsOneWidget);
    });

    test('CompanionClient.aggregateAdGuardDns parses real querylog for global & per-device IP', () {
      final sampleQueryLog = {
        'data': [
          {
            'question': {'name': 'm.tiktok.com'},
            'client': '192.168.1.75',
            'time': '2026-11-25T07:50:43+07:00',
            'reason': 'NotFilteredNotFound',
          },
          {
            'question': {'name': 'youtube.com'},
            'client': '192.168.1.75',
            'time': '2026-11-25T07:49:10+07:00',
            'reason': 'FilteredBlackList',
          },
          {
            'question': {'name': '64.1.168.192.in-addr.arpa'},
            'client': '192.168.1.70',
            'time': '2026-11-25T07:48:00+07:00',
            'reason': 'NotFilteredNotFound',
          },
        ],
      };

      final res = CompanionClient.aggregateAdGuardDns(
        queryLogData: sampleQueryLog,
        clientIp: '192.168.1.75',
      );
      final domains = res['topDomains'] as List;
      final apps = res['topApps'] as List;

      expect(domains.length, 2);
      expect(domains.any((d) => d['domain'] == 'm.tiktok.com'), isTrue);
      expect(
        domains.firstWhere((d) => d['domain'] == 'youtube.com')['blockedByAdGuard'],
        isTrue,
      );
      expect(apps.any((a) => a['name'] == 'TikTok'), isTrue);
      expect(apps.any((a) => a['name'] == 'YouTube'), isTrue);
    });

    test('NokiaParser.parseLanIpv4DnsConfig extracts primary & secondary DNSServers', () {
      const sampleHtml = '''
      <form>
        <input type="checkbox" name="dhcpEnable" checked>
        <select name="dnsMode"><option value="0">Auto</option><option value="1" selected>Manual</option></select>
      </form>
      <script>
      var ipv4_config = {
        IPInterfaceIPAddress: "192.168.1.254",
        IPInterfaceSubnetMask: "255.255.255.0",
        MinAddress: "192.168.1.64",
        MaxAddress: "192.168.1.253",
        DHCPLeaseTime: "1440",
        DNSServers: "192.168.1.100,1.1.1.1"
      };
      </script>
      ''';
      final cfg = NokiaParser.parseLanIpv4DnsConfig(sampleHtml);
      expect(cfg.primaryDns, '192.168.1.100');
      expect(cfg.secondaryDns, '1.1.1.1');
      expect(cfg.isAdGuardActive, isTrue);
      expect(cfg.formFields['firstDns'], '192.168.1.100');
      expect(cfg.formFields['dhcpEnable'], 'on');
      expect(cfg.formFields['dnsMode'], '1');
    });
  });
}
