import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/data/service/companion_client.dart';
import 'package:hifi_app/models/group.dart';
import 'package:hifi_app/models/service_schedule.dart';
import 'package:hifi_app/models/wifi_config.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('Stage 2 Functional Fixes', () {
    test('getAdGuardBlockedDomains reads global and matching per-client rules',
        () async {
      final mockHttp = MockClient((req) async {
        if (req.url.path == '/control/filtering/status') {
          return http.Response(
            json.encode({
              'user_rules': [
                '||ads.com^',
                "||tiktok.com^\$client='192.168.1.50'",
                "||game.com^\$client='192.168.1.99'",
              ],
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final client = CompanionClient(httpClient: mockHttp);
      final domains =
          await client.getAdGuardBlockedDomains(clientIp: '192.168.1.50');

      expect(domains, containsAll(['ads.com', 'tiktok.com']));
      expect(domains, isNot(contains('game.com')));
    });

    test('CompanionClient detects HTTP 401 as adGuardAuthRequired', () async {
      final mockHttp = MockClient((req) async {
        if (req.url.path == '/control/status') {
          return http.Response('Unauthorized', 401);
        }
        return http.Response('Connection refused', 503);
      });

      final client = CompanionClient(httpClient: mockHttp);
      final health = await client.checkHealth();

      expect(health.isAvailable, isFalse);
      expect(health.connectionType, 'auth_required');
      expect(client.adGuardAuthRequired, isTrue);
    });

    test('ServiceBlockSchedule handles 00:00 windows and preserves first day',
        () {
      const invalidZero = ServiceBlockSchedule(
        blockedDays: [true, true, true, true, true, false, false],
        hasAllowedWindow: true,
        allowedStart: '00:00',
        allowedEnd: '00:00',
      );
      expect(invalidZero.isAllowedWindowValid, isFalse);
      final jsonZero = invalidZero.toAdGuardJson();
      expect(jsonZero.containsKey('mon'), isFalse);

      const untilMidnight = ServiceBlockSchedule(
        blockedDays: [true, true, true, true, true, false, false],
        hasAllowedWindow: true,
        allowedStart: '16:00',
        allowedEnd: '00:00',
      );
      expect(untilMidnight.isAllowedWindowValid, isTrue);
      final jsonMidnight = untilMidnight.toAdGuardJson();
      expect(jsonMidnight['mon'], {
        'start': 16 * 3600000,
        'end': ServiceBlockSchedule.maxDayMs,
      });

      final parsed = ServiceBlockSchedule.fromAdGuardJson({
        'time_zone': 'Local',
        'mon': {'start': 15 * 3600000, 'end': 17 * 3600000},
        'tue': {'start': 18 * 3600000, 'end': 20 * 3600000},
      });
      expect(parsed.allowedStart, '15:00');
      expect(parsed.allowedEnd, '17:00');
      expect(parsed.hasMixedDayWindows, isTrue);
    });

    test('GroupSchedule.isInBedtimeNow returns false when day index is missing',
        () {
      const sched = GroupSchedule(
        isEnabled: true,
        startTime: '20:00',
        endTime: '23:00',
        activeDays: [true], // Only Monday defined; Wednesday (idx=2) missing
      );
      final wednesdayNight = DateTime(2026, 11, 25, 21, 0); // Wednesday
      expect(sched.isInBedtimeNow(wednesdayNight), isFalse);
    });

    test('WifiConfig.qrWifiString escapes special chars and omits P on nopass',
        () {
      const secured = WifiConfig(
        id: 1,
        band: WifiBand.ghz24,
        ssid: r'Home\Wi;Fi,1:A"B',
        psk: r'p@ss;1:2,3\4"5',
      );
      expect(
        secured.qrWifiString,
        r'WIFI:T:WPA;S:Home\\Wi\;Fi\,1\:A\"B;P:p@ss\;1\:2\,3\\4\"5;;',
      );

      const open = WifiConfig(
        id: 2,
        band: WifiBand.ghz24,
        ssid: 'GuestWiFi',
        psk: '',
      );
      expect(open.qrWifiString, 'WIFI:T:nopass;S:GuestWiFi;;');
    });
  });
}
