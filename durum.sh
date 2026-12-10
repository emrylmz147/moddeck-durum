#!/bin/bash
# ModDeck uzaktan durum: ayarı değiştirir, sıra numarasını artırır, imzalar ve GitHub'a gönderir.
#   ./durum.sh goster                       Şu anki ayarı gösterir.
#   ./durum.sh kapat "Türkçe mesaj" ["English message"]   Bütün uygulamaları kapatır.
#   ./durum.sh ac                           Yeniden açar.
#   ./durum.sh en-dusuk ios 261210.0648     Bir platformun en düşük yapısını ayarlar (0 = sınır yok).
# Değişiklik uygulamalara birkaç dakika içinde ulaşır (GitHub'ın önbelleği).
cd "$(dirname "$0")" || exit 1
if [ -z "$DEVELOPER_DIR" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

case "$1" in
  goster)
    cat ayar.json; exit 0 ;;
  kapat|ac|en-dusuk) ;;
  *)
    sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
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
