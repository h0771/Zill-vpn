import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'native.dart';
import 'remote_servers.dart';
import 'singbox.dart';

/// حالة الاتصال.
enum VpnStage { disconnected, connecting, connected, disconnecting }

/// خادم محفوظ: رابط (vless/vmess/trojan/ss/hy2/tuic) أو ملف WireGuard.
class Server {
  final String name;
  final String flag;
  final String config;
  /// خادم ظِل المجاني (يجي من الإنترنت، ما ينعدّل ولا ينحذف).
  final bool builtin;
  const Server(
      {required this.name, required this.flag, required this.config, this.builtin = false});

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
  static const _kSelectedCfg = 'selected_cfg_v1';
  static const _kRemote = 'remote_v1';
  bool loadingServers = false;


  static const _kAutoConnect = 'auto_connect';
  static const _kAutoReconnect = 'auto_reconnect';
  static const _kIraqAll = 'iraq_all';
  static const _kDisclosure = 'disclosure_v1';

  VpnStage stage = VpnStage.disconnected;
  List<Server> servers = [];
  int selected = 0;
  /// وضع «أسرع خادم تلقائياً»: كل الخوادم بمجموعة urltest، والنواة تختار وتبدّل.
  bool groupMode = false;
  String? error;
  DateTime? connectedAt;

  // ---- ping ----
  final Map<int, int?> pings = {};
  bool pinging = false;

  // ---- إعدادات ----
  bool autoConnect = false;
  bool autoReconnect = true;
  /// كل مواقع العراق مباشرة (الافتراضي: بس الحكومة والبنوك).
  bool iraqAll = false;
  /// وافق المستخدم على إفصاح الـVPN والخصوصية.
  bool disclosureAccepted = false;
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
    List<Server> load(String key, {bool builtin = false}) {
      final raw = prefs.getString(key);
      if (raw == null) return [];
      try {
        return (jsonDecode(raw) as List).map((e) {
          final sv = Server.fromJson(Map<String, dynamic>.from(e as Map));
          return Server(name: sv.name, flag: sv.flag, config: sv.config, builtin: builtin);
        }).toList();
      } catch (_) {
        return [];
      }
    }

    servers = [...load(_kRemote, builtin: true), ...load(_kServers)];
    final selCfg = prefs.getString(_kSelectedCfg);
    final hadChoice = selCfg != null;
    final i = selCfg == null ? -1 : servers.indexWhere((x) => x.config == selCfg);
    selected = i >= 0 ? i : (prefs.getInt(_kSelected) ?? 0);
    autoConnect = prefs.getBool(_kAutoConnect) ?? false;
    autoReconnect = prefs.getBool(_kAutoReconnect) ?? true;
    iraqAll = prefs.getBool(_kIraqAll) ?? false;
    disclosureAccepted = prefs.getBool(_kDisclosure) ?? false;
    Native.listen(_onNative);
    final st = await Native.vpnState();
    final since = (st['since'] as num?)?.toInt() ?? 0;
    if (since > 0) connectedAt = DateTime.fromMillisecondsSinceEpoch(since);
    _onNative('${st['state'] ?? 'stopped'}', null);
    notifyListeners();
    unawaited(_startup(hadChoice));
  }

  Future<void> _startup(bool hadChoice) async {
    await refreshServers();
    await pingAll();
    // أول مرة: نختار أسرع خادم تلقائياً
    if (!hadChoice) {
      final best = _fastest();
      if (best != null && best != selected) {
        selected = best;
        await _persist();
        notifyListeners();
      }
    }
    if (autoConnect && disclosureAccepted && hasServer && !isConnected && !isBusy) {
      unawaited(connect());
    }
  }

  /// يحدّث خوادم ظِل المجانية من الإنترنت (ويحتفظ بالقديمة إذا فشل).
  Future<void> refreshServers() async {
    if (loadingServers) return;
    loadingServers = true;
    notifyListeners();
    try {
      final remote = await RemoteServers.fetch();
      if (remote.isNotEmpty) {
        final cur = current?.config;
        final mine = servers.where((x) => !x.builtin).toList();
        servers = [
          ...remote.map((r) => Server(name: r.name, flag: r.flag, config: r.link, builtin: true)),
          ...mine,
        ];
        final i = cur == null ? -1 : servers.indexWhere((x) => x.config == cur);
        selected = i >= 0 ? i : 0;
        pings.clear();
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_kRemote,
            jsonEncode(servers.where((x) => x.builtin).map((x) => x.toJson()).toList()));
        await _persist();
      }
    } catch (_) {
      // بدون إنترنت: نبقى على القائمة المحفوظة
    } finally {
      loadingServers = false;
      notifyListeners();
    }
  }

  int? _fastest() {
    int? best;
    for (final e in pings.entries) {
      final v = e.value;
      if (v != null && (best == null || v < pings[best]!)) best = e.key;
    }
    return best;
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
      case 'verifying':
        stage = VpnStage.connecting;
        break;
      case 'stopping':
        stage = VpnStage.disconnecting;
        break;
      default:
        // كان متصل فعلاً؟ (فشل أول اتصال ما نعيده، حتى ما ينتظر المستخدم دقيقتين ويا خادم ميت)
        final wasUp = connectedAt != null;
        stage = VpnStage.disconnected;
        connectedAt = null;
        _stopStats();
        if (err != null && err.isNotEmpty) error = wasUp ? 'انقطع الاتصال: $err' : err;
        if (wasUp || _retries > 0) _maybeReconnect();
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
    final wasGroup = groupMode;
    groupMode = servers.length > 1;
    if (isConnected && groupMode && !wasGroup) {
      await disconnect();
      await Future.delayed(const Duration(milliseconds: 600));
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

  Future<void> setIraqAll(bool v) async {
    iraqAll = v;
    (await SharedPreferences.getInstance()).setBool(_kIraqAll, v);
    notifyListeners();
    if (isConnected) {
      await disconnect();
      await Future.delayed(const Duration(milliseconds: 600));
      await connect();
    }
  }

  Future<void> acceptDisclosure() async {
    disclosureAccepted = true;
    (await SharedPreferences.getInstance()).setBool(_kDisclosure, true);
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
    await prefs.setString(_kServers,
        jsonEncode(servers.where((s) => !s.builtin).map((s) => s.toJson()).toList()));
    await prefs.setInt(_kSelected, selected);
    final c = current?.config;
    if (c != null) await prefs.setString(_kSelectedCfg, c);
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
    groupMode = false;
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
      final String cfg;
      final String label;
      if (groupMode && servers.length > 1) {
        // الأسرع بالـping أول المجموعة؛ الخوادم الخربانة تنشال
        final order = [selected, ...List.generate(servers.length, (i) => i).where((i) => i != selected)];
        final links = <ProxyLink>[];
        for (final i in order) {
          if (validate(servers[i].config) == null) links.add(ProxyLink.parse(servers[i].config));
        }
        cfg = await ProxyLink.buildGroupConfig(links, iraqAll: iraqAll);
        label = 'تلقائي · ${links.length} خوادم';
      } else {
        cfg = await ProxyLink.parse(s.config).buildConfig(iraqAll: iraqAll);
        label = s.name;
      }
      final ok = await Native.vpnStart(cfg, label);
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
