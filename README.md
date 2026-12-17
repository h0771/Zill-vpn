# ظِل VPN · Zill VPN

تطبيق VPN لأندرويد بواجهة عربية، مبني بـFlutter.
An Arabic-first Android VPN app built with Flutter.

> **النواة:** sing-box v1.14.9 (libbox مصغّر). يدعم VLESS (Reality) و VMess و Trojan و Shadowsocks و Hysteria2 و TUIC و WireGuard.
> **Core:** sing-box v1.14.9 (slim libbox). Supports VLESS/Reality, VMess, Trojan, Shadowsocks, Hysteria2, TUIC and WireGuard.
> **الحالة:** تجريبي. النفق مجرّب على المحاكي؛ الاختبار على خادم حقيقي وشبكات العراق بعده.

## الميزات · Features
- واجهة عربية داكنة بزر اتصال واحد وحلقة متحركة.
- اختيار أسرع خادم تلقائياً (ping) ومؤشر الإشارة.
- إحصائيات سرعة حقيقية (TrafficStats) وعداد مدة الاتصال.
- اتصال تلقائي عند الفتح وإعادة اتصال عند الانقطاع.
- إشعار ثابت بزر «قطع الاتصال».
- ما يحتاج حساب، والإعدادات تبقى على الجهاز.

## البناء · Build
```bash
flutter pub get
dart run flutter_launcher_icons
flutter build apk --release --split-per-abi
```
- التوقيع: شغّل `tools/make_key.ps1` (يسوي `android/key.properties`)، أو بـGitHub Actions ضيف `KEYSTORE_BASE64` و`KEYSTORE_PASSWORD` كـSecrets.
- مكتبة sing-box (`libbox.aar`) تنبني تلقائياً بـworkflow **libbox** وتنزل كـRelease.
- معرّفات AdMob بالمستودع تجريبية من Google؛ بدّلها بمعرّفاتك قبل النشر.

## خوادم ظِل المجانية · Free servers
- التطبيق يسحب `servers.json` (JSON أو رابط اشتراك 3x-ui) ويتحقق من توقيعه `servers.json.sig` (Ed25519) قبل ما يقبله.
- بعد تعديل القائمة: `dart run tools/sign_servers.dart sign <ملف_المفتاح_الخاص>`. المفتاح الخاص **ما ينرفع للمستودع أبداً**.

## التوجيه · Routing
- مواقع الحكومة والبنوك العراقية مباشرة دائماً (`ProxyLink.iraqDirectDomains`).
- خيار بالإعدادات: كل مواقع العراق مباشرة (`.iq` + geoip-iq من Loyalsoldier).

## الخصوصية · Privacy
[docs/privacy.html](docs/privacy.html)

## الرخصة · License
GPL-3.0-or-later — راجع [LICENSE](LICENSE).
This project links against [sing-box](https://github.com/SagerNet/sing-box) (GPLv3).
