#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

parse_package_args "$@"
package_game "Sacrificed Saltworks" "SaS2" "$SAS2_ROOT" "ProjectMage1.exe" false "sas2" "$OUTPUT"
