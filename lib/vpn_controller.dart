import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'native.dart';
import 'singbox.dart';

/// حالة الاتصال.
enum VpnStage { disconnected, connecting, connected, disconnecting }

/// خادم محفوظ: رابط (vless/vmess/trojan/ss/hy2/tuic) أو ملف WireGuard.
class Server {
  final String name;
  final String flag;
  final String config;
  const Server({required this.name, required this.flag, required this.config});

  Map<String, dynamic> toJson() => {'n': name, 'f': flag, 'c': config};
  factory Server.fromJson(Map<String, dynamic> j) => Server(
        name: j['n'] as String? ?? 'خادم',
        flag: j['f'] as String? ?? '🌐',
        config: j['c'] as String? ?? '',
      );
}

/// يدير اتصال sing-box وقائمة الخوادم.
class VpnController extends ChangeNotifier {
  static const _kServers = 'servers_v1';
  static const _kSelected = 'selected_v1';


  static const _kAutoConnect = 'auto_connect';
  static const _kAutoReconnect = 'auto_reconnect';

  VpnStage stage = VpnStage.disconnected;
  List<Server> servers = [];
  int selected = 0;
  String? error;
  DateTime? connectedAt;

  // ---- ping ----
  final Map<int, int?> pings = {};
  bool pinging = false;

  // ---- إعدادات ----
  bool autoConnect = false;
  bool autoReconnect = true;
  bool _userStopped = false;
  int _retries = 0;

  // ---- إحصائيات حقيقية ----
  double downMbps = 0, upMbps = 0;
  int sessionDown = 0, sessionUp = 0; // بايت منذ الاتصال
  List<int>? _last, _base;
  Timer? _statsTimer;

  Server? get current =>
      servers.isEmpty ? null : servers[selected.clamp(0, servers.length - 1)];
  bool get hasServer => current != null;
  bool get isConnected => stage == VpnStage.connected;
  bool get isBusy =>
      stage == VpnStage.connecting || stage == VpnStage.disconnecting;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kServers);
    if (raw != null) {
      try {
        servers = (jsonDecode(raw) as List)
            .map((e) => Server.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      } catch (_) {
        servers = [];
      }
    }
    selected = prefs.getInt(_kSelected) ?? 0;
    autoConnect = prefs.getBool(_kAutoConnect) ?? false;
    autoReconnect = prefs.getBool(_kAutoReconnect) ?? true;
    Native.listen(_onNative);
    final st = await Native.vpnState();
    final since = (st['since'] as num?)?.toInt() ?? 0;
    if (since > 0) connectedAt = DateTime.fromMillisecondsSinceEpoch(since);
    _onNative('${st['state'] ?? 'stopped'}', null);
    unawaited(pingAll());
    if (autoConnect && hasServer && !isConnected && !isBusy) {
      unawaited(connect());
    }
  }

  void _onNative(String state, String? err) {
    switch (state) {
      case 'connected':
        stage = VpnStage.connected;
        connectedAt ??= DateTime.now();
        error = null;
        _retries = 0;
        _startStats();
        break;
      case 'connecting':
        stage = VpnStage.connecting;
        break;
      case 'stopping':
        stage = VpnStage.disconnecting;
        break;
      default:
        final was = stage;
        stage = VpnStage.disconnected;
        connectedAt = null;
        _stopStats();
        if (err != null && err.isNotEmpty) error = 'انقطع الاتصال: $err';
        if (was != VpnStage.disconnected) _maybeReconnect();
    }
    notifyListeners();
  }

  /// إعادة اتصال تلقائية إذا انقطع بدون ما المستخدم يطفيه (3 محاولات).
  void _maybeReconnect() {
    if (!autoReconnect || _userStopped || !hasServer || _retries >= 3) return;
    _retries++;
    Future.delayed(Duration(seconds: 2 * _retries), () {
      if (!_userStopped && !isConnected && !isBusy) connect();
    });
  }

  // ---------------- الإحصائيات ----------------
  void _startStats() {
    _statsTimer?.cancel();
    _last = null;
    _base = null;
    _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      final t = await Native.traffic();
      if (t == null) return;
      _base ??= t;
      if (_last != null) {
        downMbps = ((t[0] - _last![0]).clamp(0, 1 << 40)) * 8 / 1e6;
        upMbps = ((t[1] - _last![1]).clamp(0, 1 << 40)) * 8 / 1e6;
      }
      sessionDown = t[0] - _base![0];
      sessionUp = t[1] - _base![1];
      _last = t;
      notifyListeners();
    });
  }

  void _stopStats() {
    _statsTimer?.cancel();
    _statsTimer = null;
    downMbps = upMbps = 0;
    sessionDown = sessionUp = 0;
  }

  // ---------------- ping وأسرع خادم ----------------
  Future<void> pingAll() async {
    if (pinging || servers.isEmpty) return;
    pinging = true;
    notifyListeners();
    final list = servers;
    final results = await Future.wait(list.map((s) async {
      try {
        final l = ProxyLink.parse(s.config);
        return await Native.ping(l.host, l.port);
      } catch (_) {
        return null;
      }
    }));
    pings.clear();
    for (var i = 0; i < results.length; i++) {
      pings[i] = results[i];
    }
    pinging = false;
    notifyListeners();
  }

  /// يقيس كل الخوادم ويتصل بأسرعها.
  Future<void> connectFastest() async {
    if (servers.isEmpty) {
      error = 'ضيف خادم أولاً.';
      notifyListeners();
      return;
    }
    await pingAll();
    int? best;
    for (final e in pings.entries) {
      final v = e.value;
      if (v != null && (best == null || v < pings[best]!)) best = e.key;
    }
    if (best == null) {
      error = 'ما گدرت أقيس الخوادم. أتصل بالمختار حالياً.';
      notifyListeners();
      best = selected;
    }
    if (best != selected) {
      final wasOn = isConnected;
      selected = best;
      await _persist();
      notifyListeners();
      if (wasOn) await disconnect();
    }
    if (!isConnected) await connect();
  }

  static int bars(int? ms) {
    if (ms == null) return 0;
    if (ms < 50) return 4;
    if (ms < 90) return 3;
    if (ms < 150) return 2;
    return 1;
  }

  // ---------------- الإعدادات ----------------
  Future<void> setAutoConnect(bool v) async {
    autoConnect = v;
    (await SharedPreferences.getInstance()).setBool(_kAutoConnect, v);
    notifyListeners();
  }

  Future<void> setAutoReconnect(bool v) async {
    autoReconnect = v;
    (await SharedPreferences.getInstance()).setBool(_kAutoReconnect, v);
    notifyListeners();
  }

  /// يتحقق من الرابط/الملف ويرجّع رسالة خطأ أو null.
  static String? validate(String conf) => ProxyLink.validate(conf);

  /// نوع البروتوكول للعرض (VLESS، Trojan…).
  static String protocolOf(String conf) {
    try {
      return ProxyLink.parse(conf).protocol;
    } catch (_) {
      return '؟';
    }
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _kServers, jsonEncode(servers.map((s) => s.toJson()).toList()));
    await prefs.setInt(_kSelected, selected);
  }

  /// يضيف خادم جديد (index = null) أو يعدّل خادم موجود.
  Future<void> saveServer(Server s, {int? index}) async {
    if (index == null) {
      servers = [...servers, s];
      selected = servers.length - 1;
    } else {
      servers = [...servers]..[index] = s;
    }
    error = null;
    pings.clear();
    await _persist();
    notifyListeners();
    unawaited(pingAll());
  }

  Future<void> deleteServer(int index) async {
    if (index == selected && isConnected) await disconnect();
    servers = [...servers]..removeAt(index);
    pings.clear();
    if (selected >= servers.length) selected = servers.isEmpty ? 0 : servers.length - 1;
    await _persist();
    notifyListeners();
  }

  /// يختار خادم؛ إذا متصل يعيد الاتصال عليه.
  Future<void> select(int index) async {
    if (index == selected) return;
    final wasOn = isConnected;
    selected = index;
    await _persist();
    notifyListeners();
    if (wasOn) {
      await disconnect();
      await connect();
    }
  }

  Future<void> toggle() async {
    if (isBusy) return;
    if (isConnected) {
      await disconnect();
    } else {
      await connect();
    }
  }

  Future<void> connect() async {
    final s = current;
    if (s == null) {
      error = 'ضيف خادم أولاً.';
      notifyListeners();
      return;
    }
    final problem = validate(s.config);
    if (problem != null) {
      error = problem;
      notifyListeners();
      return;
    }
    error = null;
    _userStopped = false;
    stage = VpnStage.connecting;
    notifyListeners();
    try {
      final cfg = await ProxyLink.parse(s.config).buildConfig();
      final ok = await Native.vpnStart(cfg, s.name);
      if (!ok) {
        _userStopped = true;
        error = 'رفضت إذن الـVPN. اسمح للتطبيق حتى يتصل.';
        stage = VpnStage.disconnected;
        notifyListeners();
      }
    } on FormatException catch (e) {
      error = e.message;
      stage = VpnStage.disconnected;
      notifyListeners();
    } catch (e) {
      error = 'فشل الاتصال: $e';
      stage = VpnStage.disconnected;
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    _userStopped = true;
    stage = VpnStage.disconnecting;
    notifyListeners();
    await Native.vpnStop();
  }

  @override
  void dispose() {
    _statsTimer?.cancel();
    super.dispose();
  }
}
