#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin

if [[ ${1:-} == --help ]]; then
  printf '%s\n' 'Usage: bash install-splunk.sh' \
    'Downloads, verifies, and installs Splunk Enterprise 10.6.0.5 on Debian amd64.' \
    'On a fresh install, starts Splunk interactively for license and admin setup.'
  exit 0
fi
[[ $# -eq 0 && $EUID -eq 0 ]] || { echo 'Run as root with no arguments.' >&2; exit 1; }

version=10.6.0.5
package=splunk-10.6.0.5-86587d4e3b27-linux-amd64.deb
checksum=4cde78040b0fee84aeb06a25debe8e46e5d5fe7d3e5bf0e75562592a46b91b9bef8688f4253f73643474b773a60f9ad49f98f721b8dd6ed1936c1b0cdc1a586c
url="https://download.splunk.com/products/splunk/releases/$version/linux/$package"
[[ $(dpkg --print-architecture) == amd64 ]] || { echo 'This installer requires Debian amd64.' >&2; exit 1; }
command -v curl >/dev/null || { echo 'Install curl first: apt install curl' >&2; exit 1; }
current=$(dpkg-query -W -f='${db:Status-Abbrev} ${Version}' splunk 2>/dev/null || true)
if [[ $current == ii* || -x /opt/splunk/bin/splunk ]]; then
  echo 'An existing Splunk installation was found. Use its existing service controls.'
  exit 0
fi

umask 077
install -d -m 0700 /root/ccdc
exec 9>>/root/ccdc/rebuild.lock
flock -n 9 || { echo 'Another CCDC recovery script is running.' >&2; exit 1; }
stage=$(mktemp -d /root/ccdc/install-splunk.XXXXXXXX)
printf 'Installer directory: %s\n' "$stage"
curl -fL --proto '=https' --proto-redir '=https' --retry 2 --connect-timeout 15 \
  -o "$stage/$package" "$url"
printf '%s  %s\n' "$checksum" "$stage/$package" | sha512sum -c -
dpkg -i "$stage/$package" 9>&-
echo "Splunk Enterprise $version installed."

if [[ -t 0 && -t 1 ]]; then
  echo 'Review the license and create your Splunk admin credentials at the prompts.'
  runuser -u splunk -- /opt/splunk/bin/splunk start 9>&-
else
  echo 'To complete first start from a root terminal:'
  echo 'runuser -u splunk -- /opt/splunk/bin/splunk start'
fi
