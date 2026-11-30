#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

stable=0
for arg in "$@"; do
    case "$arg" in
        --stable) stable=1 ;;
        *) die "saltworks.sh accepts only --stable" ;;
    esac
done

cleanup() {
    local status=$?
    if [ "$status" -eq 0 ] && [ "${SALTWORKS_KEEP_BUILD:-0}" != "1" ]; then
        rm -rf "$BUILD_DIR" || true
        printf 'Removed %s\n' "$BUILD_DIR"
    else
        printf 'Build folder kept: %s\n' "$BUILD_DIR"
    fi
}
trap cleanup EXIT

run_package() {
    if [ "$stable" = "1" ]; then
        "$1" --stable
    else
        "$1"
    fi
}

run_package "$SCRIPT_DIR/package-sas1.sh"
run_package "$SCRIPT_DIR/package-sas2.sh"
"$SCRIPT_DIR/package-bepinex.sh"

printf 'All packages written to %s\n' "$DIST_DIR"
