# Kalıcı komut geçmişi ayarları
HISTFILE=~/.zsh_history
HISTSIZE=50000
SAVEHIST=50000
setopt INC_APPEND_HISTORY
setopt SHARE_HISTORY
setopt HIST_IGNORE_DUPS
setopt HIST_REDUCE_BLANKS

ZSH_THEME="powerlevel10k/powerlevel10k"

plugins=(
  git
  z
  fzf
  sudo
)

# Oh My Zsh başlatma (eksikti, eklendi)
[[ -f "$ZSH/oh-my-zsh.sh" ]] && source "$ZSH/oh-my-zsh.sh"

# Powerlevel10k config
[[ -f ~/.p10k.zsh ]] && source ~/.p10k.zsh
[[ -f /usr/share/zsh-theme-powerlevel10k/powerlevel10k.zsh-theme ]] && source /usr/share/zsh-theme-powerlevel10k/powerlevel10k.zsh-theme

# --------- Temel klasör aliasları ---------
alias dwn='cd ~/İndirilenler'
alias desk='cd ~/Masaüstü'
alias doc='cd ~/Belgeler'
alias pics='cd ~/Resimler'
alias music='cd ~/Müzik'
alias vids='cd ~/Videolar'

# --------- Sistem güncelleme / temizlik fonksiyonu (Arch) ---------
update_system() {
  today="$(date +%Y-%m-%d)"
  SNAP_OK=0

  if command -v timeshift >/dev/null 2>&1; then
    echo "Eski Timeshift snapshot'ları siliniyor (bugün hariç)..."

    # Tarih formatına (YYYY-MM-DD) uyan sütunu bul ve bugünü filtrele
    sudo timeshift --list | awk -v today="$today" '
      {
        for(i=1; i<=NF; i++) {
          if ($i ~ /^[0-9]{4}-[0-9]{2}-[0-9]{2}/) {
            if ($i !~ today) {
              print $i
            }
          }
        }
      }
    ' | while read -r snap_name; do
      echo "Snapshot $snap_name siliniyor..."
      sudo timeshift --delete --snapshot "$snap_name" --scripted
    done

    echo "Bugün için Timeshift snapshot alınıyor..."
    sudo timeshift --create --comments "Before update"
  else
    echo "Timeshift yok, snapshot atlanıyor."
  fi

  echo "Sistem güncelleniyor (pacman)..."
  sudo pacman -Syu --noconfirm || return 1

  # AUR (yay)
  if command -v yay >/dev/null 2>&1; then
    echo "AUR paketleri güncelleniyor..."
    yay -Syu --noconfirm || return 1
  fi

  # Flatpak
  if command -v flatpak >/dev/null 2>&1; then
    echo "Flatpak paketleri güncelleniyor..."
    flatpak update -y || return 1
  fi

  SNAP_OK=1

  echo "Yetim paketler temizleniyor..."
  orphans=$(pacman -Qtdq)
  if [ -n "$orphans" ]; then
    sudo pacman -Rns $orphans --noconfirm
  fi

  echo "Paket önbelleği temizleniyor..."
  if command -v paccache >/dev/null 2>&1; then
    sudo paccache -r
  else
    sudo pacman -Sc --noconfirm
  fi

  if [ "$SNAP_OK" -eq 1 ]; then
    echo "Güncelleme başarıyla tamamlandı. Snapshot korunuyor."
  else
    echo "Güncelleme başarısız oldu! Snapshot SİLİNMEDİ."
  fi

  echo "Tamamlandı!"
}

alias update='update_system'
alias autoremove='sudo pacman -Rns $(pacman -Qtdq)'

# --------- Paket yönetimi fonksiyonları ---------
install_pkg() {
  if command -v yay >/dev/null 2>&1; then
    yay -S --noconfirm "$@"
  else
    sudo pacman -S --noconfirm "$@"
  fi
}

remove_pkg() {
  sudo pacman -Rns --noconfirm "$@"
}

search_pkg() {
  pacman -Ss "$@"
}

install_wine64() {
  WINEPREFIX=~/Games_x64 wine "$@"
}

schmod() {
  sudo chmod +x "$@"
}

alias install='install_pkg'
alias wine64='install_wine64'
alias sch='schmod'
alias remove='remove_pkg'
alias search='search_pkg'

# --------- Disk ve sistem kontrol ---------
alias dfh='df -h'
alias duz='du -sh *'
alias freeh='free -h'
alias top='htop'

# --------- Git kısa yollar ---------
alias gs='git status'
alias gp='git pull'
alias gc='git commit -m'
alias gco='git checkout'
alias ga='git add .'
alias gl='git log --oneline --graph --all'

# --------- Network ---------
alias myip='curl ifconfig.me'
alias pingg='ping google.com'
alias ports='sudo ss -tulnp'

# --------- Docker ---------
alias dps='docker ps'
alias di='docker images'
alias drun='docker run -it'
alias dclean='docker system prune -af'

# --------- Çok kullanılan kısa komutlar ---------
alias ..='cd ..'
alias ...='cd ../..'
alias ll='ls -la'
alias la='ls -A'
alias l='ls -CF'
alias reboot='sudo systemctl reboot'
alias shutdown='sudo systemctl poweroff'
alias saat='tty-clock -s -S -x -c -C 7'
alias BIOS='sudo systemctl reboot --firmware-setup'
alias update-menu='update-desktop-database ~/.local/share/applications; gtk-update-icon-cache -f -t ~/.local/share/icons/hicolor'
alias killall='f(){ pgrep -f "$1" | xargs -r kill -9; }; f'
alias timeshift-check='sudo timeshift --list | awk "/^[0-9]+/ {print \$3}"'
alias yt-best='yt-dlp -f "bestvideo[ext=mp4]+bestaudio[ext=m4a]/best" '

# --------- Kitty / Zsh tuş eşleşmeleri (Önek bazlı geçmiş araması) ---------
autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
zle -N up-line-or-beginning-search
zle -N down-line-or-beginning-search

bindkey '\eOA' up-line-or-beginning-search
bindkey '\e[A' up-line-or-beginning-search

bindkey '\eOB' down-line-or-beginning-search
bindkey '\e[B' down-line-or-beginning-search

bindkey '\e[3~' delete-char
