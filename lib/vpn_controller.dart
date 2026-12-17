import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wireguard_flutter/wireguard_flutter.dart';

import 'native.dart';

/// خادم WireGuard محفوظ.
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

/// يدير اتصال WireGuard وقائمة الخوادم.
class VpnController extends ChangeNotifier {
  static const _kServers = 'servers_v1';
  static const _kSelected = 'selected_v1';

  final _wg = WireGuardFlutter.instance;
  StreamSubscription<VpnStage>? _sub;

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
      stage == VpnStage.connecting ||
      stage == VpnStage.preparing ||
      stage == VpnStage.authenticating ||
      stage == VpnStage.waitingConnection ||
      stage == VpnStage.reconnect ||
      stage == VpnStage.disconnecting;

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
    try {
      await _wg.initialize(interfaceName: 'zill0');
      _sub = _wg.vpnStageSnapshot.listen(_onStage);
      _onStage(await _wg.stage());
    } catch (e) {
      error = 'تعذّر تهيئة محرك الـVPN: $e';
      notifyListeners();
    }
    unawaited(Native.listen(onDisconnect: disconnect));
    unawaited(pingAll());
    if (autoConnect && hasServer && !isConnected && !isBusy) {
      unawaited(connect());
    }
  }

  void _onStage(VpnStage s) {
    stage = s;
    if (s == VpnStage.connected) {
      connectedAt ??= DateTime.now();
      error = null;
      _retries = 0;
      _startStats();
      unawaited(Native.notifyConnected(current?.name ?? '', connectedAt!));
    } else if (s == VpnStage.disconnected) {
      connectedAt = null;
      _stopStats();
      unawaited(Native.notifyCancel());
      _maybeReconnect();
    } else if (s == VpnStage.denied) {
      _userStopped = true;
      error = 'رفضت إذن الـVPN. اسمح للتطبيق حتى يتصل.';
    } else if (s == VpnStage.noConnection) {
      error = 'ماكو اتصال بالخادم. تأكد من الإعدادات والإنترنت.';
      _stopStats();
      unawaited(Native.notifyCancel());
      _maybeReconnect();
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
      final h = endpointHost(s.config);
      return h == null ? null : await Native.ping(h);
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

  /// يتحقق من صيغة ملف WireGuard ويرجّع رسالة خطأ أو null.
  static String? validate(String conf) {
    final c = conf.trim();
    if (c.isEmpty) return 'الصق إعدادات WireGuard أولاً.';
    if (!c.contains('[Interface]')) return 'ناقص قسم [Interface].';
    if (!c.contains('[Peer]')) return 'ناقص قسم [Peer].';
    if (!RegExp(r'^\s*PrivateKey\s*=', multiLine: true).hasMatch(c)) {
      return 'ناقص PrivateKey.';
    }
    if (endpointHost(c) == null) return 'ناقص Endpoint بقسم [Peer].';
    return null;
  }

  static String? endpointHost(String conf) {
    final m = RegExp(r'^\s*Endpoint\s*=\s*(\S+)', multiLine: true)
        .firstMatch(conf);
    if (m == null) return null;
    final ep = m.group(1)!;
    if (ep.startsWith('[')) {
      final end = ep.indexOf(']');
      return end > 0 ? ep.substring(1, end) : null;
    }
    final colon = ep.lastIndexOf(':');
    return colon > 0 ? ep.substring(0, colon) : ep;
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
      await _wg.startVpn(
        serverAddress: endpointHost(s.config)!,
        wgQuickConfig: s.config,
        providerBundleIdentifier: 'com.zill.zill_vpn.WGExtension',
      );
    } catch (e) {
      error = 'فشل الاتصال: $e';
      stage = VpnStage.disconnected;
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    _userStopped = true;
    try {
      await _wg.stopVpn();
    } catch (e) {
      error = 'فشل قطع الاتصال: $e';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _statsTimer?.cancel();
    super.dispose();
  }
}
