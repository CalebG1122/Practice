#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
if [[ ${1:-} == --help ]]; then
  printf '%s\n' 'Usage: bash reinstall-ssh.sh (run as root from the VM console)'
  exit 0
fi
[[ $# -eq 0 && $EUID -eq 0 ]] || { echo 'Run as root with no arguments.' >&2; exit 1; }
console=$(tty || true)
[[ $console =~ ^/dev/tty[0-9]+$ ]] ||
  { echo 'Use the VM console. Removing OpenSSH can end your SSH session.' >&2; exit 1; }
umask 077
install -d -m 0700 /root/ccdc
exec 9>>/root/ccdc/rebuild.lock
flock -n 9 || { echo 'Another recovery script holds the lock.' >&2; exit 1; }
stage=$(mktemp -d /root/ccdc/reinstall-openssh-server.XXXXXXXX)
printf 'Install package and configuration backup: %s\n' "$stage"
cp -a -- /etc/ssh "$stage/"
cd "$stage"
apt-get download openssh-server
shopt -s nullglob
packages=(openssh-server_*.deb)
[[ ${#packages[@]} -eq 1 && $(dpkg-deb -f "${packages[0]}" Package) == openssh-server ]]
dpkg-deb --contents "${packages[0]}" >/dev/null

echo 'Removing openssh-server; retaining configuration.'
if [[ $(dpkg-query -W -f='${db:Status-Status}' openssh-server 2>/dev/null || true) == installed ]]; then
  dpkg -r openssh-server 9>&-
fi
dpkg -i "${packages[0]}" 9>&-
install -d -m 0755 /run/sshd
sshd -t
systemctl enable --now ssh
systemctl is-active --quiet ssh
listeners=$(ss -H -tln 'sport = :22')
[[ -n $listeners ]]
printf '%s\n' 'PASS: ssh is active and listening on TCP 22.'

