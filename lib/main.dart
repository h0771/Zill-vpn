import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ads.dart';
import 'config_screen.dart';
import 'disclosure.dart';
import 'update_check.dart';
import 'ring.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'vpn_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(MobileAds.instance.initialize());
  final vpn = VpnController();
  await vpn.init();
  runApp(ZillApp(vpn: vpn));
}

class ZillApp extends StatelessWidget {
  final VpnController vpn;
  const ZillApp({super.key, required this.vpn});

  @override
  Widget build(BuildContext context) {
    final base = ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      scaffoldBackgroundColor: Zc.bg,
      colorScheme: const ColorScheme.dark(
        primary: Zc.accent,
        secondary: Zc.gold,
        surface: Zc.bg2,
      ),
    );
    return MaterialApp(
      title: 'ظِل VPN',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: base.copyWith(
        textTheme: GoogleFonts.ibmPlexSansArabicTextTheme(base.textTheme)
            .apply(bodyColor: Zc.txt, displayColor: Zc.txt),
      ),
      home: HomeScreen(vpn: vpn),
    );
  }
}

class HomeScreen extends StatefulWidget {
  final VpnController vpn;
  const HomeScreen({super.key, required this.vpn});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Timer? _ticker;

  VpnController get vpn => widget.vpn;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (vpn.isConnected && mounted) setState(() {});
    });
    // فحص التحديث بعد ما تفتح الواجهة بشوية
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) checkForUpdate(context);
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String _elapsed() {
    final t = vpn.connectedAt;
    if (t == null || !vpn.isConnected) return '00:00:00';
    final d = DateTime.now().difference(t);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  void _openEditor([int? index]) => Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => ConfigScreen(vpn: vpn, index: index)),
      );

  Future<void> _onPower() async {
    if (!vpn.hasServer) {
      _openEditor();
      return;
    }
    if (!vpn.isConnected && !vpn.isBusy && !await ensureDisclosure(context, vpn)) return;
    vpn.toggle();
  }

  void _openSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Zc.bg2,
      barrierColor: const Color(0x99050812),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: Zc.line),
      ),
      builder: (ctx) => ServerSheet(
        vpn: vpn,
        onAdd: () {
          Navigator.pop(ctx);
          _openEditor();
        },
        onEdit: (i) {
          Navigator.pop(ctx);
          _openEditor(i);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LuxeBackground(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: vpn,
            builder: (context, _) {
              final on = vpn.isConnected;
              final busy = vpn.isBusy && !on;
              final mode =
                  on ? RingMode.on : (busy ? RingMode.connecting : RingMode.off);
              final s = vpn.current;
              final String stateTxt;
              final String stateSub;
              if (on) {
                stateTxt = 'متصل';
                stateSub = 'بياناتك محمية';
              } else if (busy) {
                stateTxt = vpn.stage == VpnStage.disconnecting
                    ? 'جارٍ القطع…'
                    : 'جارٍ الاتصال…';
                stateSub = s?.name ?? '';
              } else {
                stateTxt = 'غير متصل';
                stateSub = s == null ? 'ضيف خادم' : 'اضغط للاتصال';
              }

              return Column(
                children: [
                  _TopBar(
                    onMenu: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => SettingsScreen(vpn: vpn)),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        PowerRing(
                          mode: mode,
                          child: _PowerButton(
                            connected: on,
                            title: stateTxt,
                            subtitle: stateSub,
                            onTap: _onPower,
                          ),
                        ),
                        AnimatedOpacity(
                          opacity: on ? 1 : .25,
                          duration: const Duration(milliseconds: 300),
                          child: Text(
                            _elapsed(),
                            textDirection: TextDirection.ltr,
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _Stat(
                                value: vpn.downMbps.toStringAsFixed(1),
                                label: '↓ تحميل م.ب/ث'),
                            const SizedBox(width: 26),
                            _Stat(
                                value: vpn.upMbps.toStringAsFixed(1),
                                label: '↑ رفع م.ب/ث'),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (!on && !busy && vpn.servers.length > 1)
                          TextButton.icon(
                            onPressed: vpn.connectFastest,
                            icon: const Icon(Icons.bolt_rounded,
                                color: Zc.gold),
                            label: const Text('اتصل بأسرع خادم',
                                style: TextStyle(color: Zc.gold)),
                          ),
                        if (vpn.error != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
                            child: Text(vpn.error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Zc.red, fontSize: 13)),
                          ),
                      ],
                    ),
                  ),
                  _ServerCard(
                      server: s,
                      ping: vpn.pings[vpn.selected],
                      onTap: _openSheet),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 14, 20, 10),
                    child: Text(
                      'بياناتك مشفّرة بالكامل عبر نواة sing-box',
                      style: TextStyle(color: Zc.sub, fontSize: 11),
                    ),
                  ),
                  const BannerAdBox(),
                  const SizedBox(height: 6),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final VoidCallback onMenu;
  const _TopBar({required this.onMenu});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Zc.accent, Zc.accent2],
              ),
              border: Border.all(color: Zc.gold.withValues(alpha: .35)),
              boxShadow: [
                BoxShadow(
                    color: Zc.accent.withValues(alpha: .4),
                    blurRadius: 24,
                    offset: const Offset(0, 8)),
              ],
            ),
            child: const Icon(Icons.shield_moon_rounded,
                color: Colors.white, size: 22),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: 'ظِل '),
                    TextSpan(text: 'VPN', style: TextStyle(color: Zc.gold)),
                  ]),
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                ),
                Text('تمشي بالظل · خصوصية تامة',
                    style: TextStyle(fontSize: 11, color: Zc.sub)),
              ],
            ),
          ),
          InkWell(
            onTap: onMenu,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: Zc.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Zc.line),
              ),
              child: const Icon(Icons.menu_rounded, color: Zc.sub, size: 20),
            ),
          ),
        ],
      ),
    );
  }
}

class _PowerButton extends StatefulWidget {
  final bool connected;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _PowerButton({
    required this.connected,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  State<_PowerButton> createState() => _PowerButtonState();
}

class _PowerButtonState extends State<_PowerButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.connected ? Zc.green : Zc.red;
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? .97 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          width: 150,
          height: 150,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              begin: Alignment(-0.35, -1),
              end: Alignment(0.35, 1),
              colors: [Color(0xFF1A1820), Color(0xFF0C0B10)],
            ),
            border: Border.all(color: Zc.line),
            boxShadow: widget.connected
                ? [
                    BoxShadow(
                        color: Zc.accent.withValues(alpha: .35),
                        blurRadius: 40)
                  ]
                : const [],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.power_settings_new_rounded,
                  size: 46,
                  color: c,
                  shadows: [
                    Shadow(color: c.withValues(alpha: .7), blurRadius: 12)
                  ]),
              const SizedBox(height: 4),
              Text(widget.title,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: widget.connected ? Zc.green : Zc.txt)),
              Text(widget.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Zc.sub)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;
  const _Stat({required this.value, required this.label});

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text(value,
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          Text(label, style: const TextStyle(fontSize: 11, color: Zc.sub)),
        ],
      );
}

class _FlagBox extends StatelessWidget {
  final String flag;
  const _FlagBox(this.flag);

  @override
  Widget build(BuildContext context) => Container(
        width: 42,
        height: 42,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF0E1730),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Zc.line),
        ),
        child: Text(flag, style: const TextStyle(fontSize: 22)),
      );
}

class _ServerCard extends StatelessWidget {
  final Server? server;
  final int? ping;
  final VoidCallback onTap;
  const _ServerCard(
      {required this.server, required this.ping, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Material(
        color: Zc.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Zc.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                _FlagBox(server?.flag ?? '🌐'),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(server?.name ?? 'ماكو خادم',
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: server == null ? Zc.sub : Zc.green,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            server == null
                                ? 'اضغط حتى تضيف خادم'
                                : ping == null
                                    ? '${VpnController.protocolOf(server!.config)} · جاهز'
                                    : '${ping! < 90 ? 'سريع' : 'متوسط'} · ${ping}ms',
                            style:
                                const TextStyle(fontSize: 12, color: Zc.sub),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_left_rounded, color: Zc.sub),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// أعمدة قوة الإشارة (4 أعمدة).
class _Bars extends StatelessWidget {
  final int level;
  const _Bars(this.level);

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 16,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          textDirection: TextDirection.ltr,
          children: [
            for (var k = 1; k <= 4; k++)
              Container(
                width: 3,
                height: k * 4.0,
                margin: const EdgeInsets.only(left: 2),
                decoration: BoxDecoration(
                  color: Zc.green.withValues(alpha: k <= level ? 1 : .25),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
          ],
        ),
      );
}

/// ورقة «اختر الخادم» السفلية.
class ServerSheet extends StatelessWidget {
  final VpnController vpn;
  final VoidCallback onAdd;
  final ValueChanged<int> onEdit;
  const ServerSheet(
      {super.key, required this.vpn, required this.onAdd, required this.onEdit});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListenableBuilder(
        listenable: vpn,
        builder: (context, _) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  margin: const EdgeInsets.only(top: 6, bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF39456B),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text('اختر الخادم',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w600)),
                    ),
                    if (vpn.pinging || vpn.loadingServers)
                      const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                    else
                      IconButton(
                        tooltip: 'إعادة القياس',
                        icon: const Icon(Icons.refresh_rounded,
                            color: Zc.sub, size: 20),
                        onPressed: () async {
                          await vpn.refreshServers();
                          await vpn.pingAll();
                        },
                      ),
                  ],
                ),
              ),
              if (vpn.servers.length > 1)
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () async {
                    if (!await ensureDisclosure(context, vpn)) return;
                    if (context.mounted) Navigator.pop(context);
                    vpn.connectFastest();
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 13),
                    child: Row(
                      children: [
                        SizedBox(
                            width: 42,
                            height: 42,
                            child: Icon(Icons.bolt_rounded, color: Zc.gold)),
                        SizedBox(width: 13),
                        Text('أسرع خادم تلقائياً',
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Zc.gold)),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (var i = 0; i < vpn.servers.length; i++)
                      _ServerRow(
                        server: vpn.servers[i],
                        ping: vpn.pings[i],
                        selected: i == vpn.selected,
                        onTap: () async {
                          await vpn.select(i);
                          await Future.delayed(
                              const Duration(milliseconds: 180));
                          if (context.mounted) Navigator.pop(context);
                        },
                        onEdit: vpn.servers[i].builtin ? null : () => onEdit(i),
                      ),
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: onAdd,
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 10, vertical: 13),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 42,
                              height: 42,
                              child: Icon(Icons.add_rounded, color: Zc.gold),
                            ),
                            SizedBox(width: 13),
                            Text('إضافة خادم',
                                style: TextStyle(
                                    fontSize: 14, color: Zc.gold)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServerRow extends StatelessWidget {
  final Server server;
  final int? ping;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  const _ServerRow({
    required this.server,
    required this.ping,
    required this.selected,
    required this.onTap,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: selected
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0x4D5C8CFF)),
              gradient: LinearGradient(
                begin: rtl ? Alignment.centerRight : Alignment.centerLeft,
                end: rtl ? Alignment.centerLeft : Alignment.centerRight,
                colors: const [Color(0x295C8CFF), Color(0x005C8CFF)],
              ),
            )
          : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
          child: Row(
            children: [
              _FlagBox(server.flag),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(server.name,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600)),
                    Text(
                      ping == null
                          ? VpnController.protocolOf(server.config)
                          : '${ping}ms · ${VpnController.protocolOf(server.config)}',
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontSize: 11, color: Zc.sub),
                    ),
                  ],
                ),
              ),
              _Bars(VpnController.bars(ping)),
              if (onEdit != null)
                IconButton(
                  tooltip: 'تعديل',
                  icon: const Icon(Icons.edit_outlined, size: 18, color: Zc.sub),
                  onPressed: onEdit,
                )
              else
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14),
                  child: Icon(Icons.verified_rounded, size: 18, color: Zc.gold),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
