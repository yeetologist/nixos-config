#!/usr/bin/env bash
# Syncs NextDNS profile settings and rewrites from a master profile to all other profiles.
# Usage: sync-nextdns.sh [master]   (profile ID or Name from nextdns_keys.json; default: day-of-month rotation)
set -euo pipefail
BIN_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=lib/common.sh
. "$BIN_DIR/lib/common.sh"
need curl jq

usage() {
    cat <<'EOF'
Syncs NextDNS profile settings and rewrites from a master profile to all other profiles.
Usage: sync-nextdns [master]   (profile ID or Name from nextdns_keys.json; default: day-of-month rotation)
EOF
}

[[ ${1:-} == -h || ${1:-} == --help ]] && { usage; exit 0; }
master=${1:-}
key_path=$BIN_DATA_DIR/nextdns_keys.json
[[ -f $key_path ]] || die "NextDNS keys file not found: $key_path"
profiles=$(jq -c 'if type == "array" then . else [.] end' "$key_path")
API=https://api.nextdns.io/profiles

if [[ -n $master ]]; then
    mp=$(jq -c --arg m "${master,,}" '[.[] | select((.ProfileId | ascii_downcase) == $m or (.Name | ascii_downcase) == $m)]' <<<"$profiles")
    if [[ $(jq length <<<"$mp") != 1 ]]; then
        die "Unknown master '$master'. Valid profiles: $(jq -r 'map("\(.ProfileId) (\(.Name))") | join(", ")' <<<"$profiles")"
    fi
    reason="Manual override"
else
    day=$((10#$(date +%d)))
    if (( day <= 10 )); then mid=21d521; elif (( day <= 20 )); then mid=ccefaf; else mid=b2a24b; fi
    mp=$(jq -c --arg id "$mid" '[.[] | select(.ProfileId == $id)]' <<<"$profiles")
    [[ $(jq length <<<"$mp") -ge 1 ]] || die "Master profile '$mid' not found in $key_path"
    reason="Day of month: $day"
fi
mp=$(jq -c '.[0]' <<<"$mp")
m_id=$(jq -r .ProfileId <<<"$mp") m_name=$(jq -r .Name <<<"$mp") m_key=$(jq -r .ApiKey <<<"$mp")

# nd METHOD KEY PATH [JSON]  -> body on stdout; API key passed via stdin header, not argv.
nd() {
    local method=$1 key=$2 path=$3 body=${4:-}
    local args=(-sS --fail-with-body --max-time 60 -X "$method" -H @-)
    [[ -n $body ]] && args+=(-H 'Content-Type: application/json' --data-binary "$body")
    curl "${args[@]}" "$API/$path" <<<"X-Api-Key: $key"
}

say "$C_MAGENTA" "==> $reason -> Active master: $m_id ($m_name)"
info "==> Fetching master configuration from profile $m_id..."
src=$(nd GET "$m_key" "$m_id" | jq -c .data)

payload=$(jq -c '
def ids: (. // []) | map({id});
def act: (. // []) | map({id, active});
{
  security: (.security | {threatIntelligenceFeeds, aiThreatDetection, googleSafeBrowsing, cryptojacking,
      dnsRebinding, idnHomographs, typosquatting, dga, nrd, freeHostingDomains, ddns, tunnelingEndpoints,
      dataDropServices, residentialHosting, untrustedCertificates, fastFluxNetworks, dnsDataExfiltration,
      dnsPayloadDelivery, decentralizedWebGateways, highRiskTlds, parking, csam} + {tlds: (.tlds | ids)}),
  privacy: (.privacy | {disguisedTrackers, allowAffiliate, blocklists: (.blocklists | ids), natives: (.natives | ids)}),
  parentalControl: (.parentalControl | {safeSearch, youtubeRestrictedMode, blockBypass,
      services: (.services | act), categories: (.categories | act)}),
  settings: (.settings | {logs, blockPage, performance, web3, bav}),
  denylist: (.denylist | act),
  allowlist: (.allowlist | act)
}' <<<"$src")
master_rw=$(jq -c '.rewrites // []' <<<"$src")
n_rw=$(jq length <<<"$master_rw")

while IFS=$'\t' read -r t_id t_key; do
    say "$C_YELLOW" "==> Pushing config to target $t_id..."
    if upd=$(nd PATCH "$t_key" "$t_id" "$payload" 2>&1); then
        errs=$(jq -r '(.errors // []) | map(if (.detail // "") != "" then "\(.code): \(.detail)" else .code end) | join(", ")' <<<"$upd" 2>/dev/null || true)
        if [[ -n $errs ]]; then err "  [FAIL] NextDNS error on $t_id: $errs"
        else ok "  [OK] Successfully updated profile settings for $t_id!"; fi
    else
        err "  [FAIL] Failed updating settings on $t_id: $upd"
    fi

    if ! (
        set -e
        trw=$(nd GET "$t_key" "$t_id/rewrites" | jq -c '.data // []')
        # Delete target rewrites that aren't in master (or are duplicates); emit keys kept.
        declare -A kept=()
        while IFS=$'\t' read -r id k in_master; do
            if [[ $in_master == true && -z ${kept[$k]:-} ]]; then kept[$k]=1
            else nd DELETE "$t_key" "$t_id/rewrites/$id" >/dev/null; fi
        done < <(jq -r --argjson m "$master_rw" '
            ($m | map("\(.name)|\(.content)" | ascii_downcase)) as $mk
            | .[] | ("\(.name)|\(.content)" | ascii_downcase) as $k
            | [.id, $k, ($k | IN($mk[]))] | @tsv' <<<"$trw")
        while IFS=$'\t' read -r k body; do
            [[ -n ${kept[$k]:-} ]] && continue
            nd POST "$t_key" "$t_id/rewrites" "$body" >/dev/null
            kept[$k]=1
        done < <(jq -r '.[] | [("\(.name)|\(.content)" | ascii_downcase), ({name, content} | tojson)] | @tsv' <<<"$master_rw")
    ); then
        err "  [FAIL] Failed syncing rewrites on $t_id"
    else
        ok "  [OK] Successfully synced rewrites for $t_id ($n_rw rule(s))!"
    fi
done < <(jq -r --arg id "$m_id" '.[] | select(.ProfileId != $id) | [.ProfileId, .ApiKey] | @tsv' <<<"$profiles")

info "==> Synchronization complete!"
