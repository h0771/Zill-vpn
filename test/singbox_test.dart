import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zill_vpn/remote_servers.dart';
import 'package:zill_vpn/singbox.dart';

Future<Map<String, dynamic>> cfg(String link, {bool iraqAll = false}) async =>
    jsonDecode(await ProxyLink.parse(link).buildConfig(iraqAll: iraqAll))
        as Map<String, dynamic>;

Map<String, dynamic> proxyOf(Map<String, dynamic> c) {
  final all = [...(c['outbounds'] as List), ...((c['endpoints'] as List?) ?? const [])];
  return all.firstWhere((o) => o['tag'] == 'proxy') as Map<String, dynamic>;
}

void main() {
  test('VLESS Reality', () async {
    final c = await cfg('vless://11111111-2222-3333-4444-555555555555@1.2.3.4:443'
        '?security=reality&sni=www.microsoft.com&fp=chrome&pbk=PUBKEY&sid=ab12'
        '&flow=xtls-rprx-vision&type=tcp#%D8%A3%D9%84%D9%85%D8%A7%D9%86%D9%8A%D8%A7');
    final p = proxyOf(c);
    expect(p['type'], 'vless');
    expect(p['server'], '1.2.3.4');
    expect(p['server_port'], 443);
    expect(p['flow'], 'xtls-rprx-vision');
    expect(p['tls']['server_name'], 'www.microsoft.com');
    expect(p['tls']['reality']['public_key'], 'PUBKEY');
    expect(p['tls']['reality']['short_id'], 'ab12');
    expect(p['tls']['utls']['fingerprint'], 'chrome');
    expect(ProxyLink.parse('vless://u@1.2.3.4:443?security=reality&pbk=k#%D8%A3').remark, 'أ');
  });

  test('VLESS ws + tls', () async {
    final p = proxyOf(await cfg(
        'vless://uuid@5.6.7.8:443?security=tls&type=ws&path=%2Fws&host=cdn.example.com&sni=cdn.example.com'));
    expect(p['transport']['type'], 'ws');
    expect(p['transport']['path'], '/ws');
    expect(p['transport']['headers']['Host'], 'cdn.example.com');
  });

  test('VMess base64', () async {
    final j = base64.encode(utf8.encode(jsonEncode({
      'v': '2', 'ps': 'vm', 'add': '9.9.9.9', 'port': '8443', 'id': 'abc',
      'aid': '0', 'net': 'grpc', 'path': 'svc', 'tls': 'tls', 'sni': 's.com'
    })));
    final p = proxyOf(await cfg('vmess://$j'));
    expect(p['type'], 'vmess');
    expect(p['server_port'], 8443);
    expect(p['transport']['type'], 'grpc');
    expect(p['transport']['service_name'], 'svc');
    expect(p['tls']['server_name'], 's.com');
  });

  test('Trojan defaults to TLS', () async {
    final p = proxyOf(await cfg('trojan://pass@1.1.1.2:443?sni=t.com#t'));
    expect(p['password'], 'pass');
    expect(p['tls']['enabled'], true);
    expect(p['tls']['server_name'], 't.com');
  });

  test('Shadowsocks SIP002 and legacy', () async {
    final a = proxyOf(await cfg('ss://YWVzLTEyOC1nY206dGVzdA@1.2.3.4:8388#x'));
    expect(a['method'], 'aes-128-gcm');
    expect(a['password'], 'test');
    final legacy = base64.encode(utf8.encode('chacha20-ietf-poly1305:pw@4.3.2.1:999'));
    final b = proxyOf(await cfg('ss://$legacy'));
    expect(b['server'], '4.3.2.1');
    expect(b['server_port'], 999);
  });

  test('Hysteria2 with obfs', () async {
    final p = proxyOf(await cfg(
        'hysteria2://secret@2.2.2.2:8443?sni=h.com&obfs=salamander&obfs-password=op&insecure=1'));
    expect(p['type'], 'hysteria2');
    expect(p['password'], 'secret');
    expect(p['obfs']['type'], 'salamander');
    expect(p['tls']['insecure'], true);
    expect(p['tls']['alpn'], ['h3']);
  });

  test('TUIC', () async {
    final p = proxyOf(await cfg('tuic://uid:pw@3.3.3.3:443?sni=q.com&congestion_control=cubic'));
    expect(p['uuid'], 'uid');
    expect(p['password'], 'pw');
    expect(p['congestion_control'], 'cubic');
  });

  test('WireGuard with two peers', () async {
    const conf = '''
[Interface]
PrivateKey = PRIV=
Address = 10.0.0.2/32, fd00::2/128
MTU = 1280

[Peer]
PublicKey = PUB1=
AllowedIPs = 0.0.0.0/0
Endpoint = 7.7.7.7:51820
PersistentKeepalive = 25

[Peer]
PublicKey = PUB2=
PresharedKey = PSK=
AllowedIPs = ::/0
Endpoint = [2001:db8::1]:51821
''';
    final c = await cfg(conf);
    final ep = proxyOf(c);
    expect(ep['type'], 'wireguard');
    expect(ep['address'], ['10.0.0.2/32', 'fd00::2/128']);
    expect(ep['mtu'], 1280);
    final peers = ep['peers'] as List;
    expect(peers.length, 2);
    expect(peers[0]['address'], '7.7.7.7');
    expect(peers[0]['persistent_keepalive_interval'], 25);
    expect(peers[1]['address'], '2001:db8::1');
    expect(peers[1]['port'], 51821);
    expect(peers[1]['pre_shared_key'], 'PSK=');
    expect(peers[1].containsKey('_host'), false);
    expect((c['outbounds'] as List).any((o) => o['tag'] == 'proxy'), false);
  });

  test('Iraq routing: gov/banks always, all-Iraq optional', () async {
    const link = 'trojan://p@1.1.1.2:443';
    final off = await cfg(link);
    final rulesOff = jsonEncode(off['route']['rules']);
    expect(rulesOff.contains('gov.iq'), true);
    expect(off['route'].containsKey('rule_set'), false);
    final on = await cfg(link, iraqAll: true);
    expect((on['route']['rule_set'] as List).first['tag'], 'geoip-iq');
    expect(jsonEncode(on['route']['rules']).contains('"domain_suffix":["iq"]'), true);
  });

  test('Bad links give Arabic errors', () {
    expect(ProxyLink.validate(''), isNotNull);
    expect(ProxyLink.validate('http://x'), isNotNull);
    expect(ProxyLink.validate('vless://@:443'), isNotNull);
    expect(ProxyLink.validate('vless://u@1.2.3.4:443?security=reality'), contains('pbk'));
  });

  test('servers.json signature verifies; tampering fails', () {
    final body = File('servers.json').readAsBytesSync();
    final sig = File('servers.json.sig').readAsStringSync().trim();
    expect(RemoteServers.verify(Uint8List.fromList(body), sig), true);
    final bad = Uint8List.fromList([...body, 32]);
    expect(RemoteServers.verify(bad, sig), false);
  });

  test('subscription parsing (base64 lines)', () {
    final sub = base64.encode(utf8.encode(
        'vless://u@1.2.3.4:443?security=reality&pbk=k#%F0%9F%87%A9%F0%9F%87%AA%20Germany\n'
        'trojan://p@5.5.5.5:443#Second\n'
        'garbage line\n'));
    final list = RemoteServers.parse(sub);
    expect(list.length, 2);
    expect(list[0].flag, '🇩🇪');
    expect(list[0].name, 'Germany');
    expect(list[1].name, 'Second');
  });

  test('urltest group: all servers, auto-select + failover', () async {
    final links = [
      'vless://u@1.2.3.4:443?security=reality&pbk=k&sid=ab&flow=xtls-rprx-vision&fp=chrome&sni=www.microsoft.com',
      'hysteria2://pw@1.2.3.4:443?sni=www.microsoft.com&obfs=salamander&obfs-password=op&insecure=1',
      'trojan://p@5.5.5.5:443',
    ].map(ProxyLink.parse).toList();
    final c = jsonDecode(await ProxyLink.buildGroupConfig(links)) as Map<String, dynamic>;
    final outs = (c['outbounds'] as List).cast<Map>();
    final group = outs.firstWhere((o) => o['tag'] == 'proxy');
    expect(group['type'], 'urltest');
    expect(group['outbounds'], ['proxy-1', 'proxy-2', 'proxy-3']);
    expect(group['url'], ProxyLink.probeUrl);
    expect(outs.where((o) => (o['tag'] as String).startsWith('proxy-')).length, 3);
    expect(c['route']['final'], 'proxy');
    expect(c['dns']['servers'][0]['detour'], 'proxy');
  });

  test('group skips servers that fail to resolve', () async {
    final links = [
      ProxyLink.parse('trojan://p@does-not-exist.invalid:443'),
      ProxyLink.parse('trojan://p@5.5.5.5:443'),
    ];
    final c = jsonDecode(await ProxyLink.buildGroupConfig(links)) as Map<String, dynamic>;
    final group = (c['outbounds'] as List).firstWhere((o) => o['tag'] == 'proxy');
    expect(group['outbounds'], ['proxy-2']);
  });

  test('IPv6 cannot leak: v4-only DNS and v6 rejected inside tunnel', () async {
    final c = await cfg('trojan://p@1.1.1.2:443');
    expect(c['dns']['strategy'], 'ipv4_only');
    final rules = (c['route']['rules'] as List).cast<Map>();
    final v6 = rules.indexWhere((r) => r['ip_version'] == 6);
    expect(rules[v6]['action'], 'reject');
    // قبل أي قاعدة direct للمواقع
    expect(v6 < rules.indexWhere((r) => r['domain_suffix'] != null), true);
    expect((c['inbounds'][0]['address'] as List).any((a) => a.toString().contains(':')), true);
  });
}
