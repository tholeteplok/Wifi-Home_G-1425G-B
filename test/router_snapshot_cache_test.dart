import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/models/device.dart';
import 'package:hifi_app/models/router_status.dart';
import 'package:hifi_app/models/wan_status.dart';

void main() {
  group('Router Snapshot Cache Serialization Tests', () {
    test('Device toJson/fromJson round-trips all fields accurately', () {
      const dev = Device(
        mac: 'aa:bb:cc:dd:ee:ff',
        ip: '192.168.1.42',
        hostname: 'Pixel-9',
        friendlyName: 'HP Ayah',
        band: DeviceBand.wifi5ghz,
        isActive: true,
        signalStrength: -54,
        isNew: true,
        hasVpn: false,
        groupId: 1,
      );

      final decoded = Device.fromJson(dev.toJson());
      expect(decoded.mac, 'aa:bb:cc:dd:ee:ff');
      expect(decoded.ip, '192.168.1.42');
      expect(decoded.hostname, 'Pixel-9');
      expect(decoded.friendlyName, 'HP Ayah');
      expect(decoded.band, DeviceBand.wifi5ghz);
      expect(decoded.isActive, isTrue);
      expect(decoded.signalStrength, -54);
      expect(decoded.isNew, isTrue);
      expect(decoded.hasVpn, isFalse);
      expect(decoded.groupId, 1);
    });

    test('WanStatus toJson/fromJson round-trips optical & uptime metadata', () {
      const wan = WanStatus(
        isConnected: true,
        publicIp: '100.77.123.247',
        uptime: Duration(hours: 5, minutes: 22),
        connectionType: 'PPPoE',
        gponRxPower: -9.9,
        gponTxPower: 2.1,
        gponTemp: 41.5,
      );

      final decoded = WanStatus.fromJson(wan.toJson());
      expect(decoded.isConnected, isTrue);
      expect(decoded.publicIp, '100.77.123.247');
      expect(decoded.uptime, const Duration(hours: 5, minutes: 22));
      expect(decoded.connectionType, 'PPPoE');
      expect(decoded.gponRxPower, -9.9);
      expect(decoded.gponTxPower, 2.1);
      expect(decoded.gponTemp, 41.5);
    });

    test('RouterStatus & LanPortStatus toJson/fromJson round-trip cleanly', () {
      const status = RouterStatus(
        modelName: 'G-1425G-B',
        firmwareVersion: '3FE49368IJHL42',
        ipAddress: '192.168.1.1',
        serialNumber: 'ALCLF123456',
        hardwareVersion: '3FE49567AAAA',
        chipset: 'EN7528',
        uptimeSeconds: 18500,
        cpuTemp: 52.3,
        memTotalKb: 256000,
        memFreeKb: 98000,
        gponTxPower: 2.0,
        gponTemp: 42.1,
        deviceCount: 12,
        trafficInBytes: 123456789,
        trafficOutBytes: 98765432,
        wifi24BytesReceived: 1000,
        wifi24BytesSent: 2000,
        wifi5BytesReceived: 3000,
        wifi5BytesSent: 4000,
        lanPorts: [
          LanPortStatus(
            port: 1,
            isUp: true,
            speed: '1000',
            duplex: 'Full',
            bytesReceived: 5555,
            bytesSent: 6666,
          ),
        ],
      );

      final decoded = RouterStatus.fromJson(status.toJson());
      expect(decoded.modelName, 'G-1425G-B');
      expect(decoded.firmwareVersion, '3FE49368IJHL42');
      expect(decoded.ipAddress, '192.168.1.1');
      expect(decoded.serialNumber, 'ALCLF123456');
      expect(decoded.uptimeSeconds, 18500);
      expect(decoded.cpuTemp, 52.3);
      expect(decoded.memTotalKb, 256000);
      expect(decoded.memFreeKb, 98000);
      expect(decoded.deviceCount, 12);
      expect(decoded.trafficInBytes, 123456789);
      expect(decoded.trafficOutBytes, 98765432);
      expect(decoded.wifi24BytesReceived, 1000);
      expect(decoded.wifi5BytesSent, 4000);
      expect(decoded.lanPorts.length, 1);
      expect(decoded.lanPorts.first.port, 1);
      expect(decoded.lanPorts.first.isUp, isTrue);
      expect(decoded.lanPorts.first.speed, '1000');
      expect(decoded.lanPorts.first.bytesSent, 6666);
    });
  });
}
