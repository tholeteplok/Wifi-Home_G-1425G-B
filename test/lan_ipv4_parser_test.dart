import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/data/nokia/nokia_parser.dart';

void main() {
  test('parseLanIpv4DnsConfig lets HTML <input> override fallback defaults', () {
    const html = '''
      <html>
        <body>
          <form>
            <input type="text" name="dhcpEthStart" value="192.168.1.100">
            <input type="text" name="dhcpEthEnd" value="192.168.1.200">
            <input type="text" name="dhcpLeasedTime" value="720">
          </form>
        </body>
      </html>
    ''';

    final cfg = NokiaParser.parseLanIpv4DnsConfig(html);

    expect(cfg.formFields['dhcpEthStart'], '192.168.1.100');
    expect(cfg.formFields['dhcpEthEnd'], '192.168.1.200');
    expect(cfg.formFields['dhcpLeasedTime'], '720');
  });

  test('parseLanIpv4DnsConfig converts DHCPLeaseTime seconds and detects ISP lock & reboot flag', () {
    const html = '''
      <script>
      var ipv4_config = {
        MinAddress: '192.168.1.64',
        MaxAddress: '192.168.1.253',
        SubnetMask: '255.255.255.0',
        DNSServers: '',
        DHCPLeaseTime: 86400,
        X_ASB_COM_RebootONTAfterDNSChange: 1
      };
      var ipv4_intf = {
        IPInterfaceIPAddress: '192.168.1.254',
        IPInterfaceSubnetMask: '255.255.255.0'
      };
      function DisableInputElements() {
        disable_lanipv4();
      }
      </script>
    ''';

    final cfg = NokiaParser.parseLanIpv4DnsConfig(html);

    expect(cfg.formFields['dhcpLeasedTime'], '1440');
    expect(cfg.formFields['ethIpAddress'], '192.168.1.254');
    expect(cfg.formFields['ethSubnetMask'], '255.255.255.0');
    expect(cfg.requiresRebootOnDnsChange, isTrue);
    expect(cfg.isDnsLockedByIsp, isTrue);
  });
}
