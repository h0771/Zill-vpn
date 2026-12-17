# ============================================================
#  ظِل VPN — إنشاء مفتاح توقيع الإصدار (مرة وحدة بس)
#  شغّله بنفس مجلد build_zill.ps1:   .\make_key.ps1
#  ⚠️ احتفظ بنسخة من zill-release.jks وكلمة السر بمكان آمن.
#     إذا ضيّعتهم، ما تگدر تحدّث التطبيق بـGoogle Play أبداً.
# ============================================================
$ErrorActionPreference = "Stop"
$Root  = Split-Path $PSScriptRoot -Parent
$ks    = Join-Path $env:USERPROFILE "zill-release.jks"   # خارج المستودع
$props = Join-Path $Root "android\key.properties"

if (Test-Path $ks) { throw "المفتاح موجود أصلاً: $ks — لا تسوي واحد جديد ولا تمسحه." }
if (-not (Get-Command keytool -ErrorAction SilentlyContinue)) { throw "ما لگيت keytool (يجي ويا Java)." }

$p1 = Read-Host "اكتب كلمة سر للمفتاح (6 أحرف أو أكثر)" -AsSecureString
$p2 = Read-Host "أعد كتابتها" -AsSecureString
function Plain($s){ [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)) }
$pw = Plain $p1
if ($pw -ne (Plain $p2)) { throw "كلمتين السر مو متطابقات." }
if ($pw.Length -lt 6) { throw "كلمة السر لازم 6 أحرف أو أكثر." }

keytool -genkeypair -v -keystore $ks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 `
  -alias zill -storepass $pw -keypass $pw -dname "CN=Zill VPN, O=Zill"
if ($LASTEXITCODE -ne 0) { throw "فشل إنشاء المفتاح." }

$storeFile = $ks -replace '\\', '/'
[IO.File]::WriteAllText($props, "storePassword=$pw`nkeyPassword=$pw`nkeyAlias=zill`nstoreFile=$storeFile`n")

Write-Host "`n[تم] المفتاح: $ks" -ForegroundColor Green
Write-Host "[تم] الإعدادات: $props" -ForegroundColor Green
Write-Host "هسه: flutter build apk --release والـAPK يطلع موقّع بمفتاحك." -ForegroundColor Cyan
Write-Host "لا ترفع key.properties ولا الـjks لأي مكان عام." -ForegroundColor Yellow

# رفع المفتاح لـGitHub Secrets حتى الـCI يوقّع الإصدارات (مشفّر عند GitHub، ما يبين لأحد)
if (Get-Command gh -ErrorAction SilentlyContinue) {
  $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($ks))
  $b64 | gh secret set KEYSTORE_BASE64 -R h0771/Zill-vpn
  $pw  | gh secret set KEYSTORE_PASSWORD -R h0771/Zill-vpn
  if ($LASTEXITCODE -eq 0) { Write-Host "[تم] انرفع لـGitHub Secrets" -ForegroundColor Green }
}
Write-Host "`n⚠️ هسه انسخ $ks لفلاشة أو Google Drive، واحفظ كلمة السر. إذا ضاعوا ما تگدر تحدّث التطبيق." -ForegroundColor Yellow
