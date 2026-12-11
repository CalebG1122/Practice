#!/usr/bin/env bash
set -o pipefail
case "${1:-}" in
  -h|--help|help) printf '%s\n' 'Usage: sudo bash splunk.sh'; exit 0 ;;
esac
[[ $# -eq 0 ]] || { printf '%s\n' 'Usage: sudo bash splunk.sh' >&2; exit 2; }
script_dir=${BASH_SOURCE[0]}
case "$script_dir" in
  */*) script_dir=${script_dir%/*} ;;
  *) script_dir=. ;;
esac
source "$script_dir/common.sh" || exit 1
do_splunk() {
  say "Splunk"
  [ -x "$SPLUNK_HOME/bin/splunk" ] || { fail "no splunk at $SPLUNK_HOME"; return; }
  backup "$SPLUNK_HOME/etc/system/local" "$SPLUNK_HOME/etc/passwd" "$SPLUNK_HOME"/etc/apps/*/local || { fail "backup failed"; return; }
  if [ -n "$SPLUNK_PKG" ]; then
    [[ -f $SPLUNK_PKG ]] || { fail "SPLUNK_PKG does not exist"; return; }
    case "$SPLUNK_PKG" in *.deb|*.tgz|*.tar.gz) ;; *) fail "Unsupported Splunk package"; return ;; esac
    say "Splunk: reinstalling binaries from $SPLUNK_PKG (config in etc/ is kept)"
    systemctl stop Splunkd 2>/dev/null
    case "$SPLUNK_PKG" in
      *.deb) dpkg -i -- "$SPLUNK_PKG" || fail "Splunk package install failed" ;;
      *.tgz|*.tar.gz) tar -xzf "$SPLUNK_PKG" -C "$(dirname "$SPLUNK_HOME")" || fail "Splunk archive extraction failed" ;;
      *) warn "unknown package type" ;;
    esac
  fi
  echo "   Files that differ from Splunk's own manifest (should be only your config):"
  sp validate files --accept-license --answer-yes --no-prompt 2>&1 | tail -15 | sed 's/^/   /' || fail "Splunk manifest validation returned an error"
  echo "   Local users (names only):"
  cut -d: -f2 "$SPLUNK_HOME/etc/passwd" 2>/dev/null | sed 's/^/     /'
  echo "   Apps installed:"
  ls "$SPLUNK_HOME/etc/apps" | sed 's/^/     /'
  echo "   Config that can run commands (review each):"
  grep -RInE '^\[script://|^script *=|^command *=|alert\.execute|action\.script' \
    "$SPLUNK_HOME"/etc/system/local "$SPLUNK_HOME"/etc/apps/*/local 2>/dev/null | sed 's/^/     /'
  echo "   Config files changed in the last 3 hours:"
  find "$SPLUNK_HOME/etc" -type f -mmin -180 2>/dev/null | head -20 | sed 's/^/     /'
  systemctl unmask Splunkd >/dev/null 2>&1
  systemctl enable Splunkd >/dev/null 2>&1
  if systemctl cat Splunkd >/dev/null 2>&1; then systemctl restart Splunkd; else sp restart --accept-license --answer-yes --no-prompt; fi || fail "Splunk restart failed"
  sleep 15
  ss -tlnH 'sport = :8000' | grep -c . >/dev/null && ok "8000 listening" || fail "8000 not listening"
  ss -tlnH 'sport = :8089' | grep -c . >/dev/null && ok "8089 listening" || fail "8089 not listening"
}
begin splunk
do_splunk "$@"
[[ $FAILS -eq 0 ]]
