import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/data/router_provider.dart';
import 'package:hifi_app/models/device.dart';

void main() {
  group('Device identity normalization', () {
    test('normalizeHostname rejects generic and MAC-like hostnames', () {
      expect(RouterStateNotifier.normalizeHostname(''), isNull);
      expect(RouterStateNotifier.normalizeHostname('  --  '), isNull);
      expect(RouterStateNotifier.normalizeHostname('*'), isNull);
      expect(RouterStateNotifier.normalizeHostname('unknown'), isNull);
      expect(RouterStateNotifier.normalizeHostname('Unknown_11:22'), isNull);
      expect(RouterStateNotifier.normalizeHostname('unknown-device'), isNull);
      expect(RouterStateNotifier.normalizeHostname('localhost'), isNull);
      expect(RouterStateNotifier.normalizeHostname('AA:BB:CC:DD:EE:FF'), isNull);
      expect(RouterStateNotifier.normalizeHostname('aa-bb-cc-dd-ee-ff'), isNull);

      expect(
        RouterStateNotifier.normalizeHostname('  POCO-M7-Pro-5G  '),
        'poco-m7-pro-5g',
      );
      expect(
        RouterStateNotifier.normalizeHostname('HUAWEI_MatePad_SE'),
        'huawei_matepad_se',
      );
    });

    test('normalizeIp rejects invalid/placeholder IPs and keeps valid LAN IPs', () {
      expect(RouterStateNotifier.normalizeIp(''), isNull);
      expect(RouterStateNotifier.normalizeIp('--'), isNull);
      expect(RouterStateNotifier.normalizeIp('0.0.0.0'), isNull);
      expect(RouterStateNotifier.normalizeIp('127.0.0.1'), isNull);
      expect(RouterStateNotifier.normalizeIp('not-an-ip'), isNull);

      expect(
        RouterStateNotifier.normalizeIp(' 192.168.1.42 '),
        '192.168.1.42',
      );
    });
  });

  group('RouterStateNotifier.deduplicateDevices', () {
    test('merges 2.4 GHz offline ghost with 5 GHz active device sharing hostname', () {
      final devices = [
        Device(
          mac: 'AA:11:22:33:44:55',
          ip: '--',
          hostname: 'POCO-M7-Pro-5G',
          friendlyName: 'HP Anak',
          band: DeviceBand.wifi24ghz,
          isActive: false,
          signalStrength: -80,
          groupId: 2,
          isNew: false,
        ),
        Device(
          mac: 'BB:11:22:33:44:66',
          ip: '192.168.1.25',
          hostname: 'poco-m7-pro-5g',
          friendlyName: '',
          band: DeviceBand.wifi5ghz,
          isActive: true,
          signalStrength: -52,
          isNew: true,
        ),
      ];

      final result = RouterStateNotifier.deduplicateDevices(devices);

      expect(result.length, 1);
      expect(result.first.mac, 'BB:11:22:33:44:66');
      expect(result.first.isActive, isTrue);
      expect(result.first.band, DeviceBand.wifi5ghz);
      expect(result.first.ip, '192.168.1.25');
      expect(result.first.friendlyName, 'HP Anak');
      expect(result.first.groupId, 2);
      expect(result.first.isNew, isFalse);
    });

    test('merges randomized MAC device with generic hostname using same IP', () {
      final devices = [
        Device(
          mac: '12:34:56:78:9A:BC',
          ip: '192.168.1.50',
          hostname: 'Laptop-Kerja',
          friendlyName: 'MacBook Kerja',
          band: DeviceBand.wifi5ghz,
          isActive: true,
          signalStrength: -48,
          groupId: 1,
        ),
        Device(
          mac: 'FE:DC:BA:98:76:54',
          ip: '192.168.1.50',
          hostname: 'Unknown_fe:dc',
          friendlyName: '',
          band: DeviceBand.wifi24ghz,
          isActive: false,
          signalStrength: -75,
        ),
      ];

      final result = RouterStateNotifier.deduplicateDevices(devices);

      expect(result.length, 1);
      expect(result.first.mac, '12:34:56:78:9A:BC');
      expect(result.first.friendlyName, 'MacBook Kerja');
      expect(result.first.isActive, isTrue);
    });

    test('does not merge distinct devices with generic hostnames and no valid IP', () {
      final devices = [
        Device(
          mac: '00:11:22:33:44:01',
          ip: '--',
          hostname: 'Unknown_01',
          isActive: false,
        ),
        Device(
          mac: '00:11:22:33:44:02',
          ip: '0.0.0.0',
          hostname: 'Unknown_02',
          isActive: false,
        ),
      ];

      final result = RouterStateNotifier.deduplicateDevices(devices);
      expect(result.length, 2);
    });
  });
}
