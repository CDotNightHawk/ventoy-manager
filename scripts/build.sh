#!/usr/bin/env bash
# Bundle data/*.tsv into a self-contained dist/ventoy-manager.sh.
#
# The generated artifact has the distros / editions / class-aliases databases
# inlined as VM_*_DB_INLINE variables so the script no longer needs the data/
# directory at runtime.

set -Eeuo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$REPO_DIR/ventoy-manager.sh"
OUT_DIR="$REPO_DIR/dist"
OUT="$OUT_DIR/ventoy-manager.sh"

mkdir -p "$OUT_DIR"

embed() {
    # Print a `: "${VAR:=$(cat <<'EOF' ... EOF)}"` block; preserves all bytes.
    # The single-quoted heredoc tag VM_DATA_EOF prevents any expansion in the
    # data, but the printf format string IS double-quoted because we need %s
    # substitution.
    local var="$1" file="$2"
    [[ -r "$file" ]] || { echo "missing data file: $file" >&2; exit 1; }
    # shellcheck disable=SC2016 # we want the literal characters $( and <<
    printf ': "${%s:=$(cat <<'"'"'VM_DATA_EOF'"'"'\n' "$var"
    cat "$file"
    printf '\nVM_DATA_EOF\n)}"\n'
}

{
    # Header from the source up through the version line
    head -n 32 "$SRC"
    echo "# === inlined data (built by scripts/build.sh) ==="
    embed VM_DISTRO_DB_INLINE        "$REPO_DIR/data/distros.tsv"
    embed VM_EDITIONS_DB_INLINE      "$REPO_DIR/data/editions.tsv"
    embed VM_CLASS_ALIASES_DB_INLINE "$REPO_DIR/data/class-aliases.tsv"
    echo "export VM_DISTRO_DB_INLINE VM_EDITIONS_DB_INLINE VM_CLASS_ALIASES_DB_INLINE"
    echo "# === end inlined data ==="
    # Rest of the source after line 32
    tail -n +33 "$SRC"
} >"$OUT"

chmod +x "$OUT"

# Sanity check: bundled script should run --version without the source tree.
WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT
cp "$OUT" "$WORKDIR/ventoy-manager.sh"
v="$("$WORKDIR/ventoy-manager.sh" --version)"
if [[ -z "$v" ]]; then
    echo "build sanity check failed: --version returned empty" >&2
    exit 1
fi

echo "built $OUT (version $v)"
