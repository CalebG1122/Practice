#!/usr/bin/env bash
set -o pipefail
case "${1:-}" in
  -h|--help|help) printf '%s\n' 'Usage: sudo bash chrony.sh'; exit 0 ;;
esac
[[ $# -eq 0 ]] || { printf '%s\n' 'Usage: sudo bash chrony.sh' >&2; exit 2; }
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
  backup /etc/chrony || { fail "backup failed"; return; }
  put /etc/chrony/chrony.conf <<'EOF' || { fail "configuration write failed"; return; }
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
  mkdir -p /etc/chrony/conf.d /etc/chrony/sources.d
  reset_unit chrony || { fail "systemd override reset failed"; return; }
  systemctl unmask chrony >/dev/null 2>&1
  systemctl enable chrony >/dev/null 2>&1
  systemctl restart chrony || { fail "service restart failed"; return; }
  sleep 2; chronyc makestep >/dev/null 2>&1
  systemctl is-active --quiet chrony && ok "chrony active" || fail "chrony not active"
  chronyc sources 2>/dev/null | sed -n '1,8s/^/   /p'
}
begin chrony
do_chrony "$@"
[[ $FAILS -eq 0 ]]
