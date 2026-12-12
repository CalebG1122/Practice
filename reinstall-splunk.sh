#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
if [[ ${1:-} == --help ]]; then
  printf '%s\n' 'Usage: bash reinstall-splunk.sh /path/to/verified-splunk.deb'
  exit 0
fi
[[ $# -eq 1 && $EUID -eq 0 && -r $1 && -f $1 ]] ||
  { echo 'Run as root and pass the path to a verified Splunk .deb.' >&2; exit 1; }
umask 077
install -d -m 0700 /root/ccdc
exec 9>>/root/ccdc/rebuild.lock
flock -n 9 || { echo 'Another recovery script holds the lock.' >&2; exit 1; }
command -v curl >/dev/null || { echo 'Install curl before running this script.' >&2; exit 1; }

stage=$(mktemp -d /root/ccdc/reinstall-splunk.XXXXXXXX)
installer=$stage/splunk.deb
printf 'Install package and configuration backup: %s\n' "$stage"
cp -- "$1" "$installer"
[[ $(dpkg-deb -f "$installer" Package) == splunk ]]
[[ $(dpkg-deb -f "$installer" Architecture) == "$(dpkg --print-architecture)" ]]
dpkg-deb --contents "$installer" >/dev/null
if [[ $(dpkg-deb -f "$installer" Version) == 10.6.0.5 ]]; then
  printf '%s  %s\n' 4cde78040b0fee84aeb06a25debe8e46e5d5fe7d3e5bf0e75562592a46b91b9bef8688f4253f73643474b773a60f9ad49f98f721b8dd6ed1936c1b0cdc1a586c "$installer" | sha512sum -c -
fi
installed=$(dpkg-query -W -f='${Version}' splunk 2>/dev/null || true)
if [[ -n $installed && $installed != "$(dpkg-deb -f "$installer" Version)" ]]; then
  echo 'Use the same Splunk version already installed.' >&2
  exit 1
fi

managed=0
if systemctl cat Splunkd.service >/dev/null 2>&1; then
  managed=1
fi
owner=splunk
if [[ -d /opt/splunk ]]; then
  owner=$(stat -c %U /opt/splunk)
fi
[[ $owner != root ]] && id "$owner" >/dev/null ||
  { echo 'Expected an existing non-root Splunk service account.' >&2; exit 1; }
if [[ -x /opt/splunk/bin/splunk ]]; then
  if (( managed )); then
    systemctl stop Splunkd.service
  else
    runuser -u "$owner" -- /opt/splunk/bin/splunk stop 9>&-
  fi
fi
if [[ -d /opt/splunk/etc ]]; then
  cp -a -- /opt/splunk/etc "$stage/etc"
fi
if [[ $(dpkg-query -W -f='${db:Status-Status}' splunk 2>/dev/null || true) == installed ]]; then
  dpkg -r splunk 9>&-
fi
dpkg -i "$installer" 9>&-

if (( managed )) && systemctl cat Splunkd.service >/dev/null 2>&1; then
  systemctl start Splunkd.service
else
  runuser -u "$owner" -- /opt/splunk/bin/splunk start 9>&-
fi

for ((attempt=1; attempt<=20; attempt++)); do
  web=$(curl --noproxy '*' -ksS --max-time 3 -o /dev/null -w '%{http_code}' http://127.0.0.1:8000/en-US/account/login 2>/dev/null) || web=000
  if [[ $web != 200 ]]; then
    web=$(curl --noproxy '*' -ksS --max-time 3 -o /dev/null -w '%{http_code}' https://127.0.0.1:8000/en-US/account/login 2>/dev/null) || web=000
  fi
  mgmt=$(curl --noproxy '*' -ksS --max-time 3 -o /dev/null -w '%{http_code}' https://127.0.0.1:8089/services/server/info 2>/dev/null) || mgmt=000
  if [[ $web == 200 && $mgmt == 401 ]]; then
    echo 'PASS: Splunk Web returned 200 and management requested authentication.'
    exit 0
  fi
  sleep 3
done
printf 'Splunk reinstall finished, but endpoint checks failed: Web %s, management %s.\n' "$web" "$mgmt" >&2
exit 1
