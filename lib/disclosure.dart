import 'package:flutter/material.dart';

import 'theme.dart';
import 'vpn_controller.dart';

/// إفصاح بارز قبل أول اتصال (مطلوب من Google Play لتطبيقات VpnService).
/// يرجّع true إذا وافق المستخدم.
Future<bool> ensureDisclosure(BuildContext context, VpnController vpn) async {
  if (vpn.disclosureAccepted) return true;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    backgroundColor: Zc.card,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(children: const [
                Icon(Icons.shield_moon_rounded, color: Zc.gold),
                SizedBox(width: 8),
                Text('قبل أول اتصال',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 14),
              _p('🔒 ظِل يستعمل خدمة VPN بأندرويد (VpnService) حتى يسوي اتصال مشفّر بين موبايلك وخادم الـVPN.'),
              _p('🌍 الإنترنت يمر عبر خادم الخدمة. ما نحتفظ بسجل للمواقع اللي تزورها ولا بمحتوى اتصالاتك، وما نبيع أي بيانات.'),
              _p('🇮🇶 مواقع الحكومة والبنوك العراقية تمشي مباشرة بدون VPN حتى تشتغل عادي.'),
              _p('📢 التطبيق بيه إعلانات Google (AdMob). Google ممكن تجمع عنوان IP ومعرّف الإعلانات وبيانات تشخيص، حسب سياساتها، لعرض الإعلانات ومنع الاحتيال.'),
              _p('📄 سياسة الخصوصية الكاملة: github.com/h0771/Zill-vpn/blob/main/docs/privacy.html'),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Zc.accent2,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('موافق، كمّل',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Center(
                    child: Text('مو هسه', style: TextStyle(color: Zc.sub))),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (ok == true) {
    await vpn.acceptDisclosure();
    return true;
  }
  return false;
}

Widget _p(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(t, style: const TextStyle(fontSize: 14, height: 1.5)),
    );
