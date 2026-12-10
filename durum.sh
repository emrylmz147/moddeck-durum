#!/bin/bash
# ModDeck uzaktan durum: ayarı değiştirir, sıra numarasını artırır, imzalar ve GitHub'a gönderir.
#   ./durum.sh goster                       Şu anki ayarı gösterir.
#   ./durum.sh kapat "Türkçe mesaj" ["English message"]   Bütün uygulamaları kapatır.
#   ./durum.sh ac                           Yeniden açar.
#   ./durum.sh en-dusuk ios 261210.0648     Bir platformun en düşük yapısını ayarlar (0 = sınır yok).
#   ./durum.sh engelle <kick nick>          Yalnızca bu Kick hesabı için kapatır (numarayı Kick'ten bulur).
#   ./durum.sh engeli-kaldir <kick nick>    Hesabın engelini kaldırır.
# Değişiklik uygulamalara birkaç dakika içinde ulaşır (GitHub'ın önbelleği).
cd "$(dirname "$0")" || exit 1
if [ -z "$DEVELOPER_DIR" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

case "$1" in
  goster)
    cat ayar.json; exit 0 ;;
  kapat|ac|en-dusuk|engelle|engeli-kaldir) ;;
  *)
    sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac

python3 - "$@" <<'EOF' || exit 1
import json, sys
command, args = sys.argv[1], sys.argv[2:]
path = "ayar.json"
config = json.load(open(path, encoding="utf-8"))
if command == "kapat":
    if not args or not args[0].strip():
        sys.exit("Mesaj gerekli: ./durum.sh kapat \"Bakımdayız\" [\"Under maintenance\"]")
    config["closed"] = True
    config["message"] = {"tr": args[0], "en": args[1] if len(args) > 1 else ""}
elif command == "ac":
    config["closed"] = False
    config["message"] = {"tr": "", "en": ""}
elif command == "en-dusuk":
    if len(args) != 2 or args[0] not in ("ios", "android", "windows"):
        sys.exit("Kullanım: ./durum.sh en-dusuk <ios|android|windows> <yapı numarası ya da 0>")
    if not all(part.isdigit() for part in args[1].split(".")):
        sys.exit("Yapı numarası yalnızca rakam ve nokta içerir (ör. 261210.0648).")
    config["min_build"][args[0]] = args[1]
elif command in ("engelle", "engeli-kaldir"):
    if len(args) != 1 or not args[0].strip():
        sys.exit("Kullanım: ./durum.sh " + command + " <kick nick>")
    wanted = args[0].strip().lstrip("@")
    blocked = config.setdefault("blocked", [])
    if command == "engeli-kaldir":
        kept = [entry for entry in blocked if entry.get("nick", "").lower() != wanted.lower()]
        if len(kept) == len(blocked):
            sys.exit("Listede böyle bir hesap yok: " + wanted)
        config["blocked"] = kept
    else:
        import urllib.request, urllib.parse
        slug = wanted.lower().replace("_", "-")
        request = urllib.request.Request(
            "https://kick.com/api/v2/channels/" + urllib.parse.quote(slug),
            headers={"Accept": "application/json",
                     "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"})
        try:
            channel = json.load(urllib.request.urlopen(request, timeout=15))
            user_id = int(channel["user_id"])
            nick = str((channel.get("user") or {}).get("username") or wanted)
        except Exception as error:
            sys.exit("Kick'te hesap bulunamadı (" + type(error).__name__ + "). Nick'i denetle; hiçbir şey değişmedi.")
        if user_id <= 0:
            sys.exit("Kick geçerli bir hesap numarası vermedi; hiçbir şey değişmedi.")
        if any(entry.get("id") == user_id for entry in blocked):
            sys.exit("Bu hesap zaten engelli: " + nick)
        blocked.append({"id": user_id, "nick": nick})
config["serial"] = int(config["serial"]) + 1
with open(path, "w", encoding="utf-8") as handle:
    json.dump(config, handle, ensure_ascii=False, indent=2)
    handle.write("\n")
EOF

swift durum.swift imzala ayar.json durum.json || { echo "İmzalanamadı; ayar.json değişti ama durum.json eski. Gönderilmedi."; exit 1; }
swift durum.swift dogrula durum.json > /dev/null || { echo "İmza doğrulanamadı. Gönderilmedi."; exit 1; }

if git rev-parse --git-dir > /dev/null 2>&1 && git remote get-url origin > /dev/null 2>&1; then
  git add ayar.json durum.json && git commit -q -m "Durum: $1" && git push -q && echo "Gönderildi. Birkaç dakikada uygulamalara ulaşır."
else
  echo "İmzalandı ama gönderilmedi (GitHub deposu bağlı değil)."
fi
cat ayar.json
