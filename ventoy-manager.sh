#!/usr/bin/env bash
# ventoy-manager - one-shot organizer / namer / icon-fetcher for Ventoy USB drives.
#
#   https://github.com/CDotNightHawk/ventoy-manager
#
# Usage:
#   ./ventoy-manager.sh [options]
#
# Drop this single file at the root of your Ventoy data partition and run it
# from there. It will:
#   - move ISOs into category subfolders (Linux/, Windows/, BSD/, ...)
#   - generate ventoy/ventoy.json with cleaned-up display names (menu_alias)
#     and a class assignment per image (menu_class) so each entry shows an
#     icon in the Ventoy boot menu
#   - install a theme at ventoy/themes/manager/ with per-distro icons
#
# Run with --help for the full option list.

set -Eeuo pipefail
shopt -s nullglob
LC_ALL=C.UTF-8 2>/dev/null || true

readonly VM_VERSION="0.1.0"
readonly VM_THEME_NAME="manager"
readonly VM_BACKUP_SUFFIX=".bak"

# Default upstream commit pinned for icon fetching.
# AdisonCavani/distro-grub-themes - icons live inside each <distro>.tar's icons/ subdir.
: "${VM_ICONS_REPO:=AdisonCavani/distro-grub-themes}"
: "${VM_ICONS_REF:=master}"
: "${VM_CACHE_DIR:=${XDG_CACHE_HOME:-$HOME/.cache}/ventoy-manager}"

# ---------------------------------------------------------------------------
# logging
# ---------------------------------------------------------------------------

if [[ -t 2 ]] && [[ -z "${NO_COLOR:-}" ]]; then
    readonly C_RED=$'\e[31m' C_GRN=$'\e[32m' C_YEL=$'\e[33m' C_BLU=$'\e[34m' C_DIM=$'\e[2m' C_RST=$'\e[0m'
else
    readonly C_RED='' C_GRN='' C_YEL='' C_BLU='' C_DIM='' C_RST=''
fi

vm_log()  { printf '%s[ventoy-manager]%s %s\n' "$C_BLU" "$C_RST" "$*" >&2; }
vm_info() { printf '%s[ventoy-manager]%s %s\n' "$C_GRN" "$C_RST" "$*" >&2; }
vm_warn() { printf '%s[ventoy-manager] WARN%s %s\n' "$C_YEL" "$C_RST" "$*" >&2; }
vm_err()  { printf '%s[ventoy-manager] ERROR%s %s\n' "$C_RED" "$C_RST" "$*" >&2; }
vm_dim()  { printf '%s%s%s\n' "$C_DIM" "$*" "$C_RST" >&2; }

vm_die() {
    vm_err "$*"
    exit 1
}

# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

usage() {
    cat <<EOF
ventoy-manager $VM_VERSION

USAGE:
    ventoy-manager.sh [OPTIONS]

OPTIONS:
    --root PATH         Path to the Ventoy data partition (default: script dir)
    --dry-run           Show planned changes, don't touch the disk
    --skip-organize     Don't move ISOs into category subfolders
    --skip-icons        Don't download or install icons / theme
    --skip-config       Don't (re)generate ventoy/ventoy.json
    --refresh-icons     Re-download icon pack even if cache exists
    --offline           Never try to fetch from the network
    --force             Run even if PATH does not look like a Ventoy drive
    --version           Print version and exit
    -h, --help          Show this help and exit

ENVIRONMENT:
    VM_ICONS_REPO       Override icon source GitHub repo (default: $VM_ICONS_REPO)
    VM_ICONS_REF        Icon source ref/SHA (default: $VM_ICONS_REF)
    VM_CACHE_DIR        Cache directory (default: \$XDG_CACHE_HOME/ventoy-manager)
    NO_COLOR            Disable colored output

EXAMPLES:
    # First run, organize + name + icons in-place on the drive
    ./ventoy-manager.sh

    # Preview only
    ./ventoy-manager.sh --dry-run

    # Just regenerate ventoy.json after manually adding an ISO
    ./ventoy-manager.sh --skip-organize --skip-icons

EOF
}

# Defaults
ROOT=""
DRY_RUN=0
SKIP_ORGANIZE=0
SKIP_ICONS=0
SKIP_CONFIG=0
REFRESH_ICONS=0
OFFLINE=0
FORCE=0

vm_parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --root)             ROOT="${2:-}"; shift 2 ;;
            --root=*)           ROOT="${1#*=}"; shift ;;
            --dry-run)          DRY_RUN=1; shift ;;
            --skip-organize)    SKIP_ORGANIZE=1; shift ;;
            --skip-icons)       SKIP_ICONS=1; shift ;;
            --skip-config)      SKIP_CONFIG=1; shift ;;
            --refresh-icons)    REFRESH_ICONS=1; shift ;;
            --offline)          OFFLINE=1; shift ;;
            --force)            FORCE=1; shift ;;
            --version)          echo "$VM_VERSION"; exit 0 ;;
            -h|--help)          usage; exit 0 ;;
            --)                 shift; break ;;
            *)                  vm_die "unknown argument: $1 (try --help)" ;;
        esac
    done
}

# ---------------------------------------------------------------------------
# distro / editions database loading
# ---------------------------------------------------------------------------
#
# At runtime VM_DISTRO_DB and VM_EDITIONS_DB hold the contents of the TSV
# files. When the script is bundled into a single deliverable, the build step
# inlines them into VM_DISTRO_DB_INLINE / VM_EDITIONS_DB_INLINE. While
# developing we read them off disk.

VM_DISTRO_DB=""
VM_EDITIONS_DB=""
VM_CLASS_ALIASES_DB=""
VM_SELF_DIR=""

vm_load_db() {
    VM_SELF_DIR="${BASH_SOURCE[0]%/*}"
    [[ "$VM_SELF_DIR" == "${BASH_SOURCE[0]}" ]] && VM_SELF_DIR="."
    VM_SELF_DIR="$(cd "$VM_SELF_DIR" && pwd)"

    if [[ -n "${VM_DISTRO_DB_INLINE:-}" ]]; then
        VM_DISTRO_DB="$VM_DISTRO_DB_INLINE"
    elif [[ -r "$VM_SELF_DIR/data/distros.tsv" ]]; then
        VM_DISTRO_DB="$(<"$VM_SELF_DIR/data/distros.tsv")"
    else
        vm_die "distro database not found (looked in \$VM_DISTRO_DB_INLINE and $VM_SELF_DIR/data/distros.tsv)"
    fi

    if [[ -n "${VM_EDITIONS_DB_INLINE:-}" ]]; then
        VM_EDITIONS_DB="$VM_EDITIONS_DB_INLINE"
    elif [[ -r "$VM_SELF_DIR/data/editions.tsv" ]]; then
        VM_EDITIONS_DB="$(<"$VM_SELF_DIR/data/editions.tsv")"
    else
        VM_EDITIONS_DB=""
    fi

    if [[ -n "${VM_CLASS_ALIASES_DB_INLINE:-}" ]]; then
        VM_CLASS_ALIASES_DB="$VM_CLASS_ALIASES_DB_INLINE"
    elif [[ -r "$VM_SELF_DIR/data/class-aliases.tsv" ]]; then
        VM_CLASS_ALIASES_DB="$(<"$VM_SELF_DIR/data/class-aliases.tsv")"
    else
        VM_CLASS_ALIASES_DB=""
    fi
}

vm_python_bin() {
    if command -v python3 >/dev/null 2>&1; then
        echo python3
    elif command -v python >/dev/null 2>&1; then
        echo python
    else
        return 1
    fi
}

VM_PY_HELPER_PATH=""

# Write the embedded python helper to a tempfile (once per process). We can't
# pipe it on stdin because some helper commands (plan, write-json) need stdin
# for their input data.
vm_py_helper_install() {
    [[ -n "$VM_PY_HELPER_PATH" && -f "$VM_PY_HELPER_PATH" ]] && return 0
    VM_PY_HELPER_PATH="$(mktemp -t ventoy-manager-helper.XXXXXX.py)"
    cat >"$VM_PY_HELPER_PATH" <<'PYHELPER'
"""Embedded helper for ventoy-manager."""
from __future__ import annotations

import json
import os
import re
import sys
import time
from typing import List, Optional, Tuple


def _parse_db(text: str) -> List[List[str]]:
    rows: List[List[str]] = []
    for line in text.splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        parts = line.split("\t")
        rows.append(parts)
    return rows


def _load_distros() -> List[Tuple[re.Pattern[str], str, str, str, str]]:
    out: List[Tuple[re.Pattern[str], str, str, str, str]] = []
    for row in _parse_db(os.environ.get("VM_DISTRO_DB", "")):
        if len(row) < 5:
            continue
        regex, display, category, klass, icon = (row + [""] * 5)[:5]
        try:
            pat = re.compile(regex, re.IGNORECASE)
        except re.error as exc:
            sys.stderr.write(f"ventoy-manager: bad regex {regex!r}: {exc}\n")
            continue
        out.append((pat, display, category, klass, icon))
    return out


def _load_editions() -> List[Tuple[re.Pattern[str], str]]:
    out: List[Tuple[re.Pattern[str], str]] = []
    for row in _parse_db(os.environ.get("VM_EDITIONS_DB", "")):
        if len(row) < 2:
            continue
        tok, label = row[0], row[1]
        try:
            pat = re.compile(rf"(?:^|[^a-z0-9])(?:{tok})(?:[^a-z0-9]|$)", re.IGNORECASE)
        except re.error:
            continue
        out.append((pat, label))
    return out


# Ordering by which a single edition wins when multiple match.
EDITION_PRIORITY = [
    "Server", "Workstation", "Desktop", "Netinst", "Minimal", "Education",
    "KDE", "GNOME", "Xfce", "Cinnamon", "MATE", "Budgie", "LXQt", "LXDE",
    "Sway", "i3", "Silverblue", "Kinoite", "Sericea",
    "Live", "DVD", "Core", "Enterprise", "Home", "Pro", "LTSC",
    "(arm64)", "(i386)", "(riscv64)",
]


def _format_display(template: str, m: re.Match[str], stem: str) -> str:
    out = template.replace("{stem}", stem)
    groups = m.groups()
    if "{ver}" in out:
        out = out.replace("{ver}", groups[0] if groups and groups[0] else "")
    for i, g in enumerate(groups, start=1):
        out = out.replace(f"{{ver{i}}}", g if g else "")
    out = re.sub(r"\{ver\d*\}", "", out)
    out = re.sub(r"\s+", " ", out).strip()
    return out


def match_one(name: str) -> Tuple[str, str, str, str]:
    """(display, category, class, icon)"""
    stem = re.sub(r"\.[^.]+$", "", name)
    distros = _load_distros()
    for pat, display_tpl, cat, klass, icon in distros:
        m = pat.match(name)
        if not m:
            continue
        display = _format_display(display_tpl, m, stem)
        return (display, cat, klass, icon)
    return (stem, "Other", "linux", "linux")


_RULE_HAS_EDITION_RE = re.compile(
    r"\b(?:Server|Workstation|Desktop|Netinst|Minimal|Live|DVD|KDE|GNOME|Xfce|"
    r"Cinnamon|MATE|Budgie|Sway|i3|LXQt|LXDE|Silverblue|Kinoite|Sericea|"
    r"Education|Core|Enterprise|Home|Pro|LTSC)$"
)


def normalize(name: str) -> str:
    display, _, _, _ = match_one(name)
    if _RULE_HAS_EDITION_RE.search(display):
        return display
    editions = _load_editions()
    matches: List[str] = []
    for pat, label in editions:
        if pat.search(name) and label not in matches:
            matches.append(label)
    if not matches:
        return display
    matches.sort(key=lambda lbl: (
        EDITION_PRIORITY.index(lbl) if lbl in EDITION_PRIORITY else 999
    ))
    return f"{display} {matches[0]}"


def cmd_match(args: List[str]) -> int:
    """Print TAB-separated (display, category, class, icon) for each input name."""
    if args:
        names = args
    else:
        names = [ln.rstrip("\n") for ln in sys.stdin if ln.strip()]
    for name in names:
        display, cat, klass, icon = match_one(name)
        sys.stdout.write(f"{display}\t{cat}\t{klass}\t{icon}\n")
    return 0


def cmd_normalize(args: List[str]) -> int:
    if args:
        names = args
    else:
        names = [ln.rstrip("\n") for ln in sys.stdin if ln.strip()]
    for name in names:
        sys.stdout.write(f"{normalize(name)}\n")
    return 0


def cmd_plan(args: List[str]) -> int:
    """For each "src_path" on stdin emit:
        src_path<TAB>category<TAB>class<TAB>display
    """
    for line in sys.stdin:
        src = line.rstrip("\n")
        if not src:
            continue
        base = os.path.basename(src)
        display, cat, klass, _icon = match_one(base)
        if not _RULE_HAS_EDITION_RE.search(display):
            full = normalize(base)
        else:
            full = display
        sys.stdout.write(f"{src}\t{cat}\t{klass}\t{full}\n")
    return 0


def cmd_write_json(args: List[str]) -> int:
    """Read TSV records from stdin: rel_image_path<TAB>display<TAB>class<TAB>category
    Args: <ventoy_json_path>"""
    if not args:
        sys.stderr.write("write-json requires the target path as argument\n")
        return 2
    target = args[0]
    aliases = []
    classes_seen: dict[str, str] = {}
    for line in sys.stdin:
        if not line.strip():
            continue
        parts = line.rstrip("\n").split("\t")
        if len(parts) < 4:
            continue
        rel, display, klass, _cat = parts[:4]
        aliases.append({"image": rel, "alias": display})
        if klass and klass not in classes_seen:
            classes_seen[klass] = rel

    menu_class = []
    for klass, sample in classes_seen.items():
        menu_class.append({"key": os.path.basename(sample), "class": klass})

    theme_name = os.environ.get("VM_THEME_NAME_VAR", "manager")
    theme_block = {
        "file": f"/ventoy/themes/{theme_name}/theme.txt",
        "gfxmode": "1920x1080",
        "display_mode": "GUI",
    }

    doc: dict = {}
    if os.path.exists(target):
        try:
            with open(target, encoding="utf-8") as f:
                loaded = json.load(f)
            if isinstance(loaded, dict):
                doc = loaded
        except Exception as exc:
            sys.stderr.write(f"warning: existing ventoy.json invalid, regenerating ({exc})\n")

    doc["theme"] = theme_block
    doc["menu_alias"] = aliases
    doc["menu_class"] = menu_class
    doc["_ventoy_manager"] = {
        "version": os.environ.get("VM_VERSION_STR", ""),
        "generated_at": int(time.time()),
        "managed_keys": ["theme", "menu_alias", "menu_class"],
    }

    os.makedirs(os.path.dirname(target), exist_ok=True)
    with open(target, "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=4, ensure_ascii=False)
        f.write("\n")
    sys.stdout.write(f"wrote {target} (entries: {len(aliases)}, classes: {len(menu_class)})\n")
    return 0


_COMMANDS = {
    "match": cmd_match,
    "normalize": cmd_normalize,
    "plan": cmd_plan,
    "write-json": cmd_write_json,
}


def _main() -> int:
    cmd = os.environ.get("VM_HELPER_CMD", "")
    if cmd not in _COMMANDS:
        sys.stderr.write(f"unknown helper command: {cmd!r}\n")
        return 2
    return _COMMANDS[cmd](sys.argv[1:])


if __name__ == "__main__":
    sys.exit(_main())
PYHELPER
    if [[ ! -s "$VM_PY_HELPER_PATH" ]]; then
        vm_die "internal error: failed to extract python helper"
    fi
}

vm_py_helper_cleanup() {
    if [[ -n "$VM_PY_HELPER_PATH" && -f "$VM_PY_HELPER_PATH" ]]; then
        rm -f "$VM_PY_HELPER_PATH"
    fi
    return 0
}
trap vm_py_helper_cleanup EXIT

# vm_py_helper CMD [ARGS...] - run the embedded helper.
# All matching, normalization, and JSON generation lives there so we get
# real PCRE regex semantics and reliable Unicode handling.
vm_py_helper() {
    local cmd="$1"; shift
    local py
    py="$(vm_python_bin)" || vm_die "python3 is required (apt install python3 / dnf install python3)"
    vm_py_helper_install
    # Export rather than inline-assign because some of these (VM_VERSION,
    # VM_THEME_NAME) are declared readonly in the surrounding script.
    export VM_DISTRO_DB VM_EDITIONS_DB
    export VM_VERSION_STR="$VM_VERSION"
    export VM_THEME_NAME_VAR="$VM_THEME_NAME"
    export VM_HELPER_CMD="$cmd"
    "$py" "$VM_PY_HELPER_PATH" "$@"
}

# Convenience wrappers around the python helper, used by the bash organizer
# and (importantly) by the bats tests.
#
# Note: we pass names as argv rather than stdin because `python3 - <<HEREDOC`
# already consumes stdin to read the script source.
vm_match() {
    vm_py_helper match "$@"
}

vm_normalize_name() {
    vm_py_helper normalize "$@"
}

# ---------------------------------------------------------------------------
# scanning + organizing
# ---------------------------------------------------------------------------

VM_IMAGE_GLOBS=('*.iso' '*.img' '*.wim' '*.vhd' '*.vhdx' '*.efi' '*.dmg')

# vm_scan_images ROOT -> emits one path per line for every image found
# (recursive, but skips already-organized ventoy/ control dir to avoid noise)
vm_scan_images() {
    local root="$1" pattern
    local find_args=(-mindepth 1 -maxdepth 8 -type f \()
    local first=1
    for pattern in "${VM_IMAGE_GLOBS[@]}"; do
        if (( first )); then
            find_args+=(-iname "$pattern"); first=0
        else
            find_args+=(-o -iname "$pattern")
        fi
    done
    find_args+=(\) -not -path '*/ventoy/*' -not -name '.*' -print)
    find "$root" "${find_args[@]}" | sort
}

# Plan moves: src<TAB>dest<TAB>category<TAB>class<TAB>display
vm_plan_moves() {
    local root="$1" src cat klass display dest base
    local plan
    plan="$(vm_scan_images "$root" | vm_py_helper plan)"
    while IFS=$'\t' read -r src cat klass display; do
        [[ -z "$src" ]] && continue
        base="$(basename "$src")"
        dest="$root/$cat/$base"
        printf '%s\t%s\t%s\t%s\t%s\n' "$src" "$dest" "$cat" "$klass" "$display"
    done <<<"$plan"
}

vm_organize() {
    local root="$1" plan src dest cat klass display moved=0 kept=0
    plan="$(vm_plan_moves "$root")"
    if [[ -z "$plan" ]]; then
        vm_warn "no images found under $root"
        return 0
    fi
    while IFS=$'\t' read -r src dest cat klass display; do
        [[ -z "$src" ]] && continue
        if [[ "$src" == "$dest" ]]; then
            vm_dim "  keep   $display  ($src)"
            kept=$((kept+1))
            continue
        fi
        if (( DRY_RUN )); then
            vm_info "  move   $display  ($src -> $dest)"
        else
            mkdir -p "$(dirname "$dest")"
            if [[ -e "$dest" ]]; then
                vm_warn "destination exists, skipping: $dest"
                continue
            fi
            mv -- "$src" "$dest"
            moved=$((moved+1))
            vm_info "  moved  $display"
        fi
    done <<<"$plan"
    vm_log "organize: kept=$kept moved=$moved"
}

# ---------------------------------------------------------------------------
# ventoy.json generation
# ---------------------------------------------------------------------------

vm_emit_records_for_json() {
    local root="$1"
    local rel
    while IFS= read -r path; do
        [[ -z "$path" ]] && continue
        rel="${path#"$root"}"
        [[ "$rel" == "$path" ]] && rel="/${path}"  # unlikely, but be safe
        printf '%s\n' "$rel"
    done < <(vm_scan_images "$root") | vm_py_helper plan | \
        while IFS=$'\t' read -r src cat klass display; do
            printf '%s\t%s\t%s\t%s\n' "$src" "$display" "$klass" "$cat"
        done
}

vm_write_ventoy_json() {
    local root="$1"
    local cfg_dir="$root/ventoy"
    local cfg_path="$cfg_dir/ventoy.json"

    mkdir -p "$cfg_dir"

    if (( DRY_RUN )); then
        vm_info "would write $cfg_path"
        vm_emit_records_for_json "$root" | head -20 | while IFS=$'\t' read -r p d c cat; do
            vm_dim "    $cat: $d  -> $p  [class=$c]"
        done
        return 0
    fi

    if [[ -f "$cfg_path" ]]; then
        cp -- "$cfg_path" "$cfg_path$VM_BACKUP_SUFFIX"
        vm_dim "  backed up existing ventoy.json -> ventoy.json$VM_BACKUP_SUFFIX"
    fi

    vm_emit_records_for_json "$root" | vm_py_helper write-json "$cfg_path" >&2
}

# ---------------------------------------------------------------------------
# theme + icons
# ---------------------------------------------------------------------------

vm_have_net() {
    (( OFFLINE )) && return 1
    command -v curl >/dev/null 2>&1 || return 1
    return 0
}

# A representative set of distros to fetch from the icons repo.
# Each tarball ships with the SAME ~87-icon set inside icons/, so we only
# really need to download one — but we fetch a few in case the upstream
# changes layout.
VM_FETCH_DISTROS=(ubuntu fedora debian arch)

vm_install_icons() {
    local root="$1"
    local theme_dir="$root/ventoy/themes/$VM_THEME_NAME"
    local icons_dir="$theme_dir/icons"
    local cache="$VM_CACHE_DIR/icons-$VM_ICONS_REF"

    mkdir -p "$icons_dir" "$cache"

    local need_fetch=0
    if (( REFRESH_ICONS )) || ! ls "$cache"/*.tar >/dev/null 2>&1; then
        need_fetch=1
    fi

    if (( need_fetch )); then
        if vm_have_net; then
            local d url tar fetched=0
            for d in "${VM_FETCH_DISTROS[@]}"; do
                url="https://github.com/$VM_ICONS_REPO/raw/$VM_ICONS_REF/themes/$d.tar"
                tar="$cache/$d.tar"
                vm_dim "  fetch  $url"
                if (( DRY_RUN )); then continue; fi
                if curl -fsSL --max-time 30 -o "$tar" "$url"; then
                    fetched=$((fetched+1))
                else
                    vm_warn "  failed to fetch $d.tar (skipping)"
                fi
            done
            if (( fetched == 0 && ! DRY_RUN )); then
                vm_warn "could not fetch any icon tarballs - icons will be missing"
                return 0
            fi
        else
            vm_warn "no cached icons and --offline (or curl missing); skipping icon install"
            return 0
        fi
    else
        vm_dim "  using cached icons in $cache"
    fi

    if (( DRY_RUN )); then
        vm_info "would install icons + theme into $theme_dir"
        return 0
    fi

    # Extract every cached tar's icons/ contents into the theme's icons dir.
    local tar_file extract_tmp
    extract_tmp="$(mktemp -d)"
    for tar_file in "$cache"/*.tar; do
        [[ -f "$tar_file" ]] || continue
        tar -xf "$tar_file" -C "$extract_tmp" 2>/dev/null || true
    done
    if [[ -d "$extract_tmp/icons" ]]; then
        find "$extract_tmp/icons" -maxdepth 1 -name '*.png' -exec cp -n -- {} "$icons_dir"/ \;
    fi
    # Some tars may unpack into a per-distro subdir; sweep those too.
    find "$extract_tmp" -mindepth 2 -name '*.png' -path '*/icons/*' \
        -exec cp -n -- {} "$icons_dir"/ \; 2>/dev/null || true
    rm -rf "$extract_tmp"

    # Provide aliased lowercase copies so menu_class lookups always hit.
    local icon lower base
    for icon in "$icons_dir"/*.png; do
        [[ -f "$icon" ]] || continue
        base="$(basename "$icon")"
        lower="$(printf '%s' "$base" | tr '[:upper:]' '[:lower:]')"
        if [[ "$base" != "$lower" ]] && [[ ! -e "$icons_dir/$lower" ]]; then
            cp -- "$icon" "$icons_dir/$lower"
        fi
    done

    # Materialize the class -> icon alias map: copy upstream icons to our
    # menu_class names so every entry in ventoy.json finds a <class>.png.
    local line target source src_path
    while IFS= read -r line; do
        [[ -z "$line" || "${line:0:1}" == "#" ]] && continue
        IFS=$'\t' read -r target source <<<"$line"
        [[ -z "$target" || -z "$source" ]] && continue
        # Don't clobber an icon that already matches the class name natively.
        if [[ -e "$icons_dir/$target.png" ]]; then
            continue
        fi
        src_path="$icons_dir/$source.png"
        if [[ -f "$src_path" ]]; then
            cp -- "$src_path" "$icons_dir/$target.png"
        fi
    done <<<"$VM_CLASS_ALIASES_DB"

    # Fallback: ensure every class referenced by the distro DB has SOME icon
    # by copying gnu-linux.png (or linux.png) when no specific icon was found.
    local fallback=""
    for f in gnu-linux.png linux.png ubuntu.png; do
        if [[ -f "$icons_dir/$f" ]]; then
            fallback="$icons_dir/$f"; break
        fi
    done
    if [[ -n "$fallback" ]]; then
        local row klass
        while IFS= read -r row; do
            [[ -z "$row" || "${row:0:1}" == "#" ]] && continue
            klass="$(printf '%s' "$row" | cut -f4)"
            [[ -z "$klass" ]] && continue
            if [[ ! -f "$icons_dir/$klass.png" ]]; then
                cp -- "$fallback" "$icons_dir/$klass.png"
            fi
        done <<<"$VM_DISTRO_DB"
    fi

    local n
    n="$(find "$icons_dir" -maxdepth 1 -name '*.png' | wc -l)"
    vm_info "installed $n icon(s) in $icons_dir"

    # Write a minimal theme.txt if one isn't there yet.
    local theme_file="$theme_dir/theme.txt"
    if [[ ! -f "$theme_file" ]]; then
        cat >"$theme_file" <<'THEME'
# ventoy-manager generated theme
title-text: ""
title-color: "#ffffff"
title-font: "Unifont Regular 16"
desktop-color: "#101418"
terminal-font: "Unifont Regular 16"
terminal-box: "terminal_box_*.png"

+ boot_menu {
    left = 10%
    top = 18%
    width = 80%
    height = 70%
    item_font = "Unifont Regular 16"
    item_color = "#cdd6f4"
    selected_item_color = "#ffffff"
    selected_item_pixmap_style = "select_*.png"
    item_height = 36
    item_padding = 4
    item_spacing = 8
    item_icon_space = 8
    icon_width = 32
    icon_height = 32
    menu_pixmap_style = "menu_*.png"
}

+ label {
    top = 90%
    left = 0
    width = 100%
    align = "center"
    color = "#7f849c"
    text = "Managed by ventoy-manager"
    font = "Unifont Regular 16"
}
THEME
        vm_dim "  wrote default $theme_file"
    fi
}

# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------

vm_detect_root() {
    if [[ -n "$ROOT" ]]; then
        printf '%s' "$ROOT"; return
    fi
    local self_dir
    self_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    printf '%s' "$self_dir"
}

vm_check_root() {
    local root="$1"
    [[ -d "$root" ]] || vm_die "root not a directory: $root"
    if [[ ! -d "$root/ventoy" ]] && (( ! FORCE )); then
        vm_warn "no 'ventoy/' folder at $root - this might not be a Ventoy drive."
        vm_warn "re-run with --force to proceed anyway."
        exit 2
    fi
}

main() {
    vm_parse_args "$@"
    vm_load_db

    local root
    root="$(vm_detect_root)"
    [[ -z "$root" ]] && vm_die "could not determine root (use --root)"
    vm_check_root "$root"

    vm_log "ventoy-manager $VM_VERSION  root=$root  dry_run=$DRY_RUN"

    if (( ! SKIP_ORGANIZE )); then
        vm_log "organize phase"
        vm_organize "$root"
    else
        vm_log "skipping organize phase"
    fi

    if (( ! SKIP_ICONS )); then
        vm_log "icons phase"
        vm_install_icons "$root"
    else
        vm_log "skipping icons phase"
    fi

    if (( ! SKIP_CONFIG )); then
        vm_log "config phase"
        vm_write_ventoy_json "$root"
    else
        vm_log "skipping config phase"
    fi

    vm_info "done"
}

# Run main when executed (not when sourced for tests)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
