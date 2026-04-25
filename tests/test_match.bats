#!/usr/bin/env bats

setup() {
    REPO_DIR="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    # shellcheck disable=SC1090,SC2034
    BASH_SOURCE_OVERRIDE=1
    # Source the script in a way that doesn't trigger main()
    # Trick: overwrite $0 so the [[ "${BASH_SOURCE[0]}" == "${0}" ]] guard fails.
    set +e
    # shellcheck disable=SC1091
    source "$REPO_DIR/ventoy-manager.sh"
    set -e
    vm_load_db
}

@test "matcher returns the catchall for unknown names" {
    run vm_match "totally-unknown-thing.iso"
    [ "$status" -eq 0 ]
    # display\tcategory\tclass\ticon
    [[ "$output" == "totally-unknown-thing"$'\t'"Other"$'\t'"linux"$'\t'"linux" ]]
}

@test "matcher recognizes ubuntu desktop with version" {
    run vm_match "ubuntu-24.04.1-desktop-amd64.iso"
    [ "$status" -eq 0 ]
    # display = "Ubuntu 24.04", category = Linux, class = ubuntu
    name="${output%%$'\t'*}"
    [ "$name" = "Ubuntu 24.04" ]
    [[ "$output" == *$'\t'"Linux"$'\t'"ubuntu"$'\t'* ]]
}

@test "matcher recognizes ubuntu server filename (server tag added by normalizer)" {
    run vm_normalize_name "ubuntu-22.04.5-live-server-amd64.iso"
    [ "$status" -eq 0 ]
    [ "$output" = "Ubuntu 22.04 Server" ]
}

@test "matcher recognizes archlinux with date version" {
    run vm_match "archlinux-2024.05.01-x86_64.iso"
    [ "$status" -eq 0 ]
    name="${output%%$'\t'*}"
    [ "$name" = "Arch Linux 2024.05" ]
}

@test "matcher routes Windows to Windows category" {
    run vm_match "Win11_24H2_English_x64.iso"
    [ "$status" -eq 0 ]
    [[ "$output" == *$'\t'"Windows"$'\t'"win11"$'\t'* ]]
}

@test "matcher routes FreeBSD to BSD category" {
    run vm_match "FreeBSD-14.0-RELEASE-amd64-disc1.iso"
    [ "$status" -eq 0 ]
    [[ "$output" == *$'\t'"BSD"$'\t'"freebsd"$'\t'* ]]
}

@test "matcher routes Clonezilla to Utilities" {
    run vm_match "clonezilla-live-3.1.2-22-amd64.iso"
    [ "$status" -eq 0 ]
    [[ "$output" == *$'\t'"Utilities"$'\t'"clonezilla"$'\t'* ]]
}
