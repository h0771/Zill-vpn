import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'native.dart';
import 'theme.dart';

/// نسخة التطبيق. لازم تطابق `version:` بـpubspec.yaml (الـCI يتأكد قبل الإصدار).
const String kAppVersion = '1.0.0';

/// صفحة التنزيل (GitHub Pages).
const String kDownloadPage = 'https://h0771.github.io/Zill-vpn/';

const _api = 'https://api.github.com/repos/h0771/Zill-vpn/releases/latest';
const _kSkipped = 'update_skipped_v1';

/// يرجّع أكبر من صفر إذا a أحدث من b ("1.2.0" > "1.1.9").
int compareVersions(String a, String b) {
  List<int> p(String v) => v
      .replaceFirst(RegExp(r'^v'), '')
      .split(RegExp(r'[.+-]'))
      .take(3)
      .map((e) => int.tryParse(e) ?? 0)
      .toList();
  final x = p(a), y = p(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

class UpdateInfo {
  final String version;
  final String notes;
  const UpdateInfo(this.version, this.notes);
}

/// يسأل GitHub عن آخر إصدار. يرجّع null إذا ماكو أحدث أو صار خطأ.
Future<UpdateInfo?> fetchUpdate() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.getUrl(Uri.parse(_api));
    req.headers.set(HttpHeaders.userAgentHeader, 'ZillVPN');
    req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
    final res = await req.close().timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return null;
    final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
    if (j['draft'] == true || j['prerelease'] == true) return null;
    final tag = (j['tag_name'] as String?) ?? '';
    if (!tag.startsWith('v') || compareVersions(tag, kAppVersion) <= 0) return null;
    return UpdateInfo(tag.substring(1), ((j['body'] as String?) ?? '').trim());
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// يفحص بصمت عند فتح التطبيق، ويطلع نافذة إذا اكو نسخة جديدة ما تجاهلها المستخدم.
Future<void> checkForUpdate(BuildContext context) async {
  final u = await fetchUpdate();
  if (u == null || !context.mounted) return;
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getString(_kSkipped) == u.version || !context.mounted) return;
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Zc.card,
      title: Text('اكو تحديث جديد (${u.version})'),
      content: SingleChildScrollView(
        child: Text(
          u.notes.isEmpty ? 'نسخة أحدث من ظِل VPN جاهزة للتنزيل.' : u.notes,
          style: const TextStyle(height: 1.5),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('بعدين', style: TextStyle(color: Zc.sub)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Zc.accent2),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('نزّل التحديث'),
        ),
      ],
    ),
  );
  if (go == true) {
    await Native.openUrl(kDownloadPage);
  } else {
    await prefs.setString(_kSkipped, u.version);
  }
}
