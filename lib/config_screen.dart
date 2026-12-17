import 'package:flutter/material.dart';

import 'theme.dart';
import 'singbox.dart';
import 'vpn_controller.dart';

/// إضافة أو تعديل خادم: رابط vless/vmess/trojan/ss/hysteria2/tuic أو ملف WireGuard.
class ConfigScreen extends StatefulWidget {
  final VpnController vpn;
  final int? index; // null = خادم جديد
  const ConfigScreen({super.key, required this.vpn, this.index});

  @override
  State<ConfigScreen> createState() => _ConfigScreenState();
}

class _ConfigScreenState extends State<ConfigScreen> {
  late final Server? _old =
      widget.index == null ? null : widget.vpn.servers[widget.index!];
  late final _flag = TextEditingController(text: _old?.flag ?? '🌐');
  late final _name = TextEditingController(text: _old?.name ?? '');
  late final _conf = TextEditingController(text: _old?.config ?? '');
  String? _err;

  Future<void> _save() async {
    final problem = VpnController.validate(_conf.text);
    if (problem != null) {
      setState(() => _err = problem);
      return;
    }
    final s = Server(
      name: _name.text.trim().isNotEmpty
          ? _name.text.trim()
          : (_remark(_conf.text) ?? 'خادمي'),
      flag: _flag.text.trim().isEmpty ? '🌐' : _flag.text.trim(),
      config: _conf.text.trim(),
    );
    final editingCurrent =
        widget.index != null && widget.index == widget.vpn.selected;
    if (editingCurrent && widget.vpn.isConnected) await widget.vpn.disconnect();
    await widget.vpn.saveServer(s, index: widget.index);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    await widget.vpn.deleteServer(widget.index!);
    if (mounted) Navigator.pop(context);
  }

  @override
  void dispose() {
    _flag.dispose();
    _name.dispose();
    _conf.dispose();
    super.dispose();
  }

  InputDecoration _dec(String label, {String? hint, String? error}) =>
      InputDecoration(
        labelText: label,
        hintText: hint,
        hintTextDirection: TextDirection.ltr,
        errorText: error,
        alignLabelWithHint: true,
        filled: true,
        fillColor: Zc.card,
        labelStyle: const TextStyle(color: Zc.sub),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Zc.line)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Zc.accent)),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Zc.bg,
      appBar: AppBar(
        backgroundColor: Zc.bg,
        title: Text(widget.index == null ? 'إضافة خادم' : 'تعديل الخادم'),
        actions: [
          if (widget.index != null)
            IconButton(
              tooltip: 'حذف',
              icon: const Icon(Icons.delete_outline, color: Zc.red),
              onPressed: _delete,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            children: [
              SizedBox(
                width: 84,
                child: TextField(
                  controller: _flag,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 22),
                  decoration: _dec('العلم'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _name,
                  decoration: _dec('اسم الخادم', hint: 'ألمانيا — فرانكفورت'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _conf,
            maxLines: 14,
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            decoration: _dec(
              'رابط الخادم أو ملف WireGuard',
              hint: 'vless://uuid@host:443?security=reality&pbk=...#اسم\n'
                  'hysteria2://pass@host:443?sni=...\n'
                  'trojan:// · vmess:// · ss:// · tuic://\n\n'
                  'أو الصق ملف WireGuard كامل ([Interface] ... [Peer])',
              error: _err,
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 52,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: const LinearGradient(colors: [Zc.accent, Zc.accent2]),
                boxShadow: [
                  BoxShadow(
                      color: Zc.accent.withValues(alpha: .35), blurRadius: 20)
                ],
              ),
              child: TextButton(
                onPressed: _save,
                child: const Text('حفظ',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700)),
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'يدعم VLESS (Reality) و VMess و Trojan و Shadowsocks و Hysteria2 و TUIC و WireGuard. خذ الرابط من لوحة خادمك (3x-ui، Marzban…) أو من مزوّدك.',
            style: TextStyle(color: Zc.sub, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

String? _remark(String conf) {
  try {
    final r = ProxyLink.parse(conf).remark;
    return (r == null || r.trim().isEmpty) ? null : r.trim();
  } catch (_) {
    return null;
  }
}
