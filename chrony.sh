#!/usr/bin/env bash
set -o pipefail
usage() { printf '%s\n' 'Usage: sudo bash chrony.sh [--no-backup]'; }
case "$#:${1:-}" in
  1:help|1:-h|1:--help) usage; exit 0 ;;
  0:) backups=1 ;;
  1:--no-backup) backups=0 ;;
  *) usage >&2; exit 2 ;;
esac
script_dir=${BASH_SOURCE[0]}
case "$script_dir" in
  */*) script_dir=${script_dir%/*} ;;
  *) script_dir=. ;;
esac
source "$script_dir/common.sh" || exit 1
do_chrony() {
  say "chrony (NTP)"
  apt_install chrony
  systemctl disable --now systemd-timesyncd >/dev/null 2>&1
  if (( backups )); then
    backup /etc/chrony || { fail "backup failed"; return; }
  fi
  local candidate
  candidate=$(mktemp /etc/chrony/chrony.conf.ccdc.XXXXXXXX) ||
    { fail "could not stage the replacement configuration"; return; }
  if ! cat > "$candidate" <<'EOF'; then
# written by chrony.sh
pool 2.debian.pool.ntp.org iburst
driftfile /var/lib/chrony/chrony.drift
makestep 1 3
rtcsync
# answer NTP queries from anyone (the scorer comes from outside)
allow
# keep serving time even if the upstream pool is unreachable
local stratum 10
EOF
    rm -f -- "$candidate"
    fail "configuration write failed"
    return
  fi
  if ! chronyd -p -f "$candidate" >/dev/null ||
     ! chmod 0644 "$candidate" ||
     ! mv -fT -- "$candidate" /etc/chrony/chrony.conf; then
    rm -f -- "$candidate"
    fail "configuration validation or activation failed"
    return
  fi
  if (( backups )); then
    reset_unit chrony || { fail "systemd override reset failed"; return; }
  else
    warn "configuration replaced without a backup; systemd overrides preserved"
  fi
  systemctl unmask chrony >/dev/null 2>&1
  systemctl enable chrony >/dev/null 2>&1
  systemctl restart chrony || { fail "service restart failed"; return; }
  sleep 2; chronyc makestep >/dev/null 2>&1
  systemctl is-active --quiet chrony && ok "chrony active" || fail "chrony not active"
  chronyc sources 2>/dev/null | sed -n '1,8s/^/   /p'
}
begin chrony "$@"
do_chrony "$@"
[[ $FAILS -eq 0 ]]
