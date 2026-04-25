#!/usr/bin/env bats

setup() {
    REPO_DIR="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    # shellcheck disable=SC1091
    source "$REPO_DIR/ventoy-manager.sh"
    vm_load_db
}

@test "normalize ubuntu desktop strips arch + build but keeps version" {
    run vm_normalize_name "ubuntu-24.04.1-desktop-amd64.iso"
    [ "$status" -eq 0 ]
    [ "$output" = "Ubuntu 24.04 Desktop" ]
}

@test "normalize debian netinst" {
    run vm_normalize_name "debian-12.5.0-amd64-netinst.iso"
    [ "$status" -eq 0 ]
    [ "$output" = "Debian 12.5 Netinst" ]
}

@test "normalize fedora workstation (workstation outranks live)" {
    run vm_normalize_name "fedora-Workstation-Live-x86_64-40-1.14.iso"
    [ "$status" -eq 0 ]
    [ "$output" = "Fedora 40 Workstation" ]
}

@test "normalize Win11 keeps build code" {
    run vm_normalize_name "Win11_24H2_English_x64.iso"
    [ "$status" -eq 0 ]
    [ "$output" = "Windows 11 24H2" ]
}

@test "normalize unknown ISO returns stem (no .iso)" {
    run vm_normalize_name "totally-custom-thing.iso"
    [ "$status" -eq 0 ]
    [ "$output" = "totally-custom-thing" ]
}

@test "normalize NixOS minimal" {
    run vm_normalize_name "nixos-minimal-24.05.iso"
    [ "$status" -eq 0 ]
    [ "$output" = "NixOS 24.05 Minimal" ]
}

@test "normalize archlinux uses YYYY.MM as version" {
    run vm_normalize_name "archlinux-2024.05.01-x86_64.iso"
    [ "$status" -eq 0 ]
    [ "$output" = "Arch Linux 2024.05" ]
}

@test "normalize never produces double whitespace" {
    run vm_normalize_name "endeavouros-Galileo-Neo-2024.04.27.iso"
    [ "$status" -eq 0 ]
    [[ "$output" != *"  "* ]]
}
