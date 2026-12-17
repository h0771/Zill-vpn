#!/usr/bin/env bash
# تنصيب خادم ظِل VPN على Ubuntu 22.04/24.04 (مجرّب على Hetzner).
# ينصّب sing-box ويشغّل بروتوكولين على المنفذ 443:
#   - VLESS + Reality (TCP)   ← الأساسي
#   - Hysteria2 + obfs (UDP)  ← البديل إذا TCP ضعيف
# الاستعمال (كـroot):
#   curl -fsSL https://raw.githubusercontent.com/h0771/Zill-vpn/main/tools/server/install.sh | bash
# إعادة التشغيل ما تغيّر المفاتيح. لمفاتيح جديدة: bash install.sh --reset
# متغيرات اختيارية: REALITY_SNI (افتراضي www.microsoft.com)، NAME (افتراضي ألمانيا)، FLAG (🇩🇪)
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "شغّله كـroot (sudo -i)"; exit 1; }

REALITY_SNI="${REALITY_SNI:-www.microsoft.com}"
NAME="${NAME:-ألمانيا}"
FLAG="${FLAG:-🇩🇪}"
DIR=/etc/sing-box
ENV="$DIR/zill.env"

echo "==> تحديث النظام والأدوات"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq curl openssl ufw python3 ca-certificates >/dev/null

if ! command -v sing-box >/dev/null; then
  echo "==> تنصيب sing-box (المستودع الرسمي)"
  curl -fsSL https://sing-box.app/install.sh | sh
fi
sing-box version | head -1

mkdir -p "$DIR"
if [ "${1:-}" = "--reset" ] || [ ! -f "$ENV" ]; then
  echo "==> توليد مفاتيح جديدة"
  KP="$(sing-box generate reality-keypair)"
  cat > "$ENV" <<EOF
UUID=$(sing-box generate uuid)
PRIV=$(echo "$KP" | awk '/PrivateKey/{print $2}')
PUB=$(echo "$KP" | awk '/PublicKey/{print $2}')
SID=$(sing-box generate rand 8 --hex)
HY_PASS=$(sing-box generate rand 16 --hex)
OBFS_PASS=$(sing-box generate rand 16 --hex)
EOF
  chmod 600 "$ENV"
  # شهادة ذاتية لـHysteria2 (الحماية من obfs + كلمة السر)
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 3650 \
    -keyout "$DIR/hy2.key" -out "$DIR/hy2.crt" -subj "/CN=$REALITY_SNI" 2>/dev/null
  chmod 600 "$DIR/hy2.key"
fi
# shellcheck disable=SC1090
. "$ENV"

echo "==> كتابة الإعداد"
cat > "$DIR/config.json" <<EOF
{
  "log": { "level": "warn" },
  "inbounds": [
    {
      "type": "vless", "tag": "vless-in",
      "listen": "::", "listen_port": 443,
      "users": [ { "uuid": "$UUID", "flow": "xtls-rprx-vision" } ],
      "tls": {
        "enabled": true,
        "server_name": "$REALITY_SNI",
        "reality": {
          "enabled": true,
          "handshake": { "server": "$REALITY_SNI", "server_port": 443 },
          "private_key": "$PRIV",
          "short_id": [ "$SID" ]
        }
      }
    },
    {
      "type": "hysteria2", "tag": "hy2-in",
      "listen": "::", "listen_port": 443,
      "obfs": { "type": "salamander", "password": "$OBFS_PASS" },
      "users": [ { "password": "$HY_PASS" } ],
      "tls": {
        "enabled": true, "alpn": [ "h3" ],
        "certificate_path": "$DIR/hy2.crt",
        "key_path": "$DIR/hy2.key"
      }
    }
  ],
  "outbounds": [ { "type": "direct", "tag": "direct" } ],
  "route": {
    "rules": [
      { "ip_is_private": true, "action": "reject" }
    ]
  }
}
EOF
sing-box check -c "$DIR/config.json"

echo "==> تسريع الشبكة (BBR) ومخازن UDP"
cat > /etc/sysctl.d/99-zill.conf <<EOF
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
net.core.rmem_max=16777216
net.core.wmem_max=16777216
EOF
sysctl --system >/dev/null

echo "==> الجدار الناري"
ufw allow 22/tcp >/dev/null
ufw allow 443/tcp >/dev/null
ufw allow 443/udp >/dev/null
ufw --force enable >/dev/null

systemctl enable --now sing-box >/dev/null 2>&1
systemctl restart sing-box
sleep 1
systemctl is-active --quiet sing-box || { journalctl -u sing-box -n 30 --no-pager; exit 1; }

IP="$(curl -4 -fsS https://api.ipify.org)"
enc() { python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1]))' "$1"; }
VLESS="vless://$UUID@$IP:443?encryption=none&flow=xtls-rprx-vision&security=reality&sni=$REALITY_SNI&fp=chrome&pbk=$PUB&sid=$SID&type=tcp#$(enc "$FLAG $NAME")"
HY2="hysteria2://$HY_PASS@$IP:443?sni=$REALITY_SNI&obfs=salamander&obfs-password=$OBFS_PASS&insecure=1#$(enc "$FLAG $NAME UDP")"

echo
echo "✅ الخادم شغّال على $IP"
echo
echo "----- ضيفهن لـservers.json (بعدها وقّع القائمة) -----"
cat <<EOF
  {"name": "$NAME", "flag": "$FLAG", "link": "$VLESS"},
  {"name": "$NAME (UDP)", "flag": "$FLAG", "link": "$HY2"}
EOF
