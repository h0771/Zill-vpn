import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// جسر للكود الأصلي (MainActivity.kt) + قياس الـping.
class Native {
  static const _ch = MethodChannel('zill/native');

  /// [rx, tx] بايتات التطبيق الكلية (نفق sing-box يشتغل داخل التطبيق).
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
  static Future<bool> openUrl(String url) async {
    try {
      return await _ch.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openVpnSettings() async {
    try {
      return await _ch.invokeMethod<bool>('vpnSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// يشغّل sing-box بالإعداد المعطى. يطلب إذن الـVPN إذا ما موجود؛ false = رفض.
  static Future<bool> vpnStart(String config, String server) async {
    return await _ch.invokeMethod<bool>('vpnStart', {'config': config, 'server': server}) ?? false;
  }

  static Future<void> vpnStop() async {
    try {
      await _ch.invokeMethod('vpnStop');
    } catch (_) {}
  }

  /// الحالة الحالية: {state, error, since}.
  static Future<Map<String, dynamic>> vpnState() async {
    try {
      final r = await _ch.invokeMethod<Map<dynamic, dynamic>>('vpnState');
      return Map<String, dynamic>.from(r ?? const {});
    } catch (_) {
      return const {};
    }
  }

  /// يستلم تغيّر الحالة من الخدمة: stopped | connecting | connected | stopping.
  static void listen(void Function(String state, String? error) onState) {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'vpnState') {
        final m = Map<String, dynamic>.from(call.arguments as Map);
        onState('${m['state']}', m['error'] as String?);
      }
      return null;
    });
  }

  /// يقيس زمن الاستجابة بالملي ثانية؛ null إذا ما وصل.
  static Future<int?> ping(String host, [int port = 443]) async {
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
      final s = await Socket.connect(host, port,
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
