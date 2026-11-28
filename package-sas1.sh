#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

parse_package_args "$@"
package_game "Sanctuary Saltworks" "SaS1" "$SAS1_ROOT" "Salt.exe" true "sas1" "$OUTPUT"
