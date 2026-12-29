"""Reconcile Noctalia's per-panel backlight_device override in settings.toml.

Usage:
  gpu-mode-sync-noctalia <auto | nvidia_wmi_ec_backlight | nvidia_0> [settings_path]

Runs as the target desktop user (via sudo/runuser wrapper or directly),
preserves all other TOML settings and formatting, skips no-op writes, and
validates the output with tomllib before atomically replacing settings.toml.
"""

import os
import re
import sys
import tempfile
import tomllib

CONNECTORS = ("eDP-1", "eDP-2")
HEADER_RE = re.compile(r"^\s*\[([^\[\]]+)\]\s*(?:#.*)?$")
KEY_RE = re.compile(r"^\s*backlight_device\s*=")


def parse_target_connector(header_body: str) -> str | None:
    parts = [p.strip().strip('"').strip("'") for p in header_body.split(".")]
    if (
        len(parts) == 3
        and parts[0] == "brightness"
        and parts[1] == "monitor"
        and parts[2] in CONNECTORS
    ):
        return parts[2]
    return None


def get_current(parsed: dict, conn: str) -> str | None:
    val = parsed.get("brightness", {}).get("monitor", {}).get(conn, {})
    if isinstance(val, dict):
        dev = val.get("backlight_device")
        return dev if isinstance(dev, str) else None
    return None


def rewrite_toml(old_text: str, want: str | None) -> str:
    lines = old_text.splitlines(keepends=True)
    # Split into (header_conn_or_None, header_line_or_None, body_lines)
    sections: list[tuple[str | None, str | None, list[str]]] = []
    cur_conn: str | None = None
    cur_header: str | None = None
    cur_body: list[str] = []

    for line in lines:
        m = HEADER_RE.match(line)
        if m:
            sections.append((cur_conn, cur_header, cur_body))
            cur_conn = parse_target_connector(m.group(1))
            cur_header = line
            cur_body = []
        else:
            cur_body.append(line)
    sections.append((cur_conn, cur_header, cur_body))

    seen: set[str] = set()
    out: list[str] = []

    for conn, header, body in sections:
        if conn is None:
            if header is not None:
                out.append(header)
            out.extend(body)
            continue

        seen.add(conn)
        cleaned = [ln for ln in body if not KEY_RE.match(ln)]
        if want is None:
            has_content = any(ln.strip() != "" for ln in cleaned)
            if has_content:
                if header is not None:
                    out.append(header)
                out.extend(cleaned)
        else:
            if header is not None:
                out.append(header)
            out.append(f'backlight_device = "{want}"\n')
            out.extend(cleaned)

    if want is not None:
        missing = [c for c in CONNECTORS if c not in seen]
        if missing:
            if out and not out[-1].endswith("\n"):
                out[-1] += "\n"
            for conn in missing:
                if out and out[-1].strip() != "":
                    out.append("\n")
                out.append(f"[brightness.monitor.{conn}]\n")
                out.append(f'backlight_device = "{want}"\n')

    return "".join(out)


def main() -> int:
    if len(sys.argv) not in (2, 3):
        print(
            "usage: gpu-mode-sync-noctalia <auto|nvidia_wmi_ec_backlight|nvidia_0> [path]",
            file=sys.stderr,
        )
        return 2

    mode = sys.argv[1]
    if mode == "auto":
        want = None
    elif mode in ("nvidia_wmi_ec_backlight", "nvidia_0"):
        want = mode
    else:
        print(f"gpu-mode-sync-noctalia: invalid mode '{mode}'", file=sys.stderr)
        return 2

    cfg = (
        sys.argv[2]
        if len(sys.argv) == 3
        else os.path.expanduser("~/.local/state/noctalia/settings.toml")
    )

    if not os.path.exists(cfg):
        if want is None:
            return 0
        old_text = ""
        old_mode = 0o644
        os.makedirs(os.path.dirname(cfg), exist_ok=True)
    else:
        with open(cfg, "r", encoding="utf-8") as f:
            old_text = f.read()
        old_mode = os.stat(cfg).st_mode & 0o777

    try:
        parsed = tomllib.loads(old_text)
    except tomllib.TOMLDecodeError as exc:
        print(
            f"gpu-mode-sync-noctalia: warning: {cfg} is not valid TOML ({exc}); skipping",
            file=sys.stderr,
        )
        return 0

    if all(get_current(parsed, c) == want for c in CONNECTORS):
        return 0

    new_text = rewrite_toml(old_text, want)
    try:
        new_parsed = tomllib.loads(new_text)
    except tomllib.TOMLDecodeError as exc:
        print(
            f"gpu-mode-sync-noctalia: refusing to write invalid TOML ({exc})",
            file=sys.stderr,
        )
        return 1

    for c in CONNECTORS:
        if get_current(new_parsed, c) != want:
            print(
                f"gpu-mode-sync-noctalia: post-check failed for {c}",
                file=sys.stderr,
            )
            return 1

    cfg_dir = os.path.dirname(cfg) or "."
    fd, tmp_path = tempfile.mkstemp(prefix=".settings.toml.", dir=cfg_dir)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(new_text)
        os.chmod(tmp_path, old_mode)
        os.replace(tmp_path, cfg)
    except Exception:
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)
        raise

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
