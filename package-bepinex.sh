#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

package_bepinex_only "Sanctuary BepInEx" "Salt.exe" true
package_bepinex_fna "BepInEx FNA Version" "Salt1.exe"
package_bepinex_only "Sacrificed BepInEx" "ProjectMage1.exe" false true
