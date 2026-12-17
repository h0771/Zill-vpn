import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pinenacl/ed25519.dart';

import 'singbox.dart';

/// رابط قائمة خوادم ظِل المجانية. يقبل:
/// - JSON: [{"name": "ألمانيا", "flag": "🇩🇪", "link": "vless://..."}]
/// - رابط اشتراك (مثل 3x-ui): روابط سطر بسطر، عادي أو base64.
const String kServersUrl =
    'https://raw.githubusercontent.com/h0771/Zill-vpn/main/servers.json';

/// المفتاح العام لتوقيع servers.json (Ed25519). المفتاح الخاص عند المالك بس، خارج المستودع.
/// أي قائمة مو موقّعة بيه تنرفض، حتى لو أحد سيطر على مكان التوزيع.
const String kServersPublicKey = 'JtgPZLhO/srRo9rapzeQTazvgI6Z39D3awC4bzOnG5E=';

class RemoteServer {
  final String name;
  final String flag;
  final String link;
  const RemoteServer(this.name, this.flag, this.link);
}

class RemoteServers {
  /// يجلب القائمة وتوقيعها (url + ".sig")، ويتحقق قبل ما يقبلها.
  static Future<List<RemoteServer>> fetch([String url = kServersUrl]) async {
    final body = await _get(url);
    final sig = (await _get('$url.sig')).trim();
    if (!verify(Uint8List.fromList(utf8.encode(body)), sig)) {
      throw const FormatException('توقيع قائمة الخوادم غلط');
    }
    return parse(body);
  }

  static bool verify(Uint8List body, String sigB64) {
    try {
      final vk = VerifyKey(Uint8List.fromList(base64.decode(kServersPublicKey)));
      return vk.verify(
          signature: Signature(Uint8List.fromList(base64.decode(sigB64))), message: body);
    } catch (_) {
      return false;
    }
  }

  static Future<String> _get(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.userAgentHeader, 'ZillVPN');
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        throw HttpException('HTTP ${res.statusCode}');
      }
      // نقرا البايتات كما هي (التوقيع على البايتات بالضبط)
      final bytes = await res.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
      return utf8.decode(bytes);
    } finally {
      client.close(force: true);
    }
  }

  static List<RemoteServer> parse(String body) {
    final t = body.trim();
    if (t.isEmpty) return const [];
    if (t.startsWith('[') || t.startsWith('{')) return _json(t);
    var text = t;
    if (!text.contains('://')) {
      try {
        var b = text.replaceAll(RegExp(r'\s'), '').replaceAll('-', '+').replaceAll('_', '/');
        while (b.length % 4 != 0) {
          b += '=';
        }
        text = utf8.decode(base64.decode(b));
      } catch (_) {
        return const [];
      }
    }
    final out = <RemoteServer>[];
    for (final line in const LineSplitter().convert(text)) {
      final l = line.trim();
      if (l.isEmpty || !l.contains('://')) continue;
      try {
        final p = ProxyLink.parse(l);
        final name = (p.remark ?? '').trim();
        out.add(RemoteServer(
            name.isEmpty ? 'خادم ظِل ${out.length + 1}' : _stripFlag(name),
            _flagOf(name),
            l));
      } catch (_) {}
    }
    return out;
  }

  static List<RemoteServer> _json(String t) {
    final d = jsonDecode(t);
    final list = d is Map ? (d['servers'] as List? ?? const []) : d as List;
    final out = <RemoteServer>[];
    for (final e in list) {
      if (e is! Map) continue;
      final link = '${e['link'] ?? e['url'] ?? ''}'.trim();
      if (link.isEmpty || ProxyLink.validate(link) != null) continue;
      out.add(RemoteServer(
        '${e['name'] ?? 'خادم ظِل ${out.length + 1}'}',
        '${e['flag'] ?? '🌐'}',
        link,
      ));
    }
    return out;
  }

  /// إذا الاسم يبدي بعلم (🇩🇪 ألمانيا) نفصله.
  static String _flagOf(String name) {
    final m = RegExp(r'^([\u{1F1E6}-\u{1F1FF}]{2})', unicode: true).firstMatch(name);
    return m?.group(1) ?? '🌐';
  }

  static String _stripFlag(String name) => name
      .replaceFirst(RegExp(r'^[\u{1F1E6}-\u{1F1FF}]{2}\s*', unicode: true), '')
      .trim();
}
