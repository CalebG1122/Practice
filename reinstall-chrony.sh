#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
if [[ ${1:-} == --help ]]; then
  printf '%s\n' 'Usage: bash reinstall-chrony.sh (run as root from the VM console)'
  exit 0
fi
[[ $# -eq 0 && $EUID -eq 0 ]] || { echo 'Run as root with no arguments.' >&2; exit 1; }

umask 077
install -d -m 0700 /root/ccdc
exec 9>>/root/ccdc/rebuild.lock
flock -n 9 || { echo 'Another recovery script holds the lock.' >&2; exit 1; }
stage=$(mktemp -d /root/ccdc/reinstall-chrony.XXXXXXXX)
printf 'Install package and configuration backup: %s\n' "$stage"
cp -a -- /etc/chrony "$stage/"
cd "$stage"
apt-get download chrony
shopt -s nullglob
packages=(chrony_*.deb)
[[ ${#packages[@]} -eq 1 && $(dpkg-deb -f "${packages[0]}" Package) == chrony ]]
dpkg-deb --contents "${packages[0]}" >/dev/null

echo 'Removing chrony; retaining configuration.'
if [[ $(dpkg-query -W -f='${db:Status-Status}' chrony 2>/dev/null || true) == installed ]]; then
  dpkg -r chrony 9>&-
fi
dpkg -i "${packages[0]}" 9>&-
systemctl start chrony
systemctl is-active --quiet chrony
listeners=$(ss -H -uln 'sport = :123')
[[ -n $listeners ]]
printf '%s\n' 'PASS: chrony is active and listening on UDP 123.'
chronyc sources
