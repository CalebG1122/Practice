#!/usr/bin/env bash
set -o pipefail
case "${1:-}" in
  -h|--help|help) printf '%s\n' 'Usage: sudo bash ssh.sh'; exit 0 ;;
esac
[[ $# -eq 0 ]] || { printf '%s\n' 'Usage: sudo bash ssh.sh' >&2; exit 2; }
script_dir=${BASH_SOURCE[0]}
case "$script_dir" in
  */*) script_dir=${script_dir%/*} ;;
  *) script_dir=. ;;
esac
source "$script_dir/common.sh" || exit 1
do_ssh() {
  say "SSH"
  apt_install openssh-server
  backup /etc/ssh /root/.ssh || { fail "backup failed"; return; }
  /usr/bin/chattr -R -i /etc/ssh 2>/dev/null
  local -a dropins=(/etc/ssh/sshd_config.d/*.conf)
  if [[ -e ${dropins[0]} || -L ${dropins[0]} ]]; then
    mkdir -p "$BK/ssh.d" && mv -- "${dropins[@]}" "$BK/ssh.d/" ||
      { fail "could not move SSH drop-ins"; return; }
  fi
  put /etc/ssh/sshd_config <<'EOF' || { fail "configuration write failed"; return; }
# written by ssh.sh: Debian 12 stock settings
Include /etc/ssh/sshd_config.d/*.conf
KbdInteractiveAuthentication no
UsePAM yes
X11Forwarding no
PrintMotd no
AcceptEnv LANG LC_*
Subsystem sftp /usr/lib/openssh/sftp-server
EOF
  ssh-keygen -A >/dev/null 2>&1
  if ! sshd -t 2>/dev/null; then fail "sshd -t rejects the config - NOT restarting"; return; fi
  reset_unit ssh || { fail "systemd override reset failed"; return; }
  systemctl disable --now ssh.socket >/dev/null 2>&1
  systemctl unmask ssh >/dev/null 2>&1
  systemctl enable ssh >/dev/null 2>&1
  systemctl restart ssh || { fail "service restart failed"; return; }
  systemctl is-active --quiet ssh && ok "ssh active" || fail "ssh not active"
  grep -RnE 'pam_exec|pam_python' /etc/pam.d/ 2>/dev/null | sed 's/^/   WARN: pam: /'
  local f
  for f in /root/.ssh/authorized_keys /home/*/.ssh/authorized_keys; do
    [ -s "$f" ] || continue
    warn "$f has $(wc -l < "$f") key line(s):"
    awk '{print "        " $1, $NF}' "$f"
    if [ "$PURGE_KEYS" = 1 ]; then
      /usr/bin/chattr -i "$f" 2>/dev/null; mkdir -p "$BK/keys"
      mv "$f" "$BK/keys/$(echo "$f" | tr / _)" && ok "moved $f to backup" || fail "could not move $f"
    fi
  done
  [ "$PURGE_KEYS" = 1 ] || echo "   (unknown keys? rerun with PURGE_KEYS=1 bash ssh.sh)"
}
begin ssh
do_ssh "$@"
[[ $FAILS -eq 0 ]]
