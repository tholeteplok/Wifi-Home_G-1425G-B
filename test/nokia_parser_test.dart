import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/data/nokia/nokia_crypto.dart';
import 'package:hifi_app/data/nokia/nokia_parser.dart';
import 'package:hifi_app/models/device.dart';
import 'package:hifi_app/models/wifi_config.dart';
import 'package:pointycastle/export.dart';

void main() {
  group('NokiaParser tests', () {
    test('parseWanStatus extracts public IP and uptime from show_wan_status sample', () {
      const sampleHtml = '''
        var WanConn = {
          "ConnectionStatus": "Connected",
          "ExternalIPAddress": "10.249.201.182",
          "Uptime": 3600,
          "ConnectionType": "IP_Routed"
        };
      ''';
      final status = NokiaParser.parseWanStatus(sampleHtml);
      expect(status.isConnected, true);
      expect(status.publicIp, '10.249.201.182');
      expect(status.uptime?.inSeconds, 3600);
      expect(status.connectionType, 'IP_Routed');
      expect(status.uptimeFormatted, '1j 0m');
    });

    test('parseWanStatus prefers INTERNET connection in wan_conns and WanStatus', () {
      const statsHtml = '''
        var WanStatus={"gwwanup":1,"ExternalIPAddress":"10.249.201.182"};
        var wan_conns = [{
          wan_num:1,
          ipConns:[{
            ConnectionStatus:'Connected',
            Name:'1_TR069_R_VID_20',
            ExternalIPAddress:'10.221.11.193',
            ConnectionType:'IP_Routed',
            status:{EthernetBytesSent:100,EthernetBytesReceived:200}
          }],
          pppConns:[]
        },{
          wan_num:2,
          ipConns:[],
          pppConns:[{
            ConnectionStatus:'Connected',
            Name:'2_INTERNET_R_VID_30',
            ExternalIPAddress:'10.249.201.182',
            ConnectionType:'IP_Routed',
            status:{EthernetBytesSent:683254479,EthernetBytesReceived:3145514091}
          }]
        }];
      ''';
      final status = NokiaParser.parseWanStatus(statsHtml);
      expect(status.isConnected, true);
      expect(status.publicIp, '10.249.201.182');
      expect(status.connectionType, 'IP_Routed');

      final traffic = NokiaParser.parseTrafficStats(statsHtml);
      expect(traffic, isNotNull);
      expect(traffic!['inBytes'], 3145514291);
      expect(traffic['outBytes'], 683254579);
    });

    test('parseGponRxPower extracts Rx power from GPON status and raw DDM', () {
      const gponHtml =
          'var gpon_status = { "RXPower": "-19.45", "TXPower": "2.10" };';
      expect(NokiaParser.parseGponRxPower(gponHtml), -19.45);

      const rawDeviceHtml = '''
        var dev_info = {
          "ModelName":"G-1425G-B",
          "SerialNumber":"ALCLB453B45C",
          "HardwareVersion":"3FE49937AJAA",
          "SoftwareVersion":"3FE49568HJLI94",
          "X_ASB_COM_Chipset":"MTK7528H",
          "UpTime":24590
        };
        var mem_info = {"Total":422308,"Free":188356};
        var cpu_temperatureinfo = {"CPUTemp":"62.9\\n"};
        var gpon_status = {Enable:0,Status:'Up',TXPower:182490,RXPower:1129,TransceiverTemperature:13132};
      ''';
      final parsedDev = NokiaParser.parseDeviceStatus(rawDeviceHtml);
      expect(parsedDev.routerStatus.serialNumber, 'ALCLB453B45C');
      expect(parsedDev.routerStatus.chipset, 'MTK7528H');
      expect(parsedDev.routerStatus.cpuTemp, 62.9);
      expect(parsedDev.routerStatus.uptimeSeconds, 24590);
      expect(parsedDev.routerStatus.memUsagePercent, 55);
      expect(parsedDev.gponRxPower, closeTo(-9.47, 0.1));
      expect(parsedDev.gponTxPower, closeTo(2.61, 0.1));
      expect(parsedDev.gponTemp, closeTo(51.3, 0.1));
    });

    test('parseLanDevices parses device_cfg and alias_cfg from /lan_status.cgi?wlan', () {
      const lanWlanHtml = '''
        var device_cfg = [{
          _oid:1,
          "HostName":"Unknown_cc:a1:2b:d0:05:15",
          IPAddress:'192.168.1.70',
          MACAddress:'cc:a1:2b:d0:05:15',
          Active:0,
          InterfaceType:'Ethernet'
        },{
          _oid:2,
          "HostName":"home-server",
          IPAddress:'192.168.1.100',
          MACAddress:'00:11:22:33:44:55',
          Active:1,
          InterfaceType:'Ethernet'
        },{
          _oid:3,
          "HostName":"POCO-M7-Pro-5G",
          IPAddress:'192.168.1.69',
          MACAddress:'26:9f:8b:a3:ba:cc',
          Active:1,
          InterfaceType:'802.11ac'
        }];
        var alias_cfg = [{
          _oid:1,
          MACAddress:'cc:a1:2b:d0:05:15',
          HostName:'',
          HostAlias:'Smart TV Ruang Tengah'
        }];
      ''';

      final devs = NokiaParser.parseLanDevices(lanWlanHtml);
      expect(devs.length, 3);
      expect(devs[0].displayName, 'Smart TV Ruang Tengah');
      expect(devs[0].isActive, false);
      expect(devs[0].band, DeviceBand.wired);

      expect(devs[1].displayName, 'home-server');
      expect(devs[1].isActive, true);
      expect(devs[1].band, DeviceBand.wired);

      expect(devs[2].displayName, 'POCO-M7-Pro-5G');
      expect(devs[2].band, DeviceBand.wifi5ghz);
    });

    test('parseLanPorts extracts physical Ethernet ports from lan_ether', () {
      const lanHtml = '''
        var lan_ether = {
          1:{Enable:1,Status:'Up',X_ALU_COM_CurMaxBitRate:'1000',X_ALU_COM_CurDuplexMode:'Full',stat:{BytesSent:2480,BytesReceived:230}},
          2:{Enable:1,Status:'NoLink',X_ALU_COM_CurMaxBitRate:'Auto',X_ALU_COM_CurDuplexMode:'Auto',stat:{BytesSent:0,BytesReceived:0}}
        };
      ''';
      final ports = NokiaParser.parseLanPorts(lanHtml);
      expect(ports.length, 2);
      expect(ports[0].port, 1);
      expect(ports[0].isUp, true);
      expect(ports[0].speed, '1000');
      expect(ports[0].duplex, 'Full');
      expect(ports[1].port, 2);
      expect(ports[1].isUp, false);
    });

    test('parseOverview extracts model and firmware', () {
      const overviewHtml = '''
        var device_info = {
          "ModelName": "G-1425G-B",
          "FirmwareVersion": "3FE49466IJLI94"
        };
      ''';
      final status = NokiaParser.parseOverview(overviewHtml);
      expect(status.modelName, 'G-1425G-B');
      expect(status.firmwareVersion, '3FE49466IJLI94');
    });

    test('parseWlanConfig handles nested psks and decrypts PreSharedKey', () {
      final keys = NokiaCrypto.generateSessionKeys();
      // Enkripsi sandi test menggunakan kunci sesi
      final encryptedPsk = base64.encode(
        _testAesCbcEncrypt(
          keys.decKeyBytes,
          keys.decIvBytes,
          utf8.encode('Rahasia123'),
        ),
      );

      final wlanHtml = '''
        var wlan_config = {
          1:{
            SSID:'Narel_wifi',
            Enable:1,
            AutoChannelEnable:1,
            Channel:6,
            ChannelsInUse:'6',
            SSIDAdvertisementEnabled:1,
            IsolationEnable:0,
            BeaconType:'WPAand11i',
            WPAEncryptionModes:'TKIPandAESEncryption',
            psks:{
              1:{PreSharedKey:'$encryptedPsk'}
            }
          },
          2:{
            SSID:'Narel_Guest',
            Enable:0,
            Channel:6,
            SSIDAdvertisementEnabled:1,
            IsolationEnable:1,
            psks:{1:{PreSharedKey:'invalid_not_decrypted'}}
          }
        };
      ''';

      final configs = NokiaParser.parseWlanConfig(
        wlanHtml,
        WifiBand.ghz24,
        decKey: keys.decKeyBytes,
        decIv: keys.decIvBytes,
      );
      expect(configs.length, 2);
      expect(configs[0].id, 1);
      expect(configs[0].ssid, 'Narel_wifi');
      expect(configs[0].psk, 'Rahasia123');
      expect(configs[0].securityMode, 'WPA/WPA2 Personal');
      expect(configs[1].id, 2);
      expect(configs[1].isGuestSlot, true);
      expect(configs[1].isIsolation, true);
      expect(configs[1].isEnabled, false);
    });

    test('parseParentalControl extracts NPCProfileList, bedtime schedule, and UrlFilter', () {
      const pcHtml = '''
        var parentalCtrlList={
          "NPCProfileList":[{
            "_oid":2,
            Name:'Anak',
            HomeGroup:0,
            AccessInternet:1,
            "Schedule":[{
              "_oid":1,
              Enable:1,
              IsBedtime:1,
              StartTime:'20:00',
              EndTime:'6:00',
              DayOfWeek:'0,1,2,3,4,5,6'
            }],
            "UrlFilter":[{
              "_oid":2,
              UrlFilterEnable:1,
              BlockedUrlNumber:1,
              "UrlAddress":[{"_oid":1,Address:'www.pornhub.com'}]
            }],
            "Device":[{
              "_oid":2,
              MACAddress:'9a:7f:d7:6b:e4:0c',
              X_ASB_COM_IPAddress:'192.168.1.65',
              X_ASB_COM_Status:1
            }]
          }]
        };
      ''';
      final parsed = NokiaParser.parseParentalControl(pcHtml);
      expect(parsed.groups.length, 1);
      final anak = parsed.groups[0];
      expect(anak.oid, 2);
      expect(anak.displayName, 'Anak');
      expect(anak.sleepSchedule?.startTime, '20:00');
      expect(anak.sleepSchedule?.endTime, '06:00');
      expect(anak.sleepSchedule?.isEnabled, true);
      expect(anak.urlFilterEnabled, true);
      expect(anak.blockedUrls.first['address'], 'www.pornhub.com');
      expect(anak.deviceMacs, ['9a:7f:d7:6b:e4:0c']);
    });

    test('isLoginPage correctly identifies login forms and crypto_page', () {
      expect(NokiaParser.isLoginPage('<form id="loginform">'), true);
      expect(NokiaParser.isLoginPage('src="js_glb/crypto_page.js"'), true);
      expect(NokiaParser.isLoginPage('var pubkey = "..."; action="login.cgi"'), true);
      expect(NokiaParser.isLoginPage('<html><body>Dashboard</body></html>'), false);
    });

    test('parseLanDevices ignores nested lan_statusV6 Active:1 and merges alias_cfg as offline', () {
      const lanHtml = '''
        var device_cfg = [
          {
            _oid: 1,
            HostName: 'Laptop-Offline',
            IPAddress: '192.168.1.71',
            lan_statusV6: [{_oid: 1, Active: 1, InterfaceType: '802.11ac'}],
            MACAddress: 'aa:bb:cc:dd:ee:01',
            Active: 0,
            InterfaceType: '802.11ac'
          },
          {
            _oid: 2,
            HostName: 'HP-Online',
            IPAddress: '192.168.1.72',
            lan_statusV6: [{_oid: 1, Active: 1, InterfaceType: '802.11ac'}],
            MACAddress: 'aa:bb:cc:dd:ee:02',
            Active: 1,
            InterfaceType: '802.11ac'
          }
        ];
        var alias_cfg = [
          {_oid: 1, MACAddress: 'aa:bb:cc:dd:ee:02', HostName: 'HP-Online', HostAlias: 'HP Saya'},
          {_oid: 2, MACAddress: 'aa:bb:cc:dd:ee:99', HostName: 'Redmi-Lama', HostAlias: 'HP Lama'}
        ];
      ''';

      final devs = NokiaParser.parseLanDevices(lanHtml);
      expect(devs.length, 3);
      expect(devs[0].mac, 'aa:bb:cc:dd:ee:01');
      expect(devs[0].isActive, false);
      expect(devs[1].mac, 'aa:bb:cc:dd:ee:02');
      expect(devs[1].isActive, true);
      expect(devs[1].friendlyName, 'HP Saya');
      expect(devs[2].mac, 'aa:bb:cc:dd:ee:99');
      expect(devs[2].isActive, false);
      expect(devs[2].friendlyName, 'HP Lama');
    });

    test('parseLanDevices unescapes JS escaped quotes in HostName', () {
      const lanHtml = r'''
        var device_cfg = [
          {
            _oid: 1,
            HostName: "HUAWEI_MatePad_SE_11\'\'-20",
            IPAddress: '192.168.1.69',
            MACAddress: 'f2:a2:ce:b5:de:b5',
            Active: 1,
            InterfaceType: '802.11n'
          }
        ];
      ''';

      final devs = NokiaParser.parseLanDevices(lanHtml);
      expect(devs.length, 1);
      expect(devs.first.hostname, "HUAWEI_MatePad_SE_11''-20");
    });
  });
}

Uint8List _testAesCbcEncrypt(Uint8List key, Uint8List iv, List<int> data) {
  final plaintext = Uint8List.fromList(data);
  final cipher = CBCBlockCipher(AESEngine())
    ..init(true, ParametersWithIV(KeyParameter(key), iv));

  final padLen = 16 - (plaintext.length % 16);
  final padded = Uint8List(plaintext.length + padLen);
  padded.setRange(0, plaintext.length, plaintext);
  for (int i = plaintext.length; i < padded.length; i++) {
    padded[i] = padLen;
  }

  final output = Uint8List(padded.length);
  for (int i = 0; i < padded.length; i += 16) {
    cipher.processBlock(padded, i, output, i);
  }
  return output;
}
