#!/usr/bin/env bats
# Walk the entire fixtures table and assert every row normalizes correctly.

setup() {
    REPO_DIR="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    # shellcheck disable=SC1091
    source "$REPO_DIR/ventoy-manager.sh"
    vm_load_db
}

@test "every fixture row normalizes to the expected display, category and class" {
    local fixture="$REPO_DIR/tests/fixtures/iso-names.tsv"
    local fail=0
    local line filename expected_name expected_category expected_class
    while IFS= read -r line; do
        [[ -z "$line" || "${line:0:1}" == "#" ]] && continue
        IFS=$'\t' read -r filename expected_name expected_category expected_class <<<"$line"
        local got_name got_match got_category got_class
        got_name="$(vm_normalize_name "$filename" 2>/dev/null)"
        got_match="$(vm_match "$filename" 2>/dev/null)"
        got_category="$(printf '%s' "$got_match" | cut -f2)"
        got_class="$(printf '%s' "$got_match" | cut -f3)"
        if [[ "$got_name" != "$expected_name" ]]; then
            echo "name mismatch for $filename: got=[$got_name] expected=[$expected_name]" >&3
            fail=1
        fi
        if [[ "$got_category" != "$expected_category" ]]; then
            echo "category mismatch for $filename: got=[$got_category] expected=[$expected_category]" >&3
            fail=1
        fi
        if [[ "$got_class" != "$expected_class" ]]; then
            echo "class mismatch for $filename: got=[$got_class] expected=[$expected_class]" >&3
            fail=1
        fi
    done <"$fixture"
    [ "$fail" -eq 0 ]
}
