import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/data/service/speedtest_service.dart';

void main() {
  group('SpeedtestService LibreSpeed tests', () {
    test('parseLibreSpeedServers parses official JSON and resolves URIs cleanly', () {
      const sampleJson = '''
      [
        {
          "name": "Tokyo, Japan (A573)",
          "server": "https://librespeed.a573.net/",
          "dlURL": "backend/garbage.php",
          "ulURL": "backend/empty.php",
          "pingURL": "backend/empty.php"
        },
        {
          "name": "Frankfurt, Germany (Clouvider)",
          "server": "https://fra.speedtest.clouvider.net/backend",
          "dlURL": "garbage.php",
          "ulURL": "empty.php",
          "pingURL": "empty.php"
        }
      ]
      ''';

      final servers = SpeedtestService.parseLibreSpeedServers(sampleJson);
      expect(servers.length, 2);

      expect(servers[0].name, 'Tokyo, Japan (A573)');
      expect(
        servers[0].downloadUri.toString(),
        startsWith('https://librespeed.a573.net/backend/garbage.php?ckSize=4'),
      );
      expect(
        servers[0].uploadUri.toString(),
        'https://librespeed.a573.net/backend/empty.php',
      );

      expect(
        servers[1].downloadUri.toString(),
        startsWith('https://fra.speedtest.clouvider.net/backend/garbage.php?ckSize=4'),
      );
      expect(
        servers[1].uploadUri.toString(),
        'https://fra.speedtest.clouvider.net/backend/empty.php',
      );
    });

    test('evaluateQuality categorizes speed tiers accurately', () {
      expect(SpeedtestService.evaluateQuality(120.5), 'Sangat Cepat');
      expect(SpeedtestService.evaluateQuality(22.0), 'Lancar');
      expect(SpeedtestService.evaluateQuality(8.5), 'Cukup');
      expect(SpeedtestService.evaluateQuality(2.1), 'Lambat');
    });

    test('pickWarmPingMs ignores zero/invalid samples and picks lowest warm sample', () {
      expect(SpeedtestService.pickWarmPingMs([0, 42, 18, 25]), 18);
      expect(SpeedtestService.pickWarmPingMs([0, -1]), 0);
      expect(SpeedtestService.pickWarmPingMs([]), 0);
    });

    test('formatCloudflareName extracts 3-letter PoP airport code from cf-ray', () {
      expect(
        SpeedtestService.formatCloudflareName('8e1234abcd567890-CGK'),
        'Cloudflare Edge (CGK)',
      );
      expect(
        SpeedtestService.formatCloudflareName('8e1234abcd567890-sin'),
        'Cloudflare Edge (SIN)',
      );
      expect(SpeedtestService.formatCloudflareName(null), 'Cloudflare Edge');
      expect(SpeedtestService.formatCloudflareName('invalid'), 'Cloudflare Edge');
    });

    test('LibreSpeedServer preserves existing query params when appending cache-buster', () {
      const cf = LibreSpeedServer(
        name: 'Cloudflare Edge',
        serverUrl: 'https://speed.cloudflare.com',
        dlPath: '__down?bytes=8000000',
        ulPath: '__up',
        pingPath: '__down?bytes=0',
      );
      expect(
        cf.downloadUri.toString(),
        startsWith('https://speed.cloudflare.com/__down?bytes=8000000&r='),
      );
      expect(
        cf.pingUri.toString(),
        startsWith('https://speed.cloudflare.com/__down?bytes=0&r='),
      );
      expect(cf.uploadUri.toString(), 'https://speed.cloudflare.com/__up');
    });
  });
}
