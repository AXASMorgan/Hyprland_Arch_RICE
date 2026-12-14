#!/usr/bin/env bash
set -Eeuo pipefail
trap 'exit 1' ERR

choice="$(yad --title='Kitty Context Menu' \
  --list --no-headers --column='İşlem' \
  --width=260 --height=280 \
  'Kopyala' \
  'Yapıştır' \
  'Ekranı temizle' \
  'Geçmişi temizle' \
  'Yeni sekme' \
  'Yapılandırmayı yeniden yükle')" || exit 0

case "$choice" in
  "Kopyala") kitty @ action copy_to_clipboard ;;
  "Yapıştır") kitty @ action paste_from_clipboard ;;
  "Ekranı temizle") kitty @ action clear_terminal clear active ;;
  "Geçmişi temizle") kitty @ action clear_terminal scrollback active ;;
  "Yeni sekme") kitty @ action new_tab ;;
  "Yapılandırmayı yeniden yükle") kitty @ load-config ;;
esac
