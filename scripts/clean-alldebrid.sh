#!/usr/bin/env bash
# AllDebrid magnet cleaner.
# Brings AllDebrid magnets down under the 1000-magnet limit (dead/failed first, then smallest size)
# or removes magnets under --max-size. Supports --what-if to preview deletions.
# Usage: clean-alldebrid.sh [-a A|B|All] [-m SIZE] [-t COUNT] [--skip-duplicates]
#                           [--throttle-limit N] [--key-file-path PATH] [-w|--what-if]
set -euo pipefail
BIN_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=lib/common.sh
. "$BIN_DIR/lib/common.sh"
need curl jq

usage() {
    cat <<'EOF'
AllDebrid magnet cleaner.
Brings AllDebrid magnets down under the 1000-magnet limit (dead/failed first, then smallest size)
or removes magnets under --max-size. Supports --what-if to preview deletions.
Usage: clean-alldebrid [-a A|B|All] [-m SIZE] [-t COUNT] [--skip-duplicates]
                       [--throttle-limit N] [--key-file-path PATH] [-w|--what-if]
EOF
}

account=A max_size='' target=950 skip_dup=false throttle=4 key_file='' what_if=0
while (( $# )); do
    case $1 in
        -a|--account) account=$2; shift ;;
        -m|--max-size) max_size=$2; shift ;;
        -t|--target-count) target=$2; shift ;;
        --skip-duplicates) skip_dup=true ;;
        --throttle-limit) throttle=$2; shift ;;
        --key-file-path) key_file=$2; shift ;;
        -w|--what-if) what_if=1 ;;
        -h|--help) usage; exit 0 ;;
        *) die "Unknown argument: $1" ;;
    esac
    shift
done
max_bytes=null
if [[ -n $max_size ]]; then
    max_bytes=$(parse_size "$max_size") || die "Invalid --max-size '$max_size' (e.g. 500mb, 1gb)."
fi

ad_get_keys "$key_file"
case ${account^^} in
    A) accounts=("Account A:$AD_KEY_A") ;;
    B) accounts=("Account B:$AD_KEY_B") ;;
    ALL) accounts=("Account A:$AD_KEY_A" "Account B:$AD_KEY_B") ;;
    *) die "Invalid --account '$account'. Use A, B, or All." ;;
esac

# Emits TSV id<TAB>reason<TAB>filename of magnets to delete, in deletion order.
# shellcheck disable=SC2016  # jq program, $vars are jq's
SELECT_JQ='
def gb($b; $p): ($b / 1073741824 * pow(10;$p) | round) / pow(10;$p);
def mb($b): ($b / 1048576 * 10 | round) / 10;
def dup($seen; $m): ($skip | not) and (($m.hash // "") != "") and ($seen[$m.hash | ascii_downcase] // false);
.data.magnets as $ms
| if $max != null then
    reduce $ms[] as $m ({seen: {}, t: []};
      if ($m.statusCode // 0) < 4 then . else
        (dup(.seen; $m)) as $d
        | (if ($skip | not) and (($m.hash // "") != "") then .seen[$m.hash | ascii_downcase] = true else . end)
        | (($m.size // 0) < $max) as $u
        | if $u or $d then .t += [{id: $m.id, filename: $m.filename,
            reason: (if $u and $d then "< \(gb($max;1))GB & Duplicate"
                     elif $u then "< \(gb($max;1))GB (\(mb($m.size // 0)) MB)"
                     else "Duplicate hash" end)}] else . end
      end) | .t
  else
    (($ms | length) - $target) as $needed
    | if $needed <= 0 then [] else
      reduce $ms[] as $m ({seen: {}, dead: [], ready: []};
        (dup(.seen; $m)) as $d
        | (if ($skip | not) and (($m.hash // "") != "") then .seen[$m.hash | ascii_downcase] = true else . end)
        | ($m.size // 0) as $s | ($m.statusCode // 0) as $sc
        | if $d then .dead += [{id: $m.id, filename: $m.filename, size: $s, priority: 0, reason: "Duplicate hash"}]
          elif $sc >= 5 then .dead += [{id: $m.id, filename: $m.filename, size: $s, priority: 1, reason: "Dead/Error (\($m.status))"}]
          elif $sc == 4 then .ready += [{id: $m.id, filename: $m.filename, size: $s, reason: "Smallest size (\(gb($s;2)) GB)"}]
          else . end)
      | (.dead | sort_by(.priority, .size) | .[:$needed]) as $dp
      | ($needed - ($dp | length)) as $rem
      | $dp + (if $rem > 0 then (.ready | sort_by(.size) | .[:$rem]) else [] end)
      end
  end
| .[] | [(.id | tostring), .reason, .filename] | @tsv'

delete_one() { # key id reason filename
    local attempt res msg
    for attempt in 1 2 3; do
        if res=$(ad_delete_magnet "$1" "$2" 2>&1) && jq -e . >/dev/null 2>&1 <<<"$res"; then
            if [[ $(jq -r '.status // empty' <<<"$res") == success ]]; then
                say "$C_GRAY" "  [Deleted] $2 - $3 - $4"
            else
                msg=$(jq -r '.error.message // "unknown"' <<<"$res")
                warn "WARNING: Failed deleting $2: $msg"
            fi
            return 0
        fi
        (( attempt < 3 )) && sleep "0.$((attempt * 25))"
    done
    warn "WARNING: Error deleting $2: $res"
}

for entry in "${accounts[@]}"; do
    name=${entry%%:*} key=${entry#*:}
    if [[ -z $key ]]; then warn "WARNING: Skipping $name: No API key found."; continue; fi
    printf '\n'; info "=================================================="
    info "Analyzing $name..."

    res=$(ad_get "$key" "$AD_STATUS_URL") || { warn "WARNING: Failed to fetch magnets for $name: request failed"; continue; }
    if [[ $(jq -r '.status // empty' <<<"$res") != success ]] || (( $(jq '.data.magnets // [] | length' <<<"$res") == 0 )); then
        warn "WARNING: Failed to fetch magnets for $name: $(jq -r '.error.message // "unknown"' <<<"$res")"
        continue
    fi
    total=$(jq '.data.magnets | length' <<<"$res")
    say "$C_GRAY" "Total active magnets: $total"

    if [[ $max_bytes == null ]] && (( total <= target )); then
        ok "Total magnets ($total) is already <= target_count ($target)."; continue
    fi
    mapfile -t rows < <(jq -r --argjson max "$max_bytes" --argjson target "$target" --argjson skip "$skip_dup" "$SELECT_JQ" <<<"$res")
    warn "Found ${#rows[@]} magnet(s) selected for deletion (Target remaining: $((total - ${#rows[@]})))."
    (( ${#rows[@]} )) || continue

    if (( what_if )); then
        for r in "${rows[@]}"; do IFS=$'\t' read -r id reason fn <<<"$r"; echo "  [WhatIf] $id - $reason - $fn"; done
        continue
    fi
    for r in "${rows[@]}"; do
        IFS=$'\t' read -r id reason fn <<<"$r"
        while (( $(jobs -rp | wc -l) >= throttle )); do wait -n || true; done
        delete_one "$key" "$id" "$reason" "$fn" &
    done
    wait
    left=$(ad_get "$key" "$AD_STATUS_URL" | jq '.data.magnets // [] | length' 2>/dev/null || echo '?')
    ok "Cleanup complete for $name. Remaining magnets: $left"
done
