#!/usr/bin/env bash
# Freehand 0.1.5 (uv install), Tailscale Serve, Linux user systemd.
set -euo pipefail
umask 077
unit=freehand-phone.service
port=41409
target=http://127.0.0.1:$port
state=${XDG_RUNTIME_DIR:?Run as your normal desktop user}/freehand-phone
mkdir -p "$state"
die() { echo "$*" >&2; exit 1; }
active() { systemctl --user is-active --quiet "$unit"; }

# Run the normal CLI with a process-local allowlist for this one HTTPS site.
# Keep Freehand's token, ticket, content-type and request checks intact.
if [[ ${1:-} == _worker ]]; then
  exec "$2" - "$3" "$port" <<'PY'
import re,sys
from freehand import server,cli
name,port=sys.argv[1:]
if not re.fullmatch(r'[a-z0-9-]+(?:\.[a-z0-9-]+)+\.ts\.net',name):
    raise SystemExit('Invalid Tailscale DNS name')
class PhoneHandler(server.Handler):
    def own_host(self):
        return self.headers.get('Host') in (name,name+':443') or super().own_host()
    def own_origin(self):
        if self.headers.get('Host') in (name,name+':443'):
            return {'https://'+name}
        return super().own_origin()
server.Handler=PhoneHandler
sys.argv=['freehand','web','--json','--port',port]
sys.exit(cli.main())
PY
fi
usage() {
  printf '%s\n' 'Usage: freehand-phone {up|down} [--tailscale]' \
    '       freehand-phone status [--send]' \
    '  up                Print the private link and send freehand.txt to a56 via Taildrop.' \
    '  up   --tailscale  Connect Tailscale first if stopped.' \
    '  down --tailscale  Disconnect this computer from Tailscale after cleanup.' \
    '  status --send     Also resend freehand.txt to a56 via Taildrop.' \
    'Without the flag, the Tailscale connection is left unchanged.'
}
action=${1:-}
manage_ts=no
send_link=no
case $action in
  up|down)
    if [[ $# == 2 && $2 == --tailscale ]]; then manage_ts=yes
    elif (( $# != 1 )); then usage >&2; exit 2; fi;;
  status)
    if [[ $# == 2 && $2 == --send ]]; then send_link=yes
    elif (( $# != 1 )); then usage >&2; exit 2; fi;;
  -h|--help) usage; exit 0;;
  *) usage >&2; exit 2;;
esac
exec 9>"$state/lock"
flock -n 9 || die 'Another operation is running.'
backend() { tailscale status --json | jq -er .BackendState; }
if [[ $action == up && $(backend) == Stopped ]]; then
  [[ $manage_ts == yes ]] || die 'Tailscale is stopped. Run freehand-phone up --tailscale to reconnect.'
  echo 'Reconnecting Tailscale with your saved settings (including any exit node).'
  timeout 30s tailscale up
fi
if [[ $action == down ]]; then
  if active; then systemctl --user stop "$unit"; fi
  rm -f "$state/launch.json" "$state/name"
fi
host=$(tailscale status --json | jq -er '.Self.DNSName | rtrimstr(".") | select(endswith(".ts.net"))') || die 'No Tailscale DNS name. Check tailscale status.'
key=$host:443
config=$(tailscale serve status --json)
rule=$(jq -r --arg key "$key" --arg url "$target" '
  if .AllowFunnel[$key] then "public"
  elif .Web[$key].Handlers["/"] == {Proxy:$url} and .TCP["443"].HTTPS then "ours"
  elif .TCP["443"] or .Web[$key] then "other" else "none" end' <<<"$config")
read_url() {
  [[ -s $state/launch.json ]] || return 1
  jq -er --arg base "$target" --arg site "https://$host" \
    '.url | select(startswith($base+"/?token=")) | $site + ltrimstr($base)' "$state/launch.json"
}
send_phone() {
  # Keep the private link out of process arguments and local temporary files.
  if printf '%s\n' "$1" | timeout -k 2s 15s tailscale file cp --name freehand.txt - a56:; then
    echo 'Sent freehand.txt to a56 via Taildrop.'
  else
    echo 'Taildrop delivery unconfirmed. Freehand is running; use the link above.' >&2
  fi
}
case $action in
  status)
    echo "Tailscale: $(backend); HTTPS rule: $rule"
    if active; then echo 'Freehand phone service: running'; else echo 'Freehand phone service: stopped'; fi
    if [[ $(backend) == Running ]]; then tailscale serve status; fi
    if active && url=$(read_url 2>/dev/null); then
      printf 'Private link: %s\n' "$url"
      if [[ $send_link == yes ]]; then
        if [[ $(backend) == Running ]]; then send_phone "$url"
        else die 'Tailscale is not running; cannot send via Taildrop.'; fi
      fi
    elif [[ $send_link == yes ]]; then
      die 'Freehand phone service is not running (no token to send).'
    fi
    exit 0;;
  down)
    if [[ $rule == ours ]]; then tailscale serve --https=443 --set-path=/ off
    elif [[ $rule != none ]]; then echo 'Different or public configuration; leaving Serve unchanged.' >&2; fi
    echo 'Phone service stopped.'
    if [[ $manage_ts == yes && $(backend) != Stopped ]]; then
      tailscale down
      echo 'Tailscale disconnected on this computer.'
    fi
    exit 0;;
esac
[[ $(backend) == Running ]] || die 'Run tailscale up and finish signing in first.'
[[ $rule == none || $rule == ours ]] || die 'Port 443 has another service or Funnel enabled. Not changing it.'
started=no
cleanup() {
  if [[ $started == yes ]]; then
    systemctl --user stop "$unit" 2>/dev/null || :
    rm -f "$state/launch.json" "$state/name"
  fi
}
trap cleanup EXIT
if ! active; then
  py=$(dirname "$(readlink -f "$(command -v freehand)")")/python
  [[ -x $py ]] || die 'Cannot find the Freehand uv Python environment.'
  if [[ -n $(ss -H -ltn "sport = :$port") ]]; then die "Port $port is busy. Stop your manually started Freehand first."; fi
  : > "$state/launch.json"
  echo "$host" > "$state/name"
  systemd-run --user --quiet --collect --unit="$unit" --same-dir --setenv="PATH=$PATH" \
    -p KillSignal=SIGINT -p UMask=0077 -p "StandardOutput=file:$state/launch.json" \
    "$(command -v bash)" "$(readlink -f "$0")" _worker "$py" "$host"
  started=yes
fi
[[ $(cat "$state/name") == "$host" ]] || die 'DNS name changed. Run down, then up.'
for _ in {1..100}; do
  [[ -s $state/launch.json ]] && break
  active || break
  sleep .1
done
active && [[ -s $state/launch.json ]] || die "Startup failed. Check journalctl --user -u $unit"
url=$(read_url)
if [[ $rule == none ]]; then tailscale serve --bg --https=443 "$target"; fi
started=no
printf 'Open on your phone with Tailscale connected. Keep this link private:\n%s\n' "$url"
send_phone "$url"
