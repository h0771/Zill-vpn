import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// جسر للكود الأصلي (MainActivity.kt) + قياس الـping.
class Native {
  static const _ch = MethodChannel('zill/native');

  /// [rx, tx] بايتات التطبيق الكلية (نفق WireGuard يشتغل داخل التطبيق).
  static Future<List<int>?> traffic() async {
    try {
      final r = await _ch.invokeMethod<List<dynamic>>('traffic');
      if (r == null || r.length < 2) return null;
      return [(r[0] as num).toInt(), (r[1] as num).toInt()];
    } catch (_) {
      return null;
    }
  }

  /// يفتح إعدادات VPN بالنظام (لتفعيل «VPN دائم» و«حظر الاتصال بدون VPN»).
  static Future<bool> openVpnSettings() async {
    try {
      return await _ch.invokeMethod<bool>('vpnSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// إشعار ثابت «متصل» بيه عداد وزر قطع.
  static Future<void> notifyConnected(String server, DateTime since) async {
    try {
      await _ch.invokeMethod('notifyConnected',
          {'server': server, 'since': since.millisecondsSinceEpoch});
    } catch (_) {}
  }

  static Future<void> notifyCancel() async {
    try {
      await _ch.invokeMethod('notifyCancel');
    } catch (_) {}
  }

  /// يستلم زر «قطع الاتصال» من الإشعار.
  static Future<void> listen({required Future<void> Function() onDisconnect}) async {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'disconnect') await onDisconnect();
      return null;
    });
    try {
      final p = await _ch.invokeMethod<String>('pendingAction');
      if (p == 'disconnect') await onDisconnect();
    } catch (_) {}
  }

  /// يقيس زمن الاستجابة بالملي ثانية؛ null إذا ما وصل.
  static Future<int?> ping(String host) async {
    // 1) ping النظام
    try {
      final r = await Process.run('ping', ['-c', '1', '-W', '2', host])
          .timeout(const Duration(seconds: 3));
      final m = RegExp(r'time[=<]([\d.]+)').firstMatch('${r.stdout}');
      if (m != null) return double.parse(m.group(1)!).round();
    } catch (_) {}
    // 2) بديل: زمن فتح اتصال TCP (حتى الرفض يرجع بعد رحلة كاملة)
    final sw = Stopwatch()..start();
    try {
      final s = await Socket.connect(host, 443,
          timeout: const Duration(seconds: 2));
      s.destroy();
      return sw.elapsedMilliseconds;
    } on SocketException catch (e) {
      final msg = '${e.osError?.message ?? e.message}'.toLowerCase();
      if (msg.contains('refused')) return sw.elapsedMilliseconds;
    } catch (_) {}
    return null;
  }
}
