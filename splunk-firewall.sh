#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin

usage() {
  printf '%s\n' 'Usage: bash splunk-firewall.sh {preview|check|apply}' \
    'preview  Print the complete replacement ruleset.' \
    'check    Validate the ruleset with nftables (root).' \
    'apply    Save the current ruleset and apply the replacement (root).'
}

rules() {
  cat <<'NFT'
flush ruleset
table inet filter {
  chain input {
    type filter hook input priority filter; policy drop;
    iifname "lo" accept
    ct state established,related accept
    ip protocol icmp accept
    meta l4proto ipv6-icmp accept
    udp sport 67 udp dport 68 accept
    udp sport 547 udp dport 546 accept
    tcp dport { 22, 8000, 8089 } accept comment "SSH, Splunk Web, Splunk management"
    udp dport 123 accept comment "Chrony NTP"
  }

  chain forward {
    type filter hook forward priority filter; policy drop;
  }

  chain output {
    type filter hook output priority filter; policy accept;
  }
}
NFT
}

if (( $# > 1 )); then
  usage >&2
  exit 2
fi

action=${1:---help}
case "$action" in
  -h|--help|help) usage; exit 0 ;;
  preview) rules; exit 0 ;;
  check|apply) ;;
  *) usage >&2; exit 2 ;;
esac

if (( EUID != 0 )); then
  printf '%s\n' 'Run check or apply as root.' >&2
  exit 1
fi
if ! command -v nft >/dev/null; then
  printf '%s\n' 'The nftables package is required.' >&2
  exit 1
fi

if [[ $action == check ]]; then
  rules | nft --check -f -
  printf '%s\n' 'Candidate validated.'
  exit 0
fi

umask 077
install -d -m 0700 /root/ccdc
exec 9>>/root/ccdc/rebuild.lock
if ! flock -n 9; then
  printf '%s\n' 'Another CCDC recovery script is running.' >&2
  exit 1
fi

backup_dir=$(mktemp -d /root/ccdc/splunk-firewall.XXXXXXXX)
candidate=$backup_dir/candidate.nft
rollback=$backup_dir/rollback.nft
rules > "$candidate"
nft --check -f "$candidate"
{
  printf 'flush ruleset\n'
  nft list ruleset
} > "$rollback"

printf 'Rollback from the console: nft -f %q\n' "$rollback"
nft -f "$candidate"
printf '%s\n' 'Live rules applied. Check a fresh SSH login and the scored services.'
if [[ -r /proc/sys/net/ipv4/icmp_echo_ignore_all ]] &&
   [[ $(< /proc/sys/net/ipv4/icmp_echo_ignore_all) == 1 ]]; then
  printf '%s\n' 'IPv4 Ping is still disabled by net.ipv4.icmp_echo_ignore_all=1.' >&2
fi
