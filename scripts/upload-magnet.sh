#!/usr/bin/env bash
# AllDebrid magnet exporter and uploader.
# Incrementally exports magnets to alldebrid_magnets.txt and/or uploads magnets directly or from file.
# Usage: upload-magnet.sh [magnet...] [-u|--upload] [--upload-new-only] [--upload-only]
#                         [-d|--delay-seconds N] [-a|--account A|B|1|2] [--api-key KEY] [--key-file-path PATH]
set -euo pipefail
BIN_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=lib/common.sh
. "$BIN_DIR/lib/common.sh"
need curl jq

usage() {
    cat <<'EOF'
AllDebrid magnet exporter and uploader.
Incrementally exports magnets to alldebrid_magnets.txt and/or uploads magnets directly or from file.
Usage: upload-magnet [magnet...] [-u|--upload] [--upload-new-only] [--upload-only]
                     [-d|--delay-seconds N] [-a|--account A|B|1|2] [--api-key KEY] [--key-file-path PATH]
EOF
}

upload=0 new_only=0 upload_only=0 delay=3 account=A api_key='' key_file=''
magnets=()
while (( $# )); do
    case $1 in
        -u|--upload) upload=1 ;;
        --upload-new-only) new_only=1 ;;
        --upload-only) upload_only=1 ;;
        -d|--delay-seconds) delay=$2; shift ;;
        -a|--account) account=$2; shift ;;
        --api-key) api_key=$2; shift ;;
        --key-file-path) key_file=$2; shift ;;
        -h|--help) usage; exit 0 ;;
        -*) die "Unknown option: $1" ;;
        *) magnets+=("$1") ;;
    esac
    shift
done

key=$api_key
if [[ -z $key ]]; then
    ad_get_keys "$key_file"
    case ${account^^} in B|2) key=$AD_KEY_B ;; *) key=$AD_KEY_A ;; esac
fi
[[ -n $key ]] || die "API key for Account $account could not be found."

output_file="$BIN_DATA_DIR/alldebrid_magnets.txt"
new_magnets=()

# Step 1: Export
if (( ! upload_only )) && (( ${#magnets[@]} == 0 )); then
    info "Fetching uploaded magnets from AllDebrid (Account $account)..."
    res=$(ad_get "$key" "$AD_STATUS_URL" || true)
    if [[ $(jq -r '.status // empty' <<<"$res" 2>/dev/null) == success ]]; then
        declare -A existing=()
        if [[ -f $output_file ]]; then
            while IFS= read -r line || [[ -n $line ]]; do
                line=${line%$'\r'}; line="${line#"${line%%[![:space:]]*}"}"; line="${line%"${line##*[![:space:]]}"}"
                [[ -z $line ]] && continue
                if [[ $line =~ urn:btih:([a-zA-Z0-9]+) ]]; then existing[${BASH_REMATCH[1],,}]=1
                else existing[${line,,}]=1; fi
            done < "$output_file"
        fi
        while IFS=$'\t' read -r h uri; do
            [[ -z $h || -n ${existing[$h]:-} ]] && continue
            new_magnets+=("$uri"); existing[$h]=1
        done < <(jq -r '.data.magnets // [] | sort_by(.completionDate // 0)[]
            | select((.hash // "") != "")
            | [(.hash | ascii_downcase), "magnet:?xt=urn:btih:\(.hash)&dn=\(.filename | @uri)"] | @tsv' <<<"$res")
        if (( ${#new_magnets[@]} )); then
            printf '%s\n' "${new_magnets[@]}" >> "$output_file"
            ok "Added ${#new_magnets[@]} new magnet link(s) to '$output_file' (Total preserved: ${#existing[@]})!"
        else
            say "$C_YELLOW" "No new magnets to add. All magnets already exist in '$output_file' (Total preserved: ${#existing[@]})."
        fi
    else
        err "Error fetching magnets: $(jq -r '.error.message // "unknown"' <<<"$res" 2>/dev/null || echo unknown)"
        (( upload || new_only )) || exit 0
    fi
fi

# Step 2: Upload
(( upload || new_only || upload_only || ${#magnets[@]} )) || exit 0
printf '\n'; info "Starting upload process (Account $account)..."
if (( ${#magnets[@]} )); then
    to_upload=("${magnets[@]}")
elif (( new_only )); then
    say "$C_GRAY" "Targeting only newly found magnets for upload."
    to_upload=("${new_magnets[@]}")
elif [[ ! -f $output_file ]]; then
    err "Error: '$output_file' not found."; exit 0
else
    mapfile -t to_upload < <(sed 's/\r$//; s/^[[:space:]]*//; s/[[:space:]]*$//; /^$/d' "$output_file")
fi
if (( ${#to_upload[@]} == 0 )); then say "$C_YELLOW" "No magnets to upload."; exit 0; fi

total=${#to_upload[@]}
ok "Found $total magnet link(s) to upload."; echo
for i in "${!to_upload[@]}"; do
    idx=$((i + 1))
    echo "--------------------------------------------------"
    info "[$idx/$total] Uploading magnet..."
    resp=$(ad_upload_magnet "$key" "${to_upload[i]}" || true)
    say "$C_GRAY" "Response:"
    printf '%s\n' "$resp"
    if (( idx < total && delay > 0 )); then
        printf '\n'; say "$C_GRAY" "Waiting $delay second(s)..."
        sleep "$delay"
    fi
done
printf '\n==================================================\n'
ok "Finished processing all magnets!"
