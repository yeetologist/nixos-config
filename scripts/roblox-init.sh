#!/usr/bin/env bash
set -euo pipefail

if [[ ${1:-} == --help || ${1:-} == -h ]]; then
  echo "Usage: roblox-init GAME-NAME"
  echo "Create a Rojo game in ~/Documents, copy it to Quadra and start a local Rojo server."
  exit 0
fi
if [[ $# != 1 || ! $1 =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]*$ ]]; then
  echo "Usage: roblox-init GAME-NAME (letters, digits, hyphens and underscores, starting with a letter or digit)" >&2
  exit 2
fi

name=$1
project="$HOME/Documents/$name"
guest="$HOME/.local/share/quadra/prefix/root/Users/$(id -un)/Documents"
place="$guest/$name.rbxl"
unit="rojo-$name.service"

exec 9>"$XDG_RUNTIME_DIR/roblox-init.lock"
flock 9
for path in "$project" "$place"; do
  if [[ -e $path || -L $path ]]; then
    echo "Already exists: $path" >&2
    exit 1
  fi
done
if systemctl --user is-active --quiet "$unit"; then
  echo "$unit is already running. Choose another game name." >&2
  exit 1
fi

port=34872
while [[ -n $(ss -H -ltn "sport = :$port") ]]; do
  ((port += 1))
done

mkdir -p "$HOME/Documents" "$guest"
mkdir "$project"
cd "$project"
git init -b main
rojo init --skip-git
jq --argjson port "$port" '.servePort = $port' default.project.json > project.tmp
mv project.tmp default.project.json
printf 'syntax = "Luau"\n' > stylua.toml
printf 'std = "roblox"\n' > selene.toml
printf '*.rbxl\n*.rbxlx\n*.rbxl.lock\n*.rbxlx.lock\nsourcemap.json\n' > .gitignore
stylua src
rojo build -o "$name.rbxl"
cp -T --update=none-fail "$name.rbxl" "$place"

systemd-run --user --collect --service-type=exec --unit="$unit" \
  --working-directory="$project" "$(command -v rojo)" serve --address 127.0.0.1
for _ in {1..50}; do
  if ! systemctl --user is-active --quiet "$unit"; then break; fi
  if curl --noproxy '*' -fs --max-time 1 "http://127.0.0.1:$port/api/rojo" -o /dev/null; then
    echo "Project: $project"
    echo "Open Documents/$name.rbxl in Quadra Studio."
    echo "Connect Rojo to 127.0.0.1:$port"
    echo "Stop with: systemctl --user stop $unit"
    exit 0
  fi
  sleep 0.1
done
echo "Project created but Rojo did not become ready. Check journalctl --user -u $unit" >&2
exit 1
