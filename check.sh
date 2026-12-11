#!/usr/bin/env bash
set -o pipefail
case "${1:-}" in
  -h|--help|help) printf '%s\n' 'Usage: sudo bash check.sh'; exit 0 ;;
esac
[[ $# -eq 0 ]] || { printf '%s\n' 'Usage: sudo bash check.sh' >&2; exit 2; }
script_dir=${BASH_SOURCE[0]}
case "$script_dir" in
  */*) script_dir=${script_dir%/*} ;;
  *) script_dir=. ;;
esac
source "$script_dir/common.sh" || exit 1
chk() {
  local label=$1
  shift
  if "$@" >/dev/null 2>&1; then
    printf 'PASS  %s\n' "$label"
  else
    fail "$label"
  fi
}

listening() {
  local sockets
  sockets=$(ss -H "-$1" -ln "sport = :$2") && [[ -n $sockets ]]
}

chrony_sync() {
  local tracking
  tracking=$(chronyc tracking) &&
    [[ $tracking =~ Reference\ ID[[:blank:]]*:[[:blank:]]*[[:xdigit:]]{8} ]] &&
    [[ $tracking != *00000000* && $tracking == *"Normal"* ]]
}

splunk_web() {
  curl -fsS -o /dev/null -m 8 http://127.0.0.1:8000/ ||
    curl -kfsS -o /dev/null -m 8 https://127.0.0.1:8000/
}

icmp_enabled() { [[ $(sysctl -n net.ipv4.icmp_echo_ignore_all) == 0 ]]; }

input_drop() {
  local chain
  chain=$(nft list chain inet filter input) && [[ $chain == *"policy drop"* ]]
}

do_check() {
  chk "SSH configuration" sshd -t
  chk "SSH TCP 22" listening t 22
  chk "Chrony active" systemctl is-active --quiet chrony
  chk "Chrony synchronized" chrony_sync
  chk "NTP UDP 123" listening u 123
  chk "SNMP active" systemctl is-active --quiet snmpd
  if snmp_settings_valid; then
    chk "SNMP sysName" snmpget -v2c -c "$SNMP_COMMUNITY" -Oqv 127.0.0.1 1.3.6.1.2.1.1.5.0
  else
    fail "SNMP sysName check requires the approved SNMP_COMMUNITY"
  fi
  chk "Splunk Web HTTP(S)" splunk_web
  chk "Splunk management TCP 8089" listening t 8089
  chk "ICMP echo enabled in kernel" icmp_enabled
  chk "nftables inet filter input drop policy" input_drop
  if [[ -f /etc/default/tftpd-hpa ]]; then
    chk "TFTP UDP 69" listening u 69
  fi
  printf '%s failed check(s).\n' "$FAILS"
}

begin check
do_check "$@"
[[ $FAILS -eq 0 ]]
