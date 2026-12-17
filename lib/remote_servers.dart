import 'dart:convert';
import 'dart:io';

import 'singbox.dart';

/// رابط قائمة خوادم ظِل المجانية. يقبل:
/// - JSON: [{"name": "ألمانيا", "flag": "🇩🇪", "link": "vless://..."}]
/// - رابط اشتراك (مثل 3x-ui): روابط سطر بسطر، عادي أو base64.
const String kServersUrl =
    'https://raw.githubusercontent.com/h0771/Zill-vpn/main/servers.json';

class RemoteServer {
  final String name;
  final String flag;
  final String link;
  const RemoteServer(this.name, this.flag, this.link);
}

class RemoteServers {
  /// يجلب القائمة ويحللها. يرمي خطأ إذا فشل الاتصال.
  static Future<List<RemoteServer>> fetch([String url = kServersUrl]) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.userAgentHeader, 'ZillVPN');
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        throw HttpException('HTTP ${res.statusCode}');
      }
      final body = await res.transform(utf8.decoder).join();
      return parse(body);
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
