#!/usr/bin/env bash
set -o pipefail
case "${1:-}" in
  -h|--help|help) printf '%s\n' 'Usage: sudo bash snmp.sh'; exit 0 ;;
esac
[[ $# -eq 0 ]] || { printf '%s\n' 'Usage: sudo bash snmp.sh' >&2; exit 2; }
script_dir=${BASH_SOURCE[0]}
case "$script_dir" in
  */*) script_dir=${script_dir%/*} ;;
  *) script_dir=. ;;
esac
source "$script_dir/common.sh" || exit 1
do_snmp() {
  say "SNMP v2c (read-only)"
  snmp_settings_valid || { fail "Set SNMP_COMMUNITY to the approved community without spaces or quotes"; return; }
  apt_install snmpd snmp
  backup /etc/snmp || { fail "backup failed"; return; }
  put /etc/snmp/snmpd.conf <<EOF || { fail "configuration write failed"; return; }
# written by snmp.sh
agentaddress udp:161
rocommunity $SNMP_COMMUNITY default
sysName $(hostname)
EOF
  reset_unit snmpd || { fail "systemd override reset failed"; return; }
  systemctl unmask snmpd >/dev/null 2>&1
  systemctl enable snmpd >/dev/null 2>&1
  systemctl restart snmpd || { fail "service restart failed"; return; }
  sleep 1
  if snmpget -v2c -c "$SNMP_COMMUNITY" -Oqv 127.0.0.1 1.3.6.1.2.1.1.5.0 >/dev/null 2>&1; then
    ok "snmpget sysName works"
  else fail "snmpget failed (check: systemctl status snmpd)"; fi
}
begin snmp
do_snmp "$@"
[[ $FAILS -eq 0 ]]
