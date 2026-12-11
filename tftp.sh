#!/usr/bin/env bash
set -o pipefail
case "${1:-}" in
  -h|--help|help) printf '%s\n' 'Usage: sudo bash tftp.sh'; exit 0 ;;
esac
[[ $# -eq 0 ]] || { printf '%s\n' 'Usage: sudo bash tftp.sh' >&2; exit 2; }
script_dir=${BASH_SOURCE[0]}
case "$script_dir" in
  */*) script_dir=${script_dir%/*} ;;
  *) script_dir=. ;;
esac
source "$script_dir/common.sh" || exit 1
do_tftp() {
  say "TFTP (tftpd-hpa)"
  if [[ ! $TFTP_DIR =~ ^/[A-Za-z0-9_./-]+$ || ! $TFTP_PORTS =~ ^([0-9]{1,5}):([0-9]{1,5})$ ]]; then
    fail "Invalid TFTP_DIR or TFTP_PORTS"; return
  fi
  local low=$((10#${BASH_REMATCH[1]})) high=$((10#${BASH_REMATCH[2]}))
  if [[ $TFTP_DIR =~ (^|/)\.\.?(/|$) || $TFTP_DIR -ef / ]]; then
    fail "TFTP_DIR must identify a dedicated directory"; return
  fi
  if (( low < 1024 || high < low || high > 65535 )); then
    fail "Invalid TFTP port range"; return
  fi
  apt_install tftpd-hpa
  backup /etc/default/tftpd-hpa || { fail "backup failed"; return; }
  install -d -o tftp -g tftp -m 750 "$TFTP_DIR" || { fail "TFTP directory setup failed"; return; }
  put /etc/default/tftpd-hpa <<EOF || { fail "configuration write failed"; return; }
# written by tftp.sh
TFTP_USERNAME="tftp"
TFTP_DIRECTORY="$TFTP_DIR"
TFTP_ADDRESS=":69"
TFTP_OPTIONS="--secure --create --umask 022 --port-range $TFTP_PORTS"
EOF
  reset_unit tftpd-hpa || { fail "systemd override reset failed"; return; }
  systemctl enable tftpd-hpa >/dev/null 2>&1
  systemctl restart tftpd-hpa || { fail "service restart failed"; return; }
  sleep 1
  ss -ulnH 'sport = :69' | grep -c . >/dev/null && ok "listening on udp 69" || fail "tftp not listening on udp 69"
  echo "   Firewall must allow udp 69 and $TFTP_PORTS (include both in the reviewed firewall rules)."
}
begin tftp
do_tftp "$@"
[[ $FAILS -eq 0 ]]
