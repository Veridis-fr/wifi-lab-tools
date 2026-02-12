#!/usr/bin/env bash
set -euo pipefail

IFACE="lab24"

say() { echo -e "$*"; }
die() { echo -e "[-] $*" >&2; exit 1; }

need_root() {
  [[ "${EUID}" -eq 0 ]] || die "Lance avec sudo: sudo lab24 <commande>"
}

has() { command -v "$1" >/dev/null 2>&1; }

usage() {
  cat <<'EOF'
Usage: lab24 <commande> [options]

Commandes:
  info                 Affiche l'état de l'interface (type, MAC, flags)
  on|off               Active/désactive l'interface
  managed              Passe en mode Wi-Fi normal (client)
  monitor              Passe en mode monitor (analyse radio)
  chan <1-13>           Fixe le canal (2.4 GHz)
  scan                 Scan des réseaux (SSID/BSSID/signal/canal si possible)
  sniff [tcpdump args] Lance tcpdump en monitor (Ctrl+C pour arrêter)
  fix                  Demande à NetworkManager d'ignorer l'interface (recommandé en monitor)
  help                 Aide

Exemples:
  sudo lab24 info
  sudo lab24 fix
  sudo lab24 monitor
  sudo lab24 chan 6
  sudo lab24 sniff
  sudo lab24 sniff -vv
  sudo lab24 managed
EOF
}

ensure_iface_exists() {
  ip link show "${IFACE}" >/dev/null 2>&1 || die "Interface '${IFACE}' introuvable (ip link)."
}

nm_ignore_iface() {
  # Évite que NetworkManager remette l'interface dans un état non voulu
  if has nmcli; then
    nmcli dev set "${IFACE}" managed no >/dev/null 2>&1 || true
  fi
}

nm_manage_iface() {
  if has nmcli; then
    nmcli dev set "${IFACE}" managed yes >/dev/null 2>&1 || true
  fi
}

set_type() {
  local t="$1" # managed | monitor
  need_root
  ensure_iface_exists

  # En monitor: mieux de faire ignorer l'iface par NetworkManager
  if [[ "$t" == "monitor" ]]; then
    nm_ignore_iface
  fi

  ip link set "${IFACE}" down || true
  iw dev "${IFACE}" set type "$t"
  ip link set "${IFACE}" up || true

  say "[+] ${IFACE} -> type=$t"
  iw dev "${IFACE}" info | sed -n '1,15p' || true
}

cmd_info() {
  need_root
  ensure_iface_exists
  say "=== ip link ==="
  ip -br link show "${IFACE}" || true
  say
  say "=== iw dev info ==="
  iw dev "${IFACE}" info | sed -n '1,20p' || true
  say
  if has nmcli; then
    say "=== nmcli dev status ==="
    nmcli -f DEVICE,TYPE,STATE,CONNECTION dev status | sed -n '1,20p' || true
  fi
}

cmd_on()  { need_root; ensure_iface_exists; ip link set "${IFACE}" up;  say "[+] ${IFACE} -> up"; }
cmd_off() { need_root; ensure_iface_exists; ip link set "${IFACE}" down; say "[+] ${IFACE} -> down"; }

cmd_chan() {
  need_root
  ensure_iface_exists
  local ch="${1:-}"
  [[ -n "$ch" ]] || die "Donne un canal. Ex: sudo lab24 chan 6"
  [[ "$ch" =~ ^([1-9]|1[0-3])$ ]] || die "Canal invalide (1-13)."

  # Méthode moderne: iw (si supporté par ta carte/driver)
  if iw dev "${IFACE}" set channel "$ch" >/dev/null 2>&1; then
    say "[+] ${IFACE} -> channel $ch (via iw)"
    return
  fi

  # Fallback: iwconfig (wireless_tools)
  if has iwconfig; then
    iwconfig "${IFACE}" channel "$ch" >/dev/null 2>&1 || die "Impossible de fixer le canal."
    say "[+] ${IFACE} -> channel $ch (via iwconfig)"
    return
  fi

  die "Impossible de fixer le canal. Installe wireless_tools: sudo pacman -S wireless_tools"
}

cmd_scan() {
  need_root
  ensure_iface_exists

  # Scan en mode managed (scan “client”) = le plus compatible
  # En monitor, certains drivers scannent mal. On essaye quand même.
  say "[*] Scan Wi-Fi via nmcli (si dispo), sinon via iw."

  if has nmcli; then
    # -g donne des champs simples; sinon table lisible
    nmcli -f IN-USE,SSID,BSSID,CHAN,FREQ,RATE,SIGNAL,SECURITY dev wifi list ifname "${IFACE}" 2>/dev/null \
      || say "[-] nmcli scan indisponible sur ${IFACE} (normal si unmanaged/monitor)."
  fi

  # iw scan: donne beaucoup d'info, on extrait l'essentiel
  if iw dev "${IFACE}" scan >/dev/null 2>&1; then
    say
    say "=== Résumé (iw scan) ==="
    iw dev "${IFACE}" scan 2>/dev/null | awk '
      /^BSS /{bssid=$2}
      /^\s*SSID: /{ssid=substr($0, index($0,$2)); print "SSID: " ssid " | BSSID: " bssid}
      /^\s*signal: /{print "  " $0}
      /^\s*freq: /{print "  " $0}
      /^\s*primary channel: /{print "  " $0 "\n"}
    ' || true
  else
    say "[-] iw scan indisponible sur ${IFACE} (souvent normal en monitor + unmanaged)."
  fi
}

cmd_sniff() {
  need_root
  ensure_iface_exists
  has tcpdump || die "tcpdump manquant. Installe: sudo pacman -S tcpdump"
  has iw || die "iw manquant. Installe: sudo pacman -S iw"

  # Assure monitor + up (idempotent)
  nm_ignore_iface
  ip link set "${IFACE}" down || true
  iw dev "${IFACE}" set type monitor || true
  ip link set "${IFACE}" up || true

  say "[*] Sniff sur ${IFACE} (Ctrl+C pour arrêter)"
  say "    Astuce: sudo lab24 chan 1|6|11 pour te caler sur un canal."
  say "    Astuce: sudo lab24 sniff -vv"
  # -I : monitor, -e : MAC, -s 0 : capture complète, -nn : pas de résolution
  exec tcpdump -i "${IFACE}" -I -e -s 0 -nn "$@"
}

cmd_fix() {
  need_root
  ensure_iface_exists
  if has nmcli; then
    nmcli dev set "${IFACE}" managed no || true
    say "[+] NetworkManager ignore ${IFACE} (managed=no)"
    say "    Pour revenir: sudo lab24 managed  (ça remettra le type + tu peux faire nmcli managed yes si besoin)"
  else
    say "[-] nmcli absent (NetworkManager non installé ?). Rien à fixer."
  fi
}

main() {
  local cmd="${1:-help}"
  shift || true

  case "$cmd" in
    help|-h|--help) usage ;;
    info)    cmd_info ;;
    on)      cmd_on ;;
    off)     cmd_off ;;
    managed) set_type managed; nm_manage_iface || true ;;
    monitor) set_type monitor ;;
    chan)    cmd_chan "${1:-}" ;;
    scan)    cmd_scan ;;
    sniff)   cmd_sniff "$@" ;;
    fix)     cmd_fix ;;
    *) die "Commande inconnue: $cmd (essaie: lab24 help)" ;;
  esac
}

main "$@"
