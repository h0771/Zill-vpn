import 'dart:convert';
import 'dart:io';

/// يحوّل رابط خادم (vless / vmess / trojan / ss / hysteria2 / tuic) أو ملف
/// WireGuard (.conf) إلى إعداد sing-box كامل.
class ProxyLink {
  final String protocol; // للعرض: VLESS, Trojan...
  final String host;
  final int port;
  final String? remark; // الاسم الموجود بالرابط (#name)
  final Map<String, dynamic> _json; // outbound أو endpoint بدون العنوان النهائي
  final bool isEndpoint; // WireGuard يصير endpoint بـsing-box

  ProxyLink._(this.protocol, this.host, this.port, this.remark, this._json,
      {this.isEndpoint = false});

  /// يرجّع null إذا الصيغة مو مدعومة؛ ويرمي FormatException برسالة عربية إذا ناقصة.
  static ProxyLink parse(String raw) {
    final s = raw.trim();
    if (s.isEmpty) throw const FormatException('الصق رابط الخادم أولاً.');
    final lower = s.toLowerCase();
    if (s.contains('[Interface]')) return _wireguard(s);
    if (lower.startsWith('vless://')) return _vless(s);
    if (lower.startsWith('vmess://')) return _vmess(s);
    if (lower.startsWith('trojan://')) return _trojan(s);
    if (lower.startsWith('ss://')) return _ss(s);
    if (lower.startsWith('hysteria2://') || lower.startsWith('hy2://')) {
      return _hy2(s);
    }
    if (lower.startsWith('tuic://')) return _tuic(s);
    throw const FormatException(
        'صيغة مو مدعومة. الصق رابط vless:// أو vmess:// أو trojan:// أو ss:// أو hysteria2:// أو tuic:// أو ملف WireGuard.');
  }

  /// يتحقق ويرجّع رسالة الخطأ أو null.
  static String? validate(String raw) {
    try {
      parse(raw);
      return null;
    } on FormatException catch (e) {
      return e.message;
    } catch (e) {
      return 'الرابط غلط: $e';
    }
  }

  // ------------------------------------------------------------------ أدوات

  static Uri _uri(String s) {
    // بعض الروابط فيها مسافات أو رموز غير مرمّزة بالاسم
    final hash = s.indexOf('#');
    final body = hash >= 0 ? s.substring(0, hash) : s;
    final frag = hash >= 0 ? s.substring(hash + 1) : '';
    final u = Uri.parse(body);
    return frag.isEmpty ? u : u.replace(fragment: frag);
  }

  static String? _name(Uri u) {
    if (u.fragment.isEmpty) return null;
    try {
      return Uri.decodeComponent(u.fragment);
    } catch (_) {
      return u.fragment;
    }
  }

  static String _b64(String s) {
    var t = s.trim().replaceAll('-', '+').replaceAll('_', '/');
    t = t.replaceAll(RegExp(r'\s'), '');
    while (t.length % 4 != 0) {
      t += '=';
    }
    return utf8.decode(base64.decode(t));
  }

  static void _need(bool ok, String msg) {
    if (!ok) throw FormatException(msg);
  }

  static Map<String, dynamic>? _tls(Map<String, String> q, String host,
      {bool forceTls = false, String? defaultAlpn}) {
    final security = (q['security'] ?? '').toLowerCase();
    final enabled = forceTls || security == 'tls' || security == 'reality' || security == 'xtls';
    if (!enabled) return null;
    final sni = q['sni'] ?? q['peer'] ?? q['host'] ?? host;
    final tls = <String, dynamic>{'enabled': true, 'server_name': sni};
    if (q['allowInsecure'] == '1' || q['insecure'] == '1' || q['allow_insecure'] == '1') {
      tls['insecure'] = true;
    }
    final alpn = q['alpn'] ?? defaultAlpn;
    if (alpn != null && alpn.isNotEmpty) tls['alpn'] = alpn.split(',');
    final fp = q['fp'];
    if (fp != null && fp.isNotEmpty) {
      tls['utls'] = {'enabled': true, 'fingerprint': fp};
    }
    if (security == 'reality') {
      _need(q['pbk'] != null, 'رابط Reality ناقص المفتاح العام (pbk).');
      tls['reality'] = {
        'enabled': true,
        'public_key': q['pbk'],
        if ((q['sid'] ?? '').isNotEmpty) 'short_id': q['sid'],
      };
      tls['utls'] ??= {'enabled': true, 'fingerprint': 'chrome'};
    }
    return tls;
  }

  static Map<String, dynamic>? _transport(Map<String, String> q) {
    final type = (q['type'] ?? q['net'] ?? 'tcp').toLowerCase();
    final host = q['host'];
    final path = q['path'];
    switch (type) {
      case 'ws':
        return {
          'type': 'ws',
          if (path != null && path.isNotEmpty) 'path': path,
          if (host != null && host.isNotEmpty) 'headers': {'Host': host},
        };
      case 'grpc':
        return {'type': 'grpc', 'service_name': q['serviceName'] ?? q['path'] ?? ''};
      case 'httpupgrade':
        return {
          'type': 'httpupgrade',
          if (path != null && path.isNotEmpty) 'path': path,
          if (host != null && host.isNotEmpty) 'host': host,
        };
      case 'http':
      case 'h2':
        return {
          'type': 'http',
          if (path != null && path.isNotEmpty) 'path': path,
          if (host != null && host.isNotEmpty) 'host': host.split(','),
        };
      case 'tcp':
      case 'raw':
      case '':
        if ((q['headerType'] ?? '') == 'http') {
          return {
            'type': 'http',
            if (path != null && path.isNotEmpty) 'path': path,
            if (host != null && host.isNotEmpty) 'host': host.split(','),
          };
        }
        return null;
      default:
        throw FormatException('نوع النقل "$type" مو مدعوم.');
    }
  }

  // ------------------------------------------------------------------ البروتوكولات

  static ProxyLink _vless(String s) {
    final u = _uri(s);
    _need(u.userInfo.isNotEmpty, 'رابط VLESS ناقص الـUUID.');
    _need(u.host.isNotEmpty && u.hasPort, 'رابط VLESS ناقص العنوان أو المنفذ.');
    final q = u.queryParameters;
    final j = <String, dynamic>{
      'type': 'vless',
      'uuid': Uri.decodeComponent(u.userInfo),
      if ((q['flow'] ?? '').isNotEmpty) 'flow': q['flow'],
      'packet_encoding': 'xudp',
    };
    final tls = _tls(q, u.host);
    if (tls != null) j['tls'] = tls;
    final tr = _transport(q);
    if (tr != null) j['transport'] = tr;
    return ProxyLink._('VLESS', u.host, u.port, _name(u), j);
  }

  static ProxyLink _vmess(String s) {
    final Map<String, dynamic> v;
    try {
      v = jsonDecode(_b64(s.substring(8))) as Map<String, dynamic>;
    } catch (_) {
      throw const FormatException('رابط VMess تالف.');
    }
    final host = '${v['add'] ?? ''}';
    final port = int.tryParse('${v['port']}') ?? 0;
    _need(host.isNotEmpty && port > 0, 'رابط VMess ناقص العنوان أو المنفذ.');
    _need('${v['id'] ?? ''}'.isNotEmpty, 'رابط VMess ناقص الـid.');
    final q = <String, String>{
      'type': '${v['net'] ?? 'tcp'}',
      'host': '${v['host'] ?? ''}',
      'path': '${v['path'] ?? ''}',
      'headerType': '${v['type'] ?? ''}',
      'security': '${v['tls'] ?? ''}',
      if ('${v['sni'] ?? ''}'.isNotEmpty) 'sni': '${v['sni']}',
      if ('${v['alpn'] ?? ''}'.isNotEmpty) 'alpn': '${v['alpn']}',
      if ('${v['fp'] ?? ''}'.isNotEmpty) 'fp': '${v['fp']}',
    };
    if (q['type'] == 'grpc') q['serviceName'] = q['path']!;
    final j = <String, dynamic>{
      'type': 'vmess',
      'uuid': '${v['id']}',
      'security': '${v['scy'] ?? 'auto'}'.isEmpty ? 'auto' : '${v['scy'] ?? 'auto'}',
      'alter_id': int.tryParse('${v['aid'] ?? 0}') ?? 0,
      'packet_encoding': 'xudp',
    };
    final tls = _tls(q, host);
    if (tls != null) j['tls'] = tls;
    final tr = _transport(q);
    if (tr != null) j['transport'] = tr;
    final ps = '${v['ps'] ?? ''}';
    return ProxyLink._('VMess', host, port, ps.isEmpty ? null : ps, j);
  }

  static ProxyLink _trojan(String s) {
    final u = _uri(s);
    _need(u.userInfo.isNotEmpty, 'رابط Trojan ناقص كلمة السر.');
    _need(u.host.isNotEmpty && u.hasPort, 'رابط Trojan ناقص العنوان أو المنفذ.');
    final q = Map<String, String>.from(u.queryParameters);
    if ((q['security'] ?? '').isEmpty) q['security'] = 'tls';
    final j = <String, dynamic>{
      'type': 'trojan',
      'password': Uri.decodeComponent(u.userInfo),
    };
    final tls = _tls(q, u.host);
    if (tls != null) j['tls'] = tls;
    final tr = _transport(q);
    if (tr != null) j['transport'] = tr;
    return ProxyLink._('Trojan', u.host, u.port, _name(u), j);
  }

  static ProxyLink _ss(String s) {
    var body = s.substring(5);
    String? name;
    final hash = body.indexOf('#');
    if (hash >= 0) {
      name = Uri.decodeComponent(body.substring(hash + 1));
      body = body.substring(0, hash);
    }
    final qi = body.indexOf('?');
    if (qi >= 0) body = body.substring(0, qi);
    body = body.replaceAll('/', '');
    String userinfo, hostport;
    if (body.contains('@')) {
      final at = body.lastIndexOf('@');
      userinfo = Uri.decodeComponent(body.substring(0, at));
      hostport = body.substring(at + 1);
      if (!userinfo.contains(':')) {
        try {
          userinfo = _b64(userinfo);
        } catch (_) {}
      }
    } else {
      // الصيغة القديمة: base64(method:pass@host:port)
      final dec = _b64(body);
      final at = dec.lastIndexOf('@');
      _need(at > 0, 'رابط Shadowsocks تالف.');
      userinfo = dec.substring(0, at);
      hostport = dec.substring(at + 1);
    }
    final c = userinfo.indexOf(':');
    _need(c > 0, 'رابط Shadowsocks ناقص الطريقة أو كلمة السر.');
    final hp = Uri.parse('ss://$hostport');
    _need(hp.host.isNotEmpty && hp.hasPort, 'رابط Shadowsocks ناقص العنوان أو المنفذ.');
    return ProxyLink._('Shadowsocks', hp.host, hp.port, name, {
      'type': 'shadowsocks',
      'method': userinfo.substring(0, c),
      'password': userinfo.substring(c + 1),
    });
  }

  static ProxyLink _hy2(String s) {
    final u = _uri(s.replaceFirst(RegExp(r'^hy2://', caseSensitive: false), 'hysteria2://'));
    _need(u.host.isNotEmpty, 'رابط Hysteria2 ناقص العنوان.');
    final q = u.queryParameters;
    final port = u.hasPort ? u.port : 443;
    final j = <String, dynamic>{
      'type': 'hysteria2',
      if (u.userInfo.isNotEmpty) 'password': Uri.decodeComponent(u.userInfo),
      'tls': _tls(q, u.host, forceTls: true, defaultAlpn: 'h3'),
    };
    if ((q['obfs'] ?? '').isNotEmpty) {
      j['obfs'] = {'type': q['obfs'], 'password': q['obfs-password'] ?? ''};
    }
    final ports = q['mport'];
    if (ports != null && ports.isNotEmpty) {
      j['server_ports'] = ports.split(',').map((p) => p.replaceAll('-', ':')).toList();
    }
    return ProxyLink._('Hysteria2', u.host, port, _name(u), j);
  }

  static ProxyLink _tuic(String s) {
    final u = _uri(s);
    _need(u.userInfo.contains(':'), 'رابط TUIC ناقص uuid:password.');
    _need(u.host.isNotEmpty && u.hasPort, 'رابط TUIC ناقص العنوان أو المنفذ.');
    final q = u.queryParameters;
    final ui = Uri.decodeComponent(u.userInfo);
    final c = ui.indexOf(':');
    return ProxyLink._('TUIC', u.host, u.port, _name(u), {
      'type': 'tuic',
      'uuid': ui.substring(0, c),
      'password': ui.substring(c + 1),
      'congestion_control': q['congestion_control'] ?? 'bbr',
      'tls': _tls(q, u.host, forceTls: true, defaultAlpn: 'h3'),
    });
  }

  /// ملف WireGuard: [Interface] واحد وأي عدد من [Peer].
  static ProxyLink _wireguard(String conf) {
    final sections = <String, List<Map<String, String>>>{};
    Map<String, String>? cur;
    for (final raw in const LineSplitter().convert(conf)) {
      final line = raw.split('#').first.trim();
      if (line.isEmpty) continue;
      final h = RegExp(r'^\[(\w+)\]$').firstMatch(line);
      if (h != null) {
        cur = <String, String>{};
        sections.putIfAbsent(h.group(1)!.toLowerCase(), () => []).add(cur);
        continue;
      }
      final eq = line.indexOf('=');
      if (eq <= 0 || cur == null) continue;
      final k = line.substring(0, eq).trim().toLowerCase();
      final v = line.substring(eq + 1).trim();
      // مفاتيح تتكرر (Address, AllowedIPs) تنجمع
      cur[k] = cur.containsKey(k) ? '${cur[k]},$v' : v;
    }
    final iface = (sections['interface'] ?? const []).isEmpty ? null : sections['interface']!.first;
    final peersRaw = sections['peer'] ?? const [];
    _need(iface != null, 'ملف WireGuard ناقص قسم [Interface].');
    _need(iface!['privatekey'] != null, 'ملف WireGuard ناقص PrivateKey.');
    _need(iface['address'] != null, 'ملف WireGuard ناقص Address.');
    _need(peersRaw.isNotEmpty, 'ملف WireGuard ناقص قسم [Peer].');

    List<String> list(String? v) =>
        (v ?? '').split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

    final peers = <Map<String, dynamic>>[];
    String? firstHost;
    int firstPort = 51820;
    for (final p in peersRaw) {
      _need(p['publickey'] != null, 'ملف WireGuard: أحد أقسام [Peer] ناقص PublicKey.');
      final ep = p['endpoint'];
      _need(ep != null, 'ملف WireGuard: أحد أقسام [Peer] ناقص Endpoint.');
      String host;
      int port;
      if (ep!.startsWith('[')) {
        final end = ep.indexOf(']');
        host = ep.substring(1, end);
        port = int.tryParse(ep.length > end + 2 ? ep.substring(end + 2) : '') ?? 51820;
      } else {
        final c = ep.lastIndexOf(':');
        host = c > 0 ? ep.substring(0, c) : ep;
        port = c > 0 ? int.tryParse(ep.substring(c + 1)) ?? 51820 : 51820;
      }
      firstHost ??= host;
      if (peers.isEmpty) firstPort = port;
      final allowed = list(p['allowedips']);
      final ka = int.tryParse(p['persistentkeepalive'] ?? '');
      peers.add({
        '_host': host,
        'port': port,
        'public_key': p['publickey'],
        if (p['presharedkey'] != null) 'pre_shared_key': p['presharedkey'],
        'allowed_ips': allowed.isEmpty ? ['0.0.0.0/0', '::/0'] : allowed,
        if (ka != null) 'persistent_keepalive_interval': ka,
      });
    }
    final mtu = int.tryParse(iface['mtu'] ?? '');
    return ProxyLink._('WireGuard', firstHost!, firstPort, null, {
      'type': 'wireguard',
      'address': list(iface['address']),
      'private_key': iface['privatekey'],
      if (mtu != null) 'mtu': mtu,
      'peers': peers,
    }, isEndpoint: true);
  }

  /// مواقع تمشي مباشرة بدون VPN افتراضياً: الحكومة والبنوك والدفع العراقية
  /// (ترفض IP أجنبي غالباً). القائمة تنعدّل هنا.
  static const iraqDirectDomains = <String>[
    'gov.iq', // كل البوابات الحكومية
    'cbi.iq', // البنك المركزي
    'qi.iq', // كي كارد
    'zaincash.iq',
    'tbi.com.iq', // المصرف العراقي للتجارة
  ];

  /// قائمة عناوين IP العراقية (Loyalsoldier geoip) لوضع «كل مواقع العراق مباشرة».
  static const iraqGeoipUrl =
      'https://raw.githubusercontent.com/Loyalsoldier/geoip/release/srs/iq.srs';

  static Future<String> _resolve(String host) async {
    if (InternetAddress.tryParse(host) != null) return host;
    try {
      final r = await InternetAddress.lookup(host).timeout(const Duration(seconds: 5));
      final v4 = r.where((a) => a.type == InternetAddressType.IPv4);
      return (v4.isNotEmpty ? v4.first : r.first).address;
    } catch (_) {
      throw FormatException('ما گدرت ألگى عنوان الخادم $host. تأكد من الإنترنت.');
    }
  }

  // ------------------------------------------------------------------ الإعداد

  /// يبني إعداد sing-box كامل. يحلّ اسم الخادم لـIP قبل التشغيل حتى ما نحتاج DNS محلي.
  /// الـoutbound (أو الـendpoint لـWireGuard) مالته بعد حل اسم الخادم لـIP.
  Future<Map<String, dynamic>> _resolved(String tag) async {
    final o = Map<String, dynamic>.from(_json)..['tag'] = tag;
    if (isEndpoint) {
      final peers = <Map<String, dynamic>>[];
      for (final p in (o['peers'] as List)) {
        final m = Map<String, dynamic>.from(p as Map);
        m['address'] = await _resolve(m.remove('_host') as String);
        peers.add(m);
      }
      o['peers'] = peers;
    } else {
      o['server'] = await _resolve(host);
      o['server_port'] = port;
    }
    return o;
  }

  /// إعداد لخادم واحد.
  Future<String> buildConfig({bool iraqAll = false}) =>
      buildGroupConfig([this], iraqAll: iraqAll);

  /// منفذ البروكسي المحلي اللي يستعمله فحص الإنترنت (127.0.0.1 بس).
  static const probePort = 20877;

  /// رابط اختبار الجودة عبر النفق (urltest).
  static const probeUrl = 'https://cp.cloudflare.com/generate_204';

  /// إعداد كامل. خادم واحد: outbound اسمه proxy.
  /// أكثر من خادم: مجموعة urltest اسمها proxy، النواة تقيس كل خادم عبر النفق
  /// نفسه وتختار الأسرع، وتبدّل تلقائياً إذا وقع.
  /// [iraqAll]: كل المواقع والعناوين العراقية مباشرة (مو بس الحكومة والبنوك).
  /// أسماء الخوادم تنحل من جديد عند كل اتصال؛ الخادم اللي ما ينحل ينشال من المجموعة.
  static Future<String> buildGroupConfig(List<ProxyLink> links,
      {bool iraqAll = false}) async {
    if (links.isEmpty) throw const FormatException('ماكو خوادم.');
    final members = <Map<String, dynamic>>[];
    FormatException? lastErr;
    for (var i = 0; i < links.length; i++) {
      try {
        members.add(await links[i]._resolved(links.length == 1 ? 'proxy' : 'proxy-${i + 1}'));
      } on FormatException catch (e) {
        lastErr = e;
      }
    }
    if (members.isEmpty) throw lastErr!;
    bool isEp(Map<String, dynamic> m) => m['type'] == 'wireguard';
    final group = links.length == 1
        ? null
        : <String, dynamic>{
            'type': 'urltest',
            'tag': 'proxy',
            'outbounds': members.map((m) => m['tag']).toList(),
            'url': probeUrl,
            'interval': '3m',
            'tolerance': 50,
            'idle_timeout': '30m',
            'interrupt_exist_connections': true,
          };
    final endpoints = members.where(isEp).toList();
    final cfg = <String, dynamic>{
      'log': {'level': 'warn'},
      'dns': {
        'servers': [
          {'type': 'tls', 'tag': 'remote', 'server': '1.1.1.1', 'detour': 'proxy'},
        ],
        'final': 'remote',
        // IPv4 بس: أغلب الخوادم ما بيها IPv6، وهيچ ما يطلع طلب IPv6 برّه النفق
        'strategy': 'ipv4_only',
      },
      'inbounds': [
        {
          'type': 'tun',
          'tag': 'tun-in',
          'address': ['172.19.0.1/30', 'fdfe:dcba:9876::1/126'],
          'mtu': 9000,
          'auto_route': true,
          'strict_route': true,
          'stack': 'mixed',
        },
        // بروكسي محلي للتطبيق بس: فحص «الإنترنت يشتغل؟» يمر من نفس طريق المستخدم
        {'type': 'mixed', 'tag': 'probe-in', 'listen': '127.0.0.1', 'listen_port': probePort},
      ],
      if (endpoints.isNotEmpty) 'endpoints': endpoints,
      'outbounds': [
        ...members.where((m) => !isEp(m)),
        if (group != null) group,
        {'type': 'direct', 'tag': 'direct'},
      ],
      'route': {
        'rules': [
          {'action': 'sniff'},
          {'inbound': ['probe-in'], 'outbound': 'proxy'},
          {'protocol': 'dns', 'action': 'hijack-dns'},
          {'ip_is_private': true, 'outbound': 'direct'},
          // IPv6 يدخل النفق (TUN بيه عنوان v6) بس ينرفض فوراً: ماكو تسرب، والتطبيقات ترجع لـIPv4 بسرعة
          {'ip_version': 6, 'action': 'reject'},
          {'domain_suffix': iraqDirectDomains, 'outbound': 'direct'},
          if (iraqAll) {'domain_suffix': ['iq'], 'outbound': 'direct'},
          if (iraqAll) {'rule_set': ['geoip-iq'], 'outbound': 'direct'},
        ],
        if (iraqAll)
          'rule_set': [
            {
              'type': 'remote',
              'tag': 'geoip-iq',
              'format': 'binary',
              'url': iraqGeoipUrl,
              'download_detour': 'direct',
            }
          ],
        'final': 'proxy',
        'auto_detect_interface': true,
      },
    };
    return jsonEncode(cfg);
  }
}
