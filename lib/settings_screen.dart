import 'package:flutter/material.dart';

import 'native.dart';
import 'theme.dart';
import 'vpn_controller.dart';

class SettingsScreen extends StatelessWidget {
  final VpnController vpn;
  const SettingsScreen({super.key, required this.vpn});

  String _fmtBytes(int b) {
    if (b < 1024) return '$b B';
    if (b < 1 << 20) return '${(b / 1024).toStringAsFixed(1)} KB';
    if (b < 1 << 30) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
    return '${(b / (1 << 30)).toStringAsFixed(2)} GB';
  }

  Widget _card(List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: Zc.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Zc.line),
        ),
        child: Column(children: children),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Zc.bg,
      appBar: AppBar(backgroundColor: Zc.bg, title: const Text('الإعدادات')),
      body: ListenableBuilder(
        listenable: vpn,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(18),
          children: [
            _card([
              SwitchListTile(
                activeThumbColor: Zc.accent,
                secondary: const Icon(Icons.flash_on_rounded, color: Zc.gold),
                title: const Text('اتصال تلقائي عند فتح التطبيق'),
                value: vpn.autoConnect,
                onChanged: vpn.setAutoConnect,
              ),
              const Divider(height: 1, color: Zc.line),
              SwitchListTile(
                activeThumbColor: Zc.accent,
                secondary: const Icon(Icons.autorenew_rounded, color: Zc.gold),
                title: const Text('إعادة الاتصال إذا انقطع'),
                subtitle: const Text('يحاول 3 مرات تلقائياً',
                    style: TextStyle(color: Zc.sub, fontSize: 12)),
                value: vpn.autoReconnect,
                onChanged: vpn.setAutoReconnect,
              ),
              const Divider(height: 1, color: Zc.line),
              SwitchListTile(
                activeThumbColor: Zc.accent,
                secondary: const Icon(Icons.flag_rounded, color: Zc.gold),
                title: const Text('كل مواقع العراق بدون VPN'),
                subtitle: const Text(
                    'الحكومة والبنوك ودفع كي وزين كاش دائماً مباشرة. شغّل هذا حتى كل المواقع العراقية تمشي مباشرة (أسرع، بس شركة الإنترنت تشوفها).',
                    style: TextStyle(color: Zc.sub, fontSize: 12)),
                value: vpn.iraqAll,
                onChanged: vpn.setIraqAll,
              ),
            ]),
            _card([
              ListTile(
                leading: const Icon(Icons.shield_rounded, color: Zc.green),
                title: const Text('VPN دائم + حظر بدون VPN'),
                subtitle: const Text(
                  'من إعدادات النظام: اختار «ظِل VPN» وفعّل «VPN دائم التشغيل» و«حظر الاتصالات بدون VPN». هيچ يشتغل من تشغيل الموبايل وما يتسرب شي إذا انقطع.',
                  style: TextStyle(color: Zc.sub, fontSize: 12),
                ),
                trailing: const Icon(Icons.chevron_left_rounded, color: Zc.sub),
                onTap: () async {
                  final ok = await Native.openVpnSettings();
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('ما گدرت أفتح إعدادات الـVPN')));
                  }
                },
              ),
            ]),
            _card([
              ListTile(
                leading: const Icon(Icons.download_rounded, color: Zc.accent),
                title: const Text('تحميل هذي الجلسة'),
                trailing: Text(_fmtBytes(vpn.sessionDown),
                    textDirection: TextDirection.ltr),
              ),
              const Divider(height: 1, color: Zc.line),
              ListTile(
                leading: const Icon(Icons.upload_rounded, color: Zc.accent),
                title: const Text('رفع هذي الجلسة'),
                trailing: Text(_fmtBytes(vpn.sessionUp),
                    textDirection: TextDirection.ltr),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
