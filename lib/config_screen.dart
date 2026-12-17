import 'package:flutter/material.dart';

import 'theme.dart';
import 'vpn_controller.dart';

/// إضافة أو تعديل خادم WireGuard (ملف .conf من مزوّد الخادم).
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
      name: _name.text.trim().isEmpty ? 'خادمي' : _name.text.trim(),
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
              'إعدادات WireGuard (.conf)',
              hint: '[Interface]\nPrivateKey = ...\nAddress = 10.0.0.2/32\n'
                  'DNS = 1.1.1.1\n\n[Peer]\nPublicKey = ...\n'
                  'AllowedIPs = 0.0.0.0/0\nEndpoint = 1.2.3.4:51820',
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
            'تگدر تاخذ ملف الإعدادات من خادم WireGuard مالتك أو من أي مزوّد يدعم WireGuard.',
            style: TextStyle(color: Zc.sub, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
