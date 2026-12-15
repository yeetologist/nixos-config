#!/usr/bin/env bash
# Interactive yt-dlp downloader with quality selection, playlist subfolders, and completion prompt.
# Usage: save-yt-video.sh [url] [-q|--quality PRESET] [-t|--timeout-seconds N] [-- extra yt-dlp args]
#   PRESET: 1/best, 2/1440, 3/1080, 4/720, 5/480, 6/audio, 7/list, or a format ID like 308+251
#   Unknown options are forwarded to yt-dlp as well.
set -euo pipefail
BIN_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=lib/common.sh
. "$BIN_DIR/lib/common.sh"
need yt-dlp

usage() {
    cat <<'EOF'
Interactive yt-dlp downloader with quality selection, playlist subfolders, and completion prompt.
Usage: save-yt-video [url] [-q|--quality PRESET] [-t|--timeout-seconds N] [-- extra yt-dlp args]
  PRESET: 1/best, 2/1440, 3/1080, 4/720, 5/480, 6/audio, 7/list, or a format ID like 308+251
  Unknown options are forwarded to yt-dlp as well.
EOF
}

url='' quality='' timeout=10 extra=()
while (( $# )); do
    case $1 in
        -q|--quality) quality=$2; shift ;;
        -t|--timeout-seconds) timeout=$2; shift ;;
        -h|--help) usage; exit 0 ;;
        --) shift; extra+=("$@"); break ;;
        -*) extra+=("$1") ;;
        *) if [[ -z $url ]]; then url=$1; else extra+=("$1"); fi ;;
    esac
    shift
done

get_clipboard() {
    if [[ -n ${WAYLAND_DISPLAY:-} ]] && have wl-paste; then wl-paste --no-newline 2>/dev/null
    elif have xclip; then xclip -selection clipboard -o 2>/dev/null
    elif have xsel; then xsel --clipboard --output 2>/dev/null
    fi
}
trim() { local s=$1; s="${s#"${s%%[![:space:]]*}"}"; printf '%s' "${s%"${s##*[![:space:]]}"}"; }
shopt -s nocasematch

# 1. Resolve URL
url=$(trim "$url")
if [[ -z $url ]]; then
    clip=$(trim "$(get_clipboard || true)")
    if [[ $clip =~ ^https?:// ]]; then
        printf '%sDetected URL in clipboard: %s%s%s\n' "$C_CYAN" "$C_YELLOW" "$clip" "$C_RESET"
        read -rp "Use clipboard URL? ([Y]/n or paste other URL): " resp; resp=$(trim "$resp")
        if [[ -z $resp || $resp =~ ^(y|yes)$ ]]; then url=$clip
        elif [[ $resp =~ ^https?:// ]]; then url=$resp; fi
    fi
fi
while [[ -z $url ]]; do read -rp "Enter Video or Playlist URL: " url; url=$(trim "$url"); done

# 2. Playlist detection & output template
base_dir=/data/dl/Video/Jd/yt
is_playlist=0 playlist_args=()
if [[ $url =~ ([?\&]list=|/playlist([^[:alnum:]_]|$)) ]]; then
    if [[ $url =~ [?\&]v= ]]; then
        printf '\n%sNotice: %sThis link contains both a video and a playlist.\n' "$C_YELLOW" "$C_RESET"
        read -rp "Download: [P] Entire Playlist (into subfolder) | [S] Single Video only? (Default: S): " p
        if [[ $(trim "$p") =~ ^(p|playlist)$ ]]; then is_playlist=1 playlist_args=(--yes-playlist)
        else playlist_args=(--no-playlist); fi
    else
        is_playlist=1 playlist_args=(--yes-playlist)
    fi
fi
if (( is_playlist )); then
    say "$C_CYAN" "Mode: ${C_MAGENTA}Playlist (will create a subfolder under $base_dir)"
    template="$base_dir/%(playlist_title)s/%(playlist_index)02d - %(title)s[%(id)s].%(ext)s"
else
    template="$base_dir/%(title)s[%(id)s].%(ext)s"
fi

# 3. Quality selection
choice=$(trim "$quality")
if [[ -z $choice ]]; then
    line="${C_GRAY}========================================${C_RESET}"
    printf '\n%s\n%s       Select Download Quality          %s\n%s\n' "$line" "$C_CYAN" "$C_RESET" "$line"
    say "$C_GREEN" " [1] Maximum / Best Quality (4K/1440p/1080p) [Default]"
    printf ' [2] 1440p (2K)\n [3] 1080p (Full HD)\n [4] 720p  (HD)\n [5] 480p  (SD)\n'
    say "$C_YELLOW" " [6] Audio Only (Best Audio)"
    say "$C_MAGENTA" " [7] List all formats (yt-dlp -F) & pick format ID"
    printf '%s\n' "$line"
    read -rp "Choose quality [1-7] (Default: 1): " choice; choice=$(trim "$choice"); choice=${choice:-1}
fi

sort_args=(-S 'res,vcodec:av01,vcodec:vp9')
best=(-f 'bestvideo+bestaudio/best' "${sort_args[@]}")
cap() { format_args=(-f "bestvideo[height<=?$1]+bestaudio/best" "${sort_args[@]}"); }
case $choice in
    1|best|max) format_args=("${best[@]}") ;;
    2|1440|2k) cap 1440 ;;
    3|1080|fhd) cap 1080 ;;
    4|720|hd) cap 720 ;;
    5|480|sd) cap 480 ;;
    6|audio|mp3|m4a) format_args=(-f 'bestaudio/best' -x) ;;
    7)
        printf '\n'; info "Fetching available formats..."
        yt-dlp -F "$url" || true
        printf '\n'; read -rp "Enter Format ID to download (e.g. 308+251 or 18): " custom; custom=$(trim "$custom")
        if [[ -n $custom ]]; then format_args=(-f "$custom")
        else warn "No format ID specified. Falling back to Best Quality."; format_args=("${best[@]}"); fi ;;
    *) if [[ $choice =~ ^[0-9]+(\+[0-9]+)?$ ]]; then format_args=(-f "$choice"); else format_args=("${best[@]}"); fi ;;
esac

# 4-5. Run yt-dlp, recording final file paths
log=$(mktemp -t ytdl-log.XXXXXX)
stamp=$(mktemp -t ytdl-stamp.XXXXXX); touch -d '-5 seconds' "$stamp"; trap 'rm -f "$log" "$stamp"' EXIT
valid='mkv|mp4|webm|avi|mov|flv|mp3|m4a|opus'
printf '\n'; ok "Starting download with yt-dlp..."
rc=0
yt-dlp -o "$template" "${format_args[@]}" "${playlist_args[@]}" \
    --print-to-file after_move:filepath "$log" "${extra[@]}" "$url" || rc=$?

# 6. Resolve output files & target folder
downloaded=()
while IFS= read -r p; do
    [[ -f $p && ${p##*.} =~ ^($valid)$ ]] && downloaded+=("$p")
done < "$log"
if (( ${#downloaded[@]} == 0 )) && [[ -d $base_dir ]]; then
    mapfile -t downloaded < <(find "$base_dir" -type f -newer "$stamp" -regextype posix-extended \
        -iregex ".*\.($valid)" -printf '%T@\t%p\n' | sort -rn | cut -f2-)
fi
first=${downloaded[0]:-}
target=$base_dir
if [[ -n $first ]]; then
    parent=$(dirname -- "$first")
    [[ $parent == "$base_dir"/* ]] && target=$parent
fi

# 7. Completion prompt with auto-dismiss
if (( rc != 0 )); then printf '\n'; err "Download exited with error code $rc"; exit "$rc"; fi
line="${C_GRAY}========================================${C_RESET}"
printf '\n%s\n%s          Download Complete!            %s\n%s\n' "$line" "$C_GREEN" "$C_RESET" "$line"
if (( is_playlist || ${#downloaded[@]} > 1 )); then
    printf '%s Downloaded: %s%d file(s)%s\n' "$C_CYAN" "$C_YELLOW" "${#downloaded[@]}" "$C_RESET"
    printf '%s Folder:     %s%s%s\n' "$C_CYAN" "$C_YELLOW" "${target##*/}" "$C_RESET"
    printf ' [F] Open Playlist Folder\n [V] Open First Video in mpv\n'
else
    [[ -n $first ]] && printf '%s File: %s%s%s\n' "$C_CYAN" "$C_YELLOW" "${first##*/}" "$C_RESET"
    printf ' [V] Open Video in mpv\n [F] Open Folder\n'
fi
say "$C_GRAY" " [D / Wait ${timeout}s] Dismiss"
say "$C_GRAY" "----------------------------------------"

k=''
read -rsn1 -t "$timeout" -p "Action [V] Video  [F] Folder  [D] Dismiss " k || true
printf '\n'
open_detached() { setsid -f "$@" >/dev/null 2>&1 </dev/null; }
case $k in
    v)
        if [[ -n $first && -f $first ]]; then
            ok "Opening video: ${first##*/}..."
            if have mpv; then open_detached mpv -- "$first"; else open_detached xdg-open "$first"; fi
        elif [[ -d $target ]]; then
            warn "Video path could not be resolved. Opening folder..."; open_detached xdg-open "$target"
        fi ;;
    f)
        ok "Opening folder..."
        if (( is_playlist )) && [[ -d $target ]]; then open_detached xdg-open "$target"
        elif [[ -n $first && -f $first ]]; then open_detached xdg-open "$(dirname -- "$first")"
        elif [[ -d $target ]]; then open_detached xdg-open "$target"; fi ;;
    *) say "$C_GRAY" "Dismissed." ;;
esac
