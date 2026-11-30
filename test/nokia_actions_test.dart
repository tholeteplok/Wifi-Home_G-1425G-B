import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/data/nokia/nokia_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Pubkey RSA-1024 publik dari dump firmware (bukan rahasia; halaman login memuatnya).
const _pubkeyJs = r'''-----BEGIN PUBLIC KEY-----\
MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQDak4c0pDKwZl6gSW2wHu4gTG3x\
ldlZsilb/QpDRzmTWVz5pMDVGooJ6k8BJvM7s1rYd2DM7ydkOERMAcDiSz/FeCiG\
NZeZI8UXWyS+D6skJ+lYS5m215CipS9EAfE0ELYAfaC1GqIjFYhJjsd3VQOR3RGZ\
4K0sFhaM//OR/lJl7wIDAQAB\
-----END PUBLIC KEY-----\
''';

class _Recorded {
  final String method;
  final String pathAndQuery;
  final String body;
  _Recorded(this.method, this.pathAndQuery, this.body);
}

(NokiaClient, List<_Recorded>) _buildClient() {
  final log = <_Recorded>[];
  final mock = MockClient((req) async {
    final pq = req.url.hasQuery ? '${req.url.path}?${req.url.query}' : req.url.path;
    log.add(_Recorded(req.method, pq, req.body));

    if (req.url.path == '/' && req.method == 'GET') {
      return http.Response(
        'var nonce = "N0nce"; var token = "T0ken"; var pubkey = \'$_pubkeyJs\';',
        200,
      );
    }
    if (req.url.path == '/login.cgi') {
      return http.Response('', 299, headers: {
        'x-sid': 'SID123',
        'set-cookie': 'sid=SID123; Path=/',
      });
    }
    if (req.url.path == '/parental_control.cgi' && req.method == 'GET') {
      return http.Response(
        '<html><script>var pubkey = \'$_pubkeyJs\'; var x=\'csrf_token=CSRF9999\';</script></html>',
        200,
      );
    }
    return http.Response('', 200);
  });
  return (NokiaClient(host: '192.168.1.254', httpClient: mock), log);
}

void main() {
  test('createParentalGroup: add_group_N dikirim TERENKRIPSI (sesuai PWA)', () async {
    final (client, log) = _buildClient();
    await client.createParentalGroup(
      name: 'Paused',
      username: 'u',
      password: 'p',
    );

    final post = log.lastWhere((r) => r.pathAndQuery == '/parental_control.cgi?add_group_N');
    expect(post.method, 'POST');
    expect(post.body, startsWith('encrypted=1'));
    expect(post.body.contains('add_group_name'), isFalse);
    expect(post.body.contains('Paused'), isFalse);
  });

  test('setGroupInternet & moveDeviceGroup memakai endpoint terenkripsi yang benar', () async {
    final (client, log) = _buildClient();
    await client.setGroupInternet(3, false, username: 'u', password: 'p');
    await client.moveDeviceGroup(
      deviceOid: 7,
      fromGroupOid: 1,
      toGroupOid: 3,
      username: 'u',
      password: 'p',
    );

    final chg = log.lastWhere((r) => r.pathAndQuery == '/parental_control.cgi?chg_internet_N');
    final mv = log.lastWhere((r) => r.pathAndQuery == '/parental_control.cgi?move_device_N');
    expect(chg.method, 'POST');
    expect(chg.body, startsWith('encrypted=1'));
    expect(mv.method, 'POST');
    expect(mv.body, startsWith('encrypted=1'));
  });

  test('addDeviceToGroup memakai form PLAINTEXT dengan csrf_token', () async {
    final (client, log) = _buildClient();
    await client.addDeviceToGroup(
      mac: 'aa:bb:cc:dd:ee:ff',
      groupOid: 2,
      username: 'u',
      password: 'p',
    );
    final post = log.lastWhere((r) => r.pathAndQuery == '/parental_control.cgi?add_device_N');
    expect(post.body, contains('add_device_mac=aa%3Abb%3Acc%3Add%3Aee%3Aff'));
    expect(post.body, contains('group_id_device=2'));
    expect(post.body, contains('csrf_token=CSRF9999'));
  });

  test('addBlockedUrl mengirim add_url_N lalu mengaktifkan enable_url_N (url_en=1)', () async {
    final (client, log) = _buildClient();
    await client.addBlockedUrl(
      groupOid: 1,
      url: 'gateway.discord.gg',
      username: 'u',
      password: 'p',
    );

    final addPost = log.lastWhere((r) => r.pathAndQuery == '/parental_control.cgi?add_url_N');
    final enablePost = log.lastWhere((r) => r.pathAndQuery == '/parental_control.cgi?enable_url_N');
    expect(addPost.method, 'POST');
    expect(addPost.body, contains('group_url_input=gateway.discord.gg'));
    expect(addPost.body, contains('group_id_url=1'));
    expect(enablePost.method, 'POST');
    expect(enablePost.body, startsWith('encrypted=1'));
  });
}
