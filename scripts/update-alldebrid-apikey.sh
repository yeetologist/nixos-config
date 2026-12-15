#!/usr/bin/env bash
# Universally updates AllDebrid API keys across local and remote configs (Linux port):
# 0. alldebrid_key.txt (single source of truth)
# 1. rclone.conf ([alldebrid_1])
# 2. Remote router (ssh alias "router"): /root/scripts/update_apikey.sh
# 3. ScriptCat userscript master file + clipboard
# JDownloader 2 is Windows-only and not handled here.
# Usage: update-alldebrid-apikey.sh [KEY_A] [KEY_B] [--check] [--skip-validation] [--skip-remote]
#        [--skip-local] [--force] [--no-backup] [-w|--what-if] [--remote-host H]
#        [--scriptcat-account A|B] [--skip-scriptcat] [--open-scriptcat]
#        [--skip-stream-drive] [--skip-update-account]
set -euo pipefail
BIN_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=lib/common.sh
. "$BIN_DIR/lib/common.sh"
need curl jq

usage() {
    cat <<'EOF'
Universally updates AllDebrid API keys across local and remote configs:
  0. alldebrid_key.txt (single source of truth)
  1. rclone.conf ([alldebrid_1])
  2. Remote router (ssh alias "router"): /root/scripts/update_apikey.sh
  3. ScriptCat userscript master file + clipboard
Usage: update-alldebrid-apikey [KEY_A] [KEY_B] [--check] [--skip-validation] [--skip-remote]
       [--skip-local] [--force] [--no-backup] [-w|--what-if] [--remote-host H]
       [--scriptcat-account A|B] [--skip-scriptcat] [--open-scriptcat]
       [--skip-stream-drive] [--skip-update-account]
EOF
}

check=0 skip_val=0 skip_remote=0 skip_local=0 force=0 no_backup=0 what_if=0
remote_host=router sc_account='' skip_sc=0 open_sc=0 skip_sd=0 skip_ua=0
pos=()
while (( $# )); do
    case $1 in
        --check) check=1 ;;
        --skip-validation) skip_val=1 ;;
        --skip-remote) skip_remote=1 ;;
        --skip-local) skip_local=1 ;;
        --force) force=1 ;;
        --no-backup) no_backup=1 ;;
        -w|--what-if) what_if=1 ;;
        --remote-host) remote_host=$2; shift ;;
        --scriptcat-account) sc_account=$2; shift ;;
        --skip-scriptcat) skip_sc=1 ;;
        --open-scriptcat) open_sc=1 ;;
        --skip-stream-drive) skip_sd=1 ;;
        --skip-update-account) skip_ua=1 ;;
        --jdownloader-account|--skip-jdownloader|--restart-jdownloader)
            warn "Ignoring $1: JDownloader is Windows-only."; [[ $1 == --jdownloader-account ]] && shift ;;
        -h|--help) usage; exit 0 ;;
        -*) die "Unknown option: $1" ;;
        *) pos+=("$1") ;;
    esac
    shift
done
trim() { local s=$1; s="${s#"${s%%[![:space:]]*}"}"; printf '%s' "${s%"${s##*[![:space:]]}"}"; }
new_a=$(trim "${pos[0]:-}") new_b=$(trim "${pos[1]:-}")

key_file=$BIN_DATA_DIR/alldebrid_key.txt
rclone_conf=$HOME/.config/rclone/rclone.conf
userscript=$BIN_DATA_DIR/AllDebrid-Unified-Uploader.user.js
sc_ext_id=ndcooeababalnlpkfedmmbbbgkljhpjf
sc_script_id=51a91906-90d5-4cbe-aff2-f6eff2b80c46

mask() { # matches the nu version: first 6 ... last 3
    local k; k=$(trim "${1:-}")
    if [[ -z $k ]]; then printf '<None>'; elif (( ${#k} <= 8 )); then printf '%s' "$k"
    else printf '%s...%s' "${k:0:6}" "${k: -3}"; fi
}
norm_acct() { case ${1^^} in 1|A) echo A ;; 2|B) echo B ;; *) echo "${2:-A}" ;; esac; }
acct_label() { # key a b
    if [[ -z $1 ]]; then echo Unset; elif [[ $1 == "$2" ]]; then echo "Account A"
    elif [[ $1 == "$3" ]]; then echo "Account B"; else echo Custom; fi
}
resolve_acct() { if [[ -n $1 && $1 == "$3" && $1 != "$2" ]]; then echo B; else echo "${4:-A}"; fi; }

backup_file() { # keep only the newest .bak besides the fresh one
    local p=$1 dir base
    [[ -f $p ]] || return 0
    cp -f -- "$p" "$p.$(date +%y%m%d-%H%M%S).bak"
    dir=$(dirname -- "$p") base=$(basename -- "$p")
    find "$dir" -maxdepth 1 -type f -name "$base.*.bak" -printf '%T@\t%p\n' | sort -rn | tail -n +2 | cut -f2- \
        | while IFS= read -r old; do rm -f -- "$old"; done
}
write_atomic() { # path  (content on stdin)
    local real; real=$(readlink -f -- "$1")
    cat > "$real.tmp" && mv -f -- "$real.tmp" "$real"
}
remote() { # cmd -> sets R_RC R_OUT R_ERR
    local errf; errf=$(mktemp)
    R_RC=0; R_OUT=$(ssh -o BatchMode=yes -o ConnectTimeout=10 "$remote_host" "$1" 2>"$errf" </dev/null) || R_RC=$?
    R_ERR=$(<"$errf"); rm -f "$errf"
    R_OUT=$(trim "$R_OUT") R_ERR=$(trim "$R_ERR")
    (( R_RC == 0 )) || [[ -n $R_ERR ]] || R_ERR=$R_OUT
}
test_key() { # key -> sets V_OK V_MSG
    V_OK=0 V_MSG=''
    if [[ -z $1 ]]; then V_MSG="Empty API Key"; return; fi
    local res
    if ! res=$(curl -sS --max-time 10 -H @- 'https://api.alldebrid.com/v4/user?agent=UniversalApiKeyManager' 2>&1 \
            <<<"Authorization: Bearer $1"); then V_MSG=$res; return; fi
    if [[ $(jq -r '.status // empty' <<<"$res" 2>/dev/null) == success ]]; then
        V_OK=1
        V_MSG=$(jq -r '.data.user | "Valid (User: \(.username), Premium: \(.isPremium), Expires: \(
            if (.premiumUntil // 0) > 0 then (.premiumUntil | localtime | strftime("%Y-%m-%d %H:%M")) else "Never" end))"' <<<"$res")
    else
        V_MSG=$(jq -r '.error.message // "Unknown API error"' <<<"$res" 2>/dev/null || echo "Unknown API error")
    fi
}
set_clipboard() {
    if [[ -n ${WAYLAND_DISPLAY:-} ]] && have wl-copy; then printf '%s' "$1" | wl-copy
    elif have xclip; then printf '%s' "$1" | xclip -selection clipboard
    elif have xsel; then printf '%s' "$1" | xsel --clipboard --input
    else return 1; fi
}

line="${C_DIM}==========================================================${C_RESET}"
printf '%s\n%s       AllDebrid API Key Universal Manager               %s\n%s\n' "$line" "$C_CYAN" "$C_RESET" "$line"
printf '\n'; info "[*] Scanning current configuration across all targets..."

# 0. alldebrid_key.txt
kf_a='' kf_b='' raw=()
if [[ -f $key_file ]]; then
    while IFS= read -r l || [[ -n $l ]]; do
        l=$(trim "${l%$'\r'}")
        [[ -z $l || $l == \#* ]] && continue
        if [[ $l =~ ^(ACCOUNT_?|KEY_?)?([ABab12])[[:space:]]*=[[:space:]]*([A-Za-z0-9]+) ]]; then
            case ${BASH_REMATCH[2]^^} in A|1) kf_a=${BASH_REMATCH[3]} ;; *) kf_b=${BASH_REMATCH[3]} ;; esac
        elif [[ $l =~ ^[A-Za-z0-9]{20}$ ]]; then raw+=("$l"); fi
    done < "$key_file"
    [[ -z $kf_a && ${#raw[@]} -ge 1 ]] && kf_a=${raw[0]}
    [[ -z $kf_b && ${#raw[@]} -ge 2 ]] && kf_b=${raw[1]}
fi

# 1. rclone.conf: user= inside [alldebrid_1]
rc_a=''
if [[ -f $rclone_conf ]]; then
    rc_a=$(awk '/^\[/{ s = ($0 ~ /^\[[[:space:]]*alldebrid_1[[:space:]]*\]/) ; next }
        s && /^[[:space:]]*user[[:space:]]*=/ { sub(/^[[:space:]]*user[[:space:]]*=[[:space:]]*/, ""); sub(/[[:space:]\r]+$/, ""); print; exit }' "$rclone_conf")
fi

# 2. Remote router
rm_a='' rm_b='' remote_failed=0
if (( ! skip_remote )); then
    remote "grep '^API_KEY_' /root/scripts/sync_alldebrid.sh"
    if (( R_RC == 0 )) && [[ -n $R_OUT ]]; then
        [[ $R_OUT =~ API_KEY_A=\"([^\"]+)\" ]] && rm_a=${BASH_REMATCH[1]}
        [[ $R_OUT =~ API_KEY_B=\"([^\"]+)\" ]] && rm_b=${BASH_REMATCH[1]}
    else
        remote_failed=1; warn "    [!] Remote read FAILED (ssh $remote_host): $R_ERR"
    fi
fi

# 3. Userscript
us_key=''
if (( ! skip_sc )) && [[ -f $userscript ]]; then
    us_key=$(sed -nE "s/^[[:space:]]*const[[:space:]]+DEFAULT_KEY[[:space:]]*=[[:space:]]*'([A-Za-z0-9]+)'.*/\1/p" "$userscript" | head -n1)
    [[ -n $us_key ]] || us_key=$(grep -oE "GM_getValue\([[:space:]]*['\"]AD_API_KEY['\"][[:space:]]*,[[:space:]]*['\"][A-Za-z0-9]+['\"]" "$userscript" \
        | head -n1 | sed -E "s/.*,[[:space:]]*['\"]([A-Za-z0-9]+)['\"]$/\1/" || true)
fi

first_set() { local v; for v in "$@"; do [[ -n $v ]] && { printf '%s' "$v"; return; }; done; }
cur_a=$(first_set "$kf_a" "$rc_a" "$rm_a" "$us_key")
cur_b=$(first_set "$kf_b" "$rm_b")

printf '\n'; say "$C_YELLOW" "Current API Keys Detected:"
echo "  [Account A (Account 1)] : $(mask "$cur_a")"
echo "  [Account B (Account 2)] : $(mask "$cur_b")"
printf '\n'; say "$C_YELLOW" "Target Locations:"
say "$C_GREEN" "  0. alldebrid_key.txt   : $key_file (Key A: $(mask "$kf_a"), Key B: $(mask "$kf_b")) [Single Source of Truth]"
echo "  1. rclone.conf         : $rclone_conf (alldebrid_1: $(mask "$rc_a"))"
if (( ! skip_remote )); then
    if (( remote_failed )); then err "  2. Remote Router (SSH) : $remote_host (READ FAILED - keys unknown)"
    else echo "  2. Remote Router (SSH) : $remote_host:/root/scripts/sync_alldebrid.sh (A: $(mask "$rm_a"), B: $(mask "$rm_b"))"; fi
fi
if (( ! skip_sc )); then
    if [[ -f $userscript ]]; then m=$(mask "$us_key"); else m="file not found"; fi
    echo "  3. ScriptCat           : $userscript (Master: $m, $(acct_label "$us_key" "$cur_a" "$cur_b"))"
fi

cur_sc=$(resolve_acct "$us_key" "$cur_a" "$cur_b" A)
target_sc=$cur_sc
[[ -n $sc_account ]] && target_sc=$(norm_acct "$sc_account" "$cur_sc")

if (( check )); then
    printf '\n'; info "[*] Validating current keys with AllDebrid API..."
    for acc in A B; do
        if [[ $acc == A ]]; then k=$cur_a; else k=$cur_b; fi
        [[ -n $k ]] || continue
        printf '  Testing Account %s (%s)... ' "$acc" "$(mask "$k")"
        test_key "$k"
        if (( V_OK )); then say "$C_GREEN" "OK: $V_MSG"; else say "$C_RED" "FAIL: $V_MSG"; fi
    done
    printf '\n'; say "$C_GRAY" "Check complete. To update, re-run without --check or pass parameters."
    exit 0
fi

if [[ -z $new_a && -z $new_b && -z $sc_account ]]; then
    printf '\n'; say "$C_GRAY" "----------------------------------------------------------"
    info "Enter new API key(s) below (press [Enter] to leave unchanged):"
    read -rp "New API Key for Account A (current: $(mask "$cur_a")): " in; new_a=$(trim "$in")
    read -rp "New API Key for Account B (current: $(mask "$cur_b")): " in; new_b=$(trim "$in")
    if (( ! skip_sc )); then
        printf '\n'; info "Choose Account (A or B) for single-account apps:"
        read -rp "Account for ScriptCat Userscript [A/B] (current: $cur_sc): " in; in=$(trim "$in")
        [[ -n $in ]] && target_sc=$(norm_acct "$in" "$cur_sc")
    fi
    if [[ -z $new_a && -z $new_b && $target_sc == "$cur_sc" ]]; then
        printf '\n'; say "$C_YELLOW" "No changes requested. No files were modified."; exit 0
    fi
fi

if (( ! skip_val )); then
    printf '\n'; info "[*] Validating new keys with AllDebrid API..."
    for acc in A B; do
        if [[ $acc == A ]]; then k=$new_a; else k=$new_b; fi
        [[ -n $k ]] || continue
        printf '  Validating Account %s (%s)... ' "$acc" "$k"
        test_key "$k"
        if (( V_OK )); then say "$C_GREEN" "OK: $V_MSG"
        else
            say "$C_RED" "FAIL: $V_MSG"
            if (( ! force )); then
                read -rp "  Account $acc key appears invalid. Proceed anyway? (y/N): " c
                [[ ${c,,} == y* ]] || { say "$C_YELLOW" "Aborted."; exit 0; }
            fi
        fi
    done
fi

# Keys are interpolated into ssh/sed below; only accept plain alphanumerics.
for k in "$new_a" "$new_b"; do
    [[ -z $k || $k =~ ^[A-Za-z0-9]{16,64}$ ]] || die "Refusing to use malformed API key (expected 16-64 alphanumerics)."
done

printf '\n'; info "[*] Applying updates..."
eff_a=${new_a:-$cur_a} eff_b=${new_b:-$cur_b}
if [[ $target_sc == B ]]; then target_sc_key=$eff_b; else target_sc_key=$eff_a; fi
status() { if (( what_if )); then echo WhatIf; else echo Updated; fi; }
summary=()
add() { summary+=("$1"$'\t'"$2"$'\t'"$3"$'\t'"$4"$'\t'"$5"); }

if (( ! skip_local )) && [[ -n $new_a || -n $new_b ]]; then
    # 0. key file
    if [[ $kf_a == "$eff_a" && $kf_b == "$eff_b" ]]; then
        say "$C_GRAY" "  = alldebrid_key.txt already up to date, skipped."
    else
        if (( ! what_if )); then
            (( no_backup )) || backup_file "$key_file"
            printf '# AllDebrid API Keys (Single Source of Truth)\nACCOUNT_A=%s\nACCOUNT_B=%s\n' "$eff_a" "$eff_b" \
                | (umask 077; write_atomic "$key_file")
            ok "  Updated: $key_file"
        fi
        add alldebrid_key.txt "Both Accounts" "$(mask "$kf_a") / $(mask "$kf_b")" "$(mask "$eff_a") / $(mask "$eff_b")" "$(status)"
    fi
    # 1. rclone.conf
    if [[ -f $rclone_conf ]]; then
        if [[ -n $new_a && $rc_a != "$new_a" ]]; then
            updated=$(awk -v k="$new_a" '
                /^\[/ { s = ($0 ~ /^\[[[:space:]]*alldebrid_1[[:space:]]*\]/) }
                s && !done && /^[[:space:]]*user[[:space:]]*=/ { match($0, /^[[:space:]]*user[[:space:]]*=[[:space:]]*/); cr = ($0 ~ /\r$/) ? "\r" : ""
                    $0 = substr($0, 1, RLENGTH) k cr; done = 1 }
                { print } END { exit !done }' "$rclone_conf") && {
                if (( ! what_if )); then
                    (( no_backup )) || backup_file "$rclone_conf"
                    printf '%s\n' "$updated" | write_atomic "$rclone_conf"
                    ok "  Updated: $rclone_conf"
                fi
                add "rclone.conf [alldebrid_1]" "Account A" "$(mask "$rc_a")" "$(mask "$new_a")" "$(status)"
            }
        fi
    else
        err "  File not found: $rclone_conf"
    fi
fi

# 2. Remote router
if (( ! skip_remote )) && [[ -n $new_a || -n $new_b ]]; then
    if ! [[ ( -n $new_a && $rm_a != "$new_a" ) || ( -n $new_b && $rm_b != "$new_b" ) ]]; then
        say "$C_GRAY" "  = Remote router keys already up to date, skipped."
    elif (( what_if )); then
        [[ -n $new_a ]] && add "Router ($remote_host)" "Account A" "$(mask "$rm_a")" "$(mask "$new_a")" WhatIf
        [[ -n $new_b ]] && add "Router ($remote_host)" "Account B" "$(mask "$rm_b")" "$(mask "$new_b")" WhatIf
    else
        info "  [*] Connecting to remote router ($remote_host)..."
        remote "/root/scripts/update_apikey.sh '$new_a' '$new_b' </dev/null"; up_rc=$R_RC up_err=$R_ERR
        remote "grep '^API_KEY_' /root/scripts/sync_alldebrid.sh"
        ok_a=true ok_b=true
        [[ -z $new_a || $R_OUT == *"API_KEY_A=\"$new_a\""* ]] || ok_a=false
        [[ -z $new_b || $R_OUT == *"API_KEY_B=\"$new_b\""* ]] || ok_b=false
        if (( up_rc == 0 )) && $ok_a && $ok_b; then
            ok "  Updated remote router script: /root/scripts/sync_alldebrid.sh (verified)"
            [[ -n $new_a ]] && add "Router ($remote_host)" "Account A" "$(mask "$rm_a")" "$(mask "$new_a")" Updated
            [[ -n $new_b ]] && add "Router ($remote_host)" "Account B" "$(mask "$rm_b")" "$(mask "$new_b")" Updated
        else
            err "  Remote update FAILED (exit $up_rc, A ok=$ok_a, B ok=$ok_b): $up_err"
        fi
    fi
fi

# 3. Userscript + clipboard
if (( ! skip_local && ! skip_sc )) && [[ -n $target_sc_key ]]; then
    if [[ $us_key != "$target_sc_key" || -n $sc_account || ( $target_sc == A && -n $new_a ) || ( $target_sc == B && -n $new_b ) ]]; then
        editor_url="chrome-extension://$sc_ext_id/src/options.html#/script/editor/$sc_script_id"
        if (( ! what_if )); then
            if [[ -f $userscript ]]; then
                (( no_backup )) || backup_file "$userscript"
                sed -E -e "s/const[[:space:]]+DEFAULT_KEY[[:space:]]*=[[:space:]]*'[^']*'/const DEFAULT_KEY = '$target_sc_key'/" \
                       -e "s/GM_getValue\([[:space:]]*(['\"])AD_API_KEY\1[[:space:]]*,[[:space:]]*(['\"])[^'\"]*\2\)/GM_getValue(\1AD_API_KEY\1, \2$target_sc_key\2)/" \
                       "$userscript" | write_atomic "$userscript"
                ok "  Updated userscript master: $userscript (Account $target_sc)"
            else
                warn "  Userscript not found: $userscript (browser key must be pasted manually)"
            fi
            if set_clipboard "$target_sc_key"; then ok "  Copied Account $target_sc API key to clipboard."
            else warn "  No clipboard tool (wl-copy/xclip/xsel) found; key not copied."; fi
            info "  ScriptCat Editor: $editor_url"
            (( open_sc )) && { setsid -f xdg-open "$editor_url" >/dev/null 2>&1 || true; }
        fi
        if (( what_if )); then st=WhatIf; elif [[ -f $userscript ]]; then st=Updated; else st="Clipboard only"; fi
        add "ScriptCat / Userscript" "Account $target_sc" "$(mask "$us_key")" "$(mask "$target_sc_key")" "$st"
    fi
fi

printf '\n%s\n%s                 Update Summary                           %s\n%s\n' "$line" "$C_CYAN" "$C_RESET" "$line"
if (( ${#summary[@]} == 0 )); then say "$C_YELLOW" "No files were modified."; exit 0; fi
{ printf 'Target\tKey\tOld\tNew\tStatus\n'; printf '%s\n' "${summary[@]}"; } | column -t -s $'\t'
updated=0
for r in "${summary[@]}"; do [[ ${r##*$'\t'} == Updated ]] && updated=$((updated + 1)); done
if (( what_if )); then info "WhatIf: nothing was written. Re-run without --what-if to apply."; exit 0
elif (( updated )); then ok "All requested API keys were successfully synchronized!"
else say "$C_YELLOW" "No target was actually updated."; exit 0; fi

if (( ! skip_sd )); then
    printf '\n'; info "[*] Restarting AllDebrid rclone mounts..."
    systemctl --user restart rclone-alldebrid_1 || warn "  systemctl restart failed"
fi
if (( ! skip_ua )) && have sync-account; then
    printf '\n'; info "[*] Executing account sync script (sync-account)..."
    sync-account
fi
