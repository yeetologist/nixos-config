#!/usr/bin/env bash
# Unified verification gate for nixos-config.
# Runs static checks (Alejandra format + lint, Python lint/typecheck, Bash
# syntax + shellcheck) followed by pure eval-only NixOS flake verification
# (flake schema, toplevel .drvPath, and zero NixOS/Home Manager warnings).

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

FAST=0
HOSTS=()

usage() {
  cat <<'USAGE'
Usage: ./scripts/check.sh [OPTIONS]

Options:
  --fast         Run only static checks (skip nix eval)
  --host <name>  NixOS host to eval-check (repeatable; defaults to `tuf`)
  -h, --help     Show this help message
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --fast)
      FAST=1
      shift
      ;;
    --host)
      if [[ $# -lt 2 ]]; then
        echo "Missing value for --host" >&2
        exit 1
      fi
      HOSTS+=("$2")
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

require_tool() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required tool: $1" >&2
    exit 1
  fi
}

run() {
  printf '+ %s\n' "$*"
  "$@"
}

run_python_tool() {
  local tool="$1"
  shift
  if command -v "$tool" >/dev/null 2>&1; then
    run "$tool" "$@"
  elif command -v uvx >/dev/null 2>&1; then
    run uvx "$tool" "$@"
  else
    echo "Missing required tool: $tool (or uvx)" >&2
    exit 1
  fi
}

require_tool alejandra
require_tool bash
require_tool shellcheck

# 1. Nix formatting + static lints.
run alejandra check .

# 2. Python lint & typecheck (covers host helper scripts, if any).
mapfile -d '' py_files < <(
  find . \
    \( -path './.git' -o -path './.ruff_cache' -o -path './result' \) -prune \
    -o -type f -name '*.py' -print0
)
if [[ ${#py_files[@]} -gt 0 ]]; then
  run_python_tool ruff check .
  run_python_tool ty check .
fi

# 3. Shell script syntax check + ShellCheck across scripts/ and root helpers.
mapfile -d '' sh_files < <(
  find . \
    \( -path './.git' -o -path './.ruff_cache' -o -path './result' \) -prune \
    -o -type f -name '*.sh' -print0 | sort -z
)
if [[ ${#sh_files[@]} -gt 0 ]]; then
  printf '+ bash -n <%d .sh files>\n' "${#sh_files[@]}"
  for f in "${sh_files[@]}"; do
    bash -n "$f"
  done
  printf '+ shellcheck <%d .sh files>\n' "${#sh_files[@]}"
  shellcheck -x -P SCRIPTDIR "${sh_files[@]}"
fi

# 4. Eval-only NixOS flake schema, toplevel .drvPath, and zero warnings (no IFD/builds).
if [[ "$FAST" -eq 0 ]]; then
  require_tool nix
  require_tool jq

  # Validate flake output schema without triggering vmware-vm's IFD.
  run nix flake show --no-warn-dirty --option allow-import-from-derivation false >/dev/null

  if [[ ${#HOSTS[@]} -eq 0 ]]; then
    # Default to tuf: vmware-vm uses system.replaceDependencies (IFD).
    HOSTS=("tuf")
  fi

  for host in "${HOSTS[@]}"; do
    printf '+ nix eval (drvPath + warnings) for host %s\n' "$host"
    eval_json="$(
      nix eval --json --no-warn-dirty --option allow-import-from-derivation false \
        ".#nixosConfigurations.${host}.config" \
        --apply 'c: {
          drvPath = c.system.build.toplevel.drvPath;
          nixosWarnings = c.warnings;
          hmWarnings = builtins.concatLists (
            builtins.map (u: u.warnings) (builtins.attrValues c.home-manager.users)
          );
        }'
    )"

    printf '  drvPath: %s\n' "$(jq -r '.drvPath' <<<"$eval_json")"

    warning_count="$(jq '(.nixosWarnings | length) + (.hmWarnings | length)' <<<"$eval_json")"
    if [[ "$warning_count" -gt 0 ]]; then
      echo "NixOS/Home Manager evaluation warnings found for host '${host}':" >&2
      jq -r '.nixosWarnings[] | "  [nixos] " + .' <<<"$eval_json" >&2
      jq -r '.hmWarnings[] | "  [home-manager] " + .' <<<"$eval_json" >&2
      exit 1
    fi
  done
fi

echo "All checks passed."
