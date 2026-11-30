import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/data/service/companion_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('AdGuard user_rules safety', () {
    test('aborts without POSTing set_rules when filtering/status fails (500)',
        () async {
      bool postedSetRules = false;
      final mockHttp = MockClient((req) async {
        if (req.url.path == '/control/filtering/status') {
          return http.Response('Internal Server Error', 500);
        }
        if (req.url.path == '/control/filtering/set_rules') {
          postedSetRules = true;
          return http.Response('OK', 200);
        }
        return http.Response('Not Found', 404);
      });

      final client = CompanionClient(httpClient: mockHttp);
      final ok = await client.setAdGuardDomainBlocked(
        domain: 'tiktok.com',
        blocked: true,
      );

      expect(ok, isFalse);
      expect(postedSetRules, isFalse);
    });

    test('preserves existing user_rules when adding a new blocked domain',
        () async {
      List<dynamic>? postedRules;
      final mockHttp = MockClient((req) async {
        if (req.url.path == '/control/filtering/status') {
          return http.Response(
            json.encode({
              'user_rules': ['||a.com^']
            }),
            200,
          );
        }
        if (req.url.path == '/control/filtering/set_rules') {
          final body = json.decode(req.body) as Map<String, dynamic>;
          postedRules = body['rules'] as List<dynamic>?;
          return http.Response('OK', 200);
        }
        return http.Response('Not Found', 404);
      });

      final client = CompanionClient(httpClient: mockHttp);
      final ok = await client.setAdGuardDomainBlocked(
        domain: 'tiktok.com',
        blocked: true,
      );

      expect(ok, isTrue);
      expect(postedRules, containsAll(['||a.com^', '||tiktok.com^']));
    });
  });
}
