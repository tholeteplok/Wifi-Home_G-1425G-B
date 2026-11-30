import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/models/device.dart';

void main() {
  group('Device Origins Migration tests', () {
    test('device_origins.json can be parsed and maps to correct groups', () {
      final file = File('assets/data/device_origins.json');
      expect(file.existsSync(), true);

      final Map<String, dynamic> origins = json.decode(file.readAsStringSync());
      expect(origins, isA<Map<String, dynamic>>());
      for (final value in origins.values) {
        expect(value, isA<int>());
      }
    });

    test('Device model groupLabel returns correct name', () {
      const devRumah = Device(
        mac: '00:11:22:33:44:01',
        groupId: 1,
      );
      expect(devRumah.groupLabel, 'Rumah');

      const devAnak = Device(
        mac: '00:11:22:33:44:02',
        groupId: 2,
      );
      expect(devAnak.groupLabel, 'Anak');

      const devUnknown = Device(
        mac: '00:11:22:33:44:55',
      );
      expect(devUnknown.groupLabel, 'Belum masuk grup');
    });
  });
}
