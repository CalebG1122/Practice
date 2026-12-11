#!/usr/bin/env bash
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
unset LD_PRELOAD LD_LIBRARY_PATH BASH_ENV ENV
for f in $(declare -F | cut -d' ' -f3); do unset -f "$f"; done   # imported shell functions
hash -r

TFTP_DIR="${TFTP_DIR:-/srv/tftp}"
TFTP_PORTS="${TFTP_PORTS:-5000:5099}"
SPLUNK_HOME="${SPLUNK_HOME:-/opt/splunk}"
SNMP_COMMUNITY="${SNMP_COMMUNITY:-}"
PURGE_KEYS="${PURGE_KEYS:-0}"
SPLUNK_PKG="${SPLUNK_PKG:-}"
FAILS=0
say()  { printf '\n== %s\n' "$*"; }
ok()   { printf '   ok: %s\n' "$*"; }
warn() { printf '   WARN: %s\n' "$*"; }
fail() { printf '   FAIL: %s\n' "$*"; FAILS=$((FAILS+1)); }

need_root() { [ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo -i)."; exit 1; }; }

backup() {   # backup PATH...  (copies keep their full path under $BK)
  local p
  for p in "$@"; do
    if [[ -e $p || -L $p ]]; then
      cp -an --parents -- "$p" "$BK/" || return 1
    fi
  done
}

put() {
  local f=$1 tmp
  backup "$f" || return 1
  mkdir -p -- "$(dirname -- "$f")" || return 1
  tmp=$(mktemp -- "${f}.ccdc.XXXXXX") || return 1
  local mode=0644
  [[ $f == /etc/snmp/snmpd.conf ]] && mode=0600
  if ! cat > "$tmp" || ! chmod "$mode" "$tmp" || ! mv -fT -- "$tmp" "$f"; then
    rm -f -- "$tmp"
    return 1
  fi
}

apt_ready() {
  [ -n "${APT_OK:-}" ] && return 0
  if apt-get update -qq >/dev/null 2>&1; then APT_OK=1; else warn "apt update failed (no network?) - continuing with what is installed"; fi
}

apt_install() {   # reinstall packages; restores missing config files, keeps existing ones
  apt_ready
  DEBIAN_FRONTEND=noninteractive apt-get install -y --reinstall \
    -o Dpkg::Options::=--force-confmiss "$@" >/dev/null 2>&1 \
    && ok "package(s) installed: $*" || warn "apt install $* failed - using existing binaries"
}

reset_unit() {    # remove local overrides / masks of a packaged systemd unit (backed up)
  local u=$1 p
  [ -f "/lib/systemd/system/$u.service" ] || return 0
  for p in "/etc/systemd/system/$u.service" "/etc/systemd/system/$u.service.d"; do
    if [ -e "$p" ] || [ -L "$p" ]; then
      /usr/bin/chattr -R -i "$p" 2>/dev/null
      mkdir -p "$BK/units" && mv "$p" "$BK/units/" || return 1
      warn "moved unit override $p"
    fi
  done
  systemctl daemon-reload
}

sp() {            # run the splunk CLI as the user that owns $SPLUNK_HOME
  local o; o=$(stat -c %U "$SPLUNK_HOME")
  if [ "$o" = root ]; then "$SPLUNK_HOME/bin/splunk" "$@"
  else runuser -u "$o" -- "$SPLUNK_HOME/bin/splunk" "$@"; fi
}


begin() {
  need_root
  umask 077
  install -d -m 0700 /root/ccdc || exit 1
  exec 9>/root/ccdc/rebuild.lock || exit 1
  flock -n 9 || { echo "Another CCDC script is running." >&2; exit 1; }
  BK=$(mktemp -d "/root/ccdc/rebuild-$(date +%Y%m%d-%H%M%S).XXXXXX") || exit 1
  LOG=/root/ccdc/rebuild.log
  touch "$LOG" || exit 1
  chmod 600 "$LOG" || exit 1
  exec > >(tee -a "$LOG") 2>&1
  printf '### %s %s (backups: %s)\n' "$1" "$(date -Is)" "$BK"
}

snmp_settings_valid() {
  [[ $SNMP_COMMUNITY =~ ^[A-Za-z0-9_.@%+=:-]+$ ]]
}
