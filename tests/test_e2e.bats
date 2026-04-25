#!/usr/bin/env bats
# End-to-end: build a fake Ventoy drive in a tmp dir, run the script, assert.

setup() {
    REPO_DIR="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    DRIVE="$(mktemp -d)"
    mkdir -p "$DRIVE/ventoy"
    : >"$DRIVE/ubuntu-24.04.1-desktop-amd64.iso"
    : >"$DRIVE/debian-12.5.0-amd64-netinst.iso"
    : >"$DRIVE/Win11_24H2_English_x64.iso"
    : >"$DRIVE/FreeBSD-14.0-RELEASE-amd64-disc1.iso"
    : >"$DRIVE/clonezilla-live-3.1.2-22-amd64.iso"
    : >"$DRIVE/totally-unknown.iso"
    export NO_COLOR=1
}

teardown() {
    [[ -n "$DRIVE" && -d "$DRIVE" ]] && rm -rf "$DRIVE"
}

@test "e2e: organize categorizes ISOs into subfolders" {
    "$REPO_DIR/ventoy-manager.sh" --root "$DRIVE" --skip-icons --skip-config
    [ -f "$DRIVE/Linux/ubuntu-24.04.1-desktop-amd64.iso" ]
    [ -f "$DRIVE/Linux/debian-12.5.0-amd64-netinst.iso" ]
    [ -f "$DRIVE/Windows/Win11_24H2_English_x64.iso" ]
    [ -f "$DRIVE/BSD/FreeBSD-14.0-RELEASE-amd64-disc1.iso" ]
    [ -f "$DRIVE/Utilities/clonezilla-live-3.1.2-22-amd64.iso" ]
    [ -f "$DRIVE/Other/totally-unknown.iso" ]
}

@test "e2e: ventoy.json is produced with menu_alias and menu_class" {
    "$REPO_DIR/ventoy-manager.sh" --root "$DRIVE" --skip-icons
    [ -f "$DRIVE/ventoy/ventoy.json" ]
    run python3 -c "
import json, sys
d = json.load(open('$DRIVE/ventoy/ventoy.json'))
assert 'theme' in d, 'theme missing'
assert 'menu_alias' in d and len(d['menu_alias']) >= 6, d.get('menu_alias')
assert 'menu_class' in d and len(d['menu_class']) >= 4, d.get('menu_class')
aliases = {a['image']: a['alias'] for a in d['menu_alias']}
assert aliases['/Linux/ubuntu-24.04.1-desktop-amd64.iso'] == 'Ubuntu 24.04 Desktop'
assert aliases['/Windows/Win11_24H2_English_x64.iso'] == 'Windows 11 24H2'
assert aliases['/BSD/FreeBSD-14.0-RELEASE-amd64-disc1.iso'] == 'FreeBSD 14.0'
classes = {c['key']: c['class'] for c in d['menu_class']}
assert classes['ubuntu-24.04.1-desktop-amd64.iso'] == 'ubuntu'
assert classes['Win11_24H2_English_x64.iso'] == 'win11'
print('ok')
"
    [ "$status" -eq 0 ]
    [[ "$output" == *"ok"* ]]
}

@test "e2e: dry-run leaves the drive untouched" {
    "$REPO_DIR/ventoy-manager.sh" --root "$DRIVE" --dry-run
    [ -f "$DRIVE/ubuntu-24.04.1-desktop-amd64.iso" ]
    [ ! -f "$DRIVE/Linux/ubuntu-24.04.1-desktop-amd64.iso" ]
    [ ! -f "$DRIVE/ventoy/ventoy.json" ]
}

@test "e2e: existing ventoy.json keys are preserved" {
    cat >"$DRIVE/ventoy/ventoy.json" <<'EOF'
{
    "control": [
        { "VTOY_DEFAULT_MENU_MODE": "1" }
    ],
    "auto_install": [
        { "image": "/some.iso", "template": "/foo.cfg" }
    ]
}
EOF
    "$REPO_DIR/ventoy-manager.sh" --root "$DRIVE" --skip-icons
    [ -f "$DRIVE/ventoy/ventoy.json.bak" ]
    run python3 -c "
import json
d = json.load(open('$DRIVE/ventoy/ventoy.json'))
assert d.get('control') == [{ 'VTOY_DEFAULT_MENU_MODE': '1' }], d.get('control')
assert d.get('auto_install')
assert d.get('menu_alias')
print('ok')
"
    [ "$status" -eq 0 ]
}

@test "e2e: refuses to run on non-Ventoy drive without --force" {
    local nondrive
    nondrive="$(mktemp -d)"
    : >"$nondrive/random.iso"
    run "$REPO_DIR/ventoy-manager.sh" --root "$nondrive"
    [ "$status" -eq 2 ]
    rm -rf "$nondrive"
}
