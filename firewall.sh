#!/usr/bin/env bash
set -o pipefail
case "${1:-}" in
  -h|--help|help) printf '%s\n' 'Usage: sudo bash firewall.sh REVIEWED_NFT_FILE'; exit 0 ;;
esac
[[ $# -eq 1 && -f $1 && -r $1 ]] || { printf '%s\n' 'Usage: sudo bash firewall.sh REVIEWED_NFT_FILE' >&2; exit 2; }
script_dir=${BASH_SOURCE[0]}
case "$script_dir" in
  */*) script_dir=${script_dir%/*} ;;
  *) script_dir=. ;;
esac
source "$script_dir/common.sh" || exit 1
do_firewall() {
  local candidate="$BK/nft-candidate.conf"
  { printf 'flush ruleset\n' && cat -- "$1"; } > "$candidate" ||
    { fail "could not stage the candidate"; return; }
  { printf 'flush ruleset\n' && nft list ruleset; } > "$BK/nft-restore.conf" ||
    { fail "could not capture the live ruleset"; return; }
  backup /etc/nftables.conf || { fail "could not back up nftables.conf"; return; }
  nft --check -f "$candidate" || { fail "candidate rejected"; return; }
  if [[ ${CHECK_ONLY:-0} == 1 ]]; then
    ok "candidate validated"
    return
  fi
  nft -f "$candidate" || { fail "transaction rejected"; return; }
  ok "live rules applied"
  printf 'Rollback from the console: nft -f %q\n' "$BK/nft-restore.conf"
}

begin firewall
do_firewall "$@"
[[ $FAILS -eq 0 ]]
