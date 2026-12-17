# ظِل VPN · Zill VPN

تطبيق VPN لأندرويد بواجهة عربية، مبني بـFlutter.
An Arabic-first Android VPN app built with Flutter.

> **الحالة:** النسخة الحالية تتصل عبر WireGuard. النقل إلى نواة **sing-box** (VLESS Reality، Hysteria2، Trojan، Shadowsocks، WireGuard) قيد العمل.
> **Status:** the current build connects over WireGuard; migration to the **sing-box** core is in progress.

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

## الخصوصية · Privacy
[docs/privacy.html](docs/privacy.html)

## الرخصة · License
GPL-3.0-or-later — راجع [LICENSE](LICENSE).
This project links against [sing-box](https://github.com/SagerNet/sing-box) (GPLv3).
