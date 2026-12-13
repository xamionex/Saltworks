#!/usr/bin/env bash
set -euo pipefail

SALTWORKS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECTS_ROOT="${SALTWORKS_PROJECTS_ROOT:-$(dirname "$SALTWORKS_ROOT")}"
SAS1_ROOT="${SAS1_ROOT:-$PROJECTS_ROOT/SaltAndSanctuary}"
SAS2_ROOT="${SAS2_ROOT:-$PROJECTS_ROOT/SaltAndSacrifice}"
BEPINEX_ROOT="${BEPINEX_ROOT:-$SAS2_ROOT/SaltedBepInEx}"
DIST_DIR="${DIST_DIR:-$SALTWORKS_ROOT/dist}"
BUILD_DIR="${BUILD_DIR:-$SALTWORKS_ROOT/build}"
CACHE_DIR="${SALTWORKS_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/saltworks}"
BEPINEX_CONFIG_TEMPLATE="${BEPINEX_CONFIG_TEMPLATE:-$SALTWORKS_ROOT/BepInExDefault.cfg}"

TOOL_SAVE_REPO="xamionex/sas-save-editor"
TOOL_RESALTER_REPO="xamionex/sas-resalinated"

TOOL_LAST_TAG=""
TOOL_LAST_BIN=""
TOOL_SAVE_TAG=""
TOOL_SAVE_BIN=""
TOOL_RESALTER_TAG=""
TOOL_RESALTER_BIN=""

STABLE=0
OUTPUT=""

log() {
    printf '%s\n' "$*"
}

die() {
    printf 'error: %s\n' "$*" >&2
    exit 1
}

need_command() {
    command -v "$1" >/dev/null 2>&1 || die "missing command: $1"
}

parse_package_args() {
    STABLE=0
    OUTPUT=""

    while [ "$#" -gt 0 ]; do
        case "$1" in
            --stable)
                STABLE=1
                ;;
            --*)
                die "unknown option: $1"
                ;;
            *)
                [ -z "$OUTPUT" ] || die "too many arguments"
                OUTPUT=$1
                ;;
        esac
        shift
    done
}

xml_value() {
    local file=$1 tag=$2
    sed -n "s:.*<$tag>\\([^<]*\\)</$tag>.*:\\1:p" "$file" | head -n 1
}

default_output() {
    printf '%s/%s\n' "$DIST_DIR" "$1"
}

build_project() {
    local name=$1 proj=$2
    shift 2
    local log_file="$BUILD_DIR/logs/$name.log"
    mkdir -p "$(dirname "$log_file")"

    log "  build $name"
    if ! dotnet build "$proj" -c Release -v q --nologo "$@" >"$log_file" 2>&1; then
        tail -n 40 "$log_file" >&2
        die "build failed: $name"
    fi
}

build_mods_parallel() {
    local -a specs=("$@")
    local -a pids=() names=() outs=()
    local spec name proj log_file status fail=0 i

    mkdir -p "$BUILD_DIR/logs"

    set +e
    for spec in "${specs[@]}"; do
        IFS='|' read -r name proj <<<"$spec"
        log_file="$BUILD_DIR/logs/$name.log"
        names+=("$name")
        outs+=("$log_file")
        log "  build $name"
        dotnet build "$proj" -c Release -v q --nologo >"$log_file" 2>&1 &
        pids+=("$!")
    done

    for i in "${!pids[@]}"; do
        wait "${pids[$i]}"
        status=$?
        if [ "$status" -eq 0 ]; then
            log "  [OK] ${names[$i]}"
        else
            log "  [FAIL] ${names[$i]} (exit $status)"
            tail -n 40 "${outs[$i]}" >&2
            fail=1
        fi
    done
    set -e

    [ "$fail" -eq 0 ] || die "mod build failed"
}

latest_release_tag() {
    local repo=$1
    local dir="$CACHE_DIR/tools/$repo"
    local json tmp url tag

    if [ "$STABLE" = "1" ]; then
        json="$dir/stable.json"
        url="https://api.github.com/repos/$repo/releases/latest"
    else
        json="$dir/latest.json"
        url="https://api.github.com/repos/$repo/releases?per_page=1"
    fi
    tmp="$json.tmp"

    mkdir -p "$dir"
    if curl -fsSL --retry 3 --connect-timeout 15 "$url" -o "$tmp"; then
        mv "$tmp" "$json"
    else
        rm -f "$tmp"
        if [ -s "$json" ]; then
            printf 'warning: using cached release metadata for %s\n' "$repo" >&2
        else
            die "cannot fetch the latest release for $repo"
        fi
    fi

    tag="$(sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' "$json" | head -n 1)"
    [ -n "$tag" ] || die "cannot read the latest release tag for $repo"
    printf '%s\n' "$tag"
}

asset_exists() {
    curl -fsIL --retry 2 --connect-timeout 10 "$1" >/dev/null 2>&1
}

pick_tool_asset() {
    local repo=$1 tag=$2 tool=$3 platform=$4 edition=$5
    local candidate
    local -a candidates=(
        "${edition}-${tool}-${platform}.zip"
        "sas-${tool}-${platform}.zip"
    )

    case "$edition" in
        sas1) candidates+=("sas2-${tool}-${platform}.zip") ;;
        sas2) candidates+=("sas1-${tool}-${platform}.zip") ;;
    esac

    for candidate in "${candidates[@]}"; do
        if asset_exists "https://github.com/$repo/releases/download/$tag/$candidate"; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done

    return 1
}

download_tool_asset() {
    local repo=$1 tag=$2 asset=$3 platform=$4 dest=$5
    local bin_base="${asset%-${platform}.zip}"
    local cache_dir="$CACHE_DIR/tools/$repo/$tag"
    local cache="$cache_dir/$asset"
    local url="https://github.com/$repo/releases/download/$tag/$asset"
    local bin

    mkdir -p "$cache_dir"
    if [ ! -s "$cache" ]; then
        log "  download $asset"
        if ! curl -fsSL --retry 3 --connect-timeout 15 "$url" -o "$cache.tmp"; then
            rm -f "$cache.tmp"
            die "failed to download $repo $asset"
        fi
        mv "$cache.tmp" "$cache"
    fi

    unzip -tq "$cache" >/dev/null 2>&1 || die "invalid archive: $repo $asset"

    mkdir -p "$dest"
    unzip -qo "$cache" -d "$dest"

    if [ "$platform" = "linux" ]; then
        bin="$(find "$dest" -maxdepth 2 -type f -name "$bin_base" -print -quit)"
        [ -n "$bin" ] || die "missing $bin_base in $asset"
        chmod +x "$bin"
    else
        bin="$(find "$dest" -maxdepth 2 -type f -name "${bin_base}.exe" -print -quit)"
        [ -n "$bin" ] || die "missing ${bin_base}.exe in $asset"
    fi
}

stage_tool() {
    local repo=$1 tool=$2 edition=$3 tool_dir=$4 stage=$5
    local tag asset platform dest bin_base

    tag="$(latest_release_tag "$repo")"
    for platform in linux windows; do
        if ! asset="$(pick_tool_asset "$repo" "$tag" "$tool" "$platform" "$edition")"; then
            die "release $tag for $repo has no $platform asset for $edition"
        fi
        bin_base="${asset%-${platform}.zip}"
        dest="$stage/Tools/$tool_dir/$platform"
        download_tool_asset "$repo" "$tag" "$asset" "$platform" "$dest"
    done

    TOOL_LAST_TAG="$tag"
    TOOL_LAST_BIN="$bin_base"
}

write_tools_readme() {
    local stage=$1 platform=${2:-}
    local -a lines=()

    lines+=("Bundled tools")
    lines+=("")
    lines+=("Save editor ($TOOL_SAVE_REPO $TOOL_SAVE_TAG):")
    if [ -z "$platform" ] || [ "$platform" = "linux" ]; then
        lines+=("  Linux:   Tools/SaveEditor/linux/$TOOL_SAVE_BIN")
    fi
    if [ -z "$platform" ] || [ "$platform" = "windows" ]; then
        lines+=("  Windows: Tools/SaveEditor/windows/$TOOL_SAVE_BIN.exe")
    fi
    lines+=("")
    lines+=("Resalinated ($TOOL_RESALTER_REPO $TOOL_RESALTER_TAG):")
    if [ -z "$platform" ] || [ "$platform" = "linux" ]; then
        lines+=("  Linux:   Tools/Resalinated/linux/$TOOL_RESALTER_BIN")
    fi
    if [ -z "$platform" ] || [ "$platform" = "windows" ]; then
        lines+=("  Windows: Tools/Resalinated/windows/$TOOL_RESALTER_BIN.exe")
    fi
    lines+=("")
    lines+=("Both tools can open saves for either game. The edition only decides which game opens first.")
    lines+=("If the release did not provide the matching edition, the bundled binary starts on the other game; use the game folder picker to switch.")
    lines+=("")

    printf '%s\n' "${lines[@]}" >"$stage/Tools/README.txt"
}

stage_tools() {
    local edition=$1 stage=$2
    local save_tag save_bin resalter_tag resalter_bin

    mkdir -p "$stage/Tools"

    stage_tool "$TOOL_SAVE_REPO" "save-editor" "$edition" "SaveEditor" "$stage"
    save_tag="$TOOL_LAST_TAG"
    save_bin="$TOOL_LAST_BIN"

    stage_tool "$TOOL_RESALTER_REPO" "resalinated" "$edition" "Resalinated" "$stage"
    resalter_tag="$TOOL_LAST_TAG"
    resalter_bin="$TOOL_LAST_BIN"

    TOOL_SAVE_TAG="$save_tag"
    TOOL_SAVE_BIN="$save_bin"
    TOOL_RESALTER_TAG="$resalter_tag"
    TOOL_RESALTER_BIN="$resalter_bin"

    write_tools_readme "$stage" ""
}

write_bepinex_config() {
    local stage=$1 entrypoint=$2
    local src="$BEPINEX_CONFIG_TEMPLATE"
    local dst="$stage/BepInEx/config/BepInEx.cfg"

    [ -f "$src" ] || die "missing BepInEx config template: $src"

    mkdir -p "$(dirname "$dst")"

    if grep -q $'^Assembly =.*\r$' "$src"; then
        sed "s/^Assembly =.*/Assembly = $entrypoint\r/" "$src" >"$dst"
    else
        sed "s/^Assembly =.*/Assembly = $entrypoint/" "$src" >"$dst"
    fi

    grep -q "^Assembly = $entrypoint" "$dst" ||
        die "missing Assembly line in BepInEx config template: $src"
}

stage_bepinex() {
    local stage=$1 entrypoint=$2 include_run_script=$3 flavor=${4:-latest}
    local launcher_proj framework out_dir

    if [ "$flavor" = "fna" ]; then
        launcher_proj="$BEPINEX_ROOT/Runtimes/NET/BepInEx.NET.Framework.Launcher/BepInEx.NET.Framework.Launcher.csproj"
        framework="net40"
        out_dir="$BEPINEX_ROOT/bin/NET.Framework/net40"
    elif [ "$entrypoint" = "Salt.exe" ]; then
        launcher_proj="$BEPINEX_ROOT/Runtimes/NET/BepInEx.NET.Framework.Launcher.x86/BepInEx.NET.Framework.Launcher.x86.csproj"
        framework="net45"
        out_dir="$BEPINEX_ROOT/bin/NET.Framework-x86/net45"
    else
        launcher_proj="$BEPINEX_ROOT/Runtimes/NET/BepInEx.NET.Framework.Launcher/BepInEx.NET.Framework.Launcher.csproj"
        framework="net45"
        out_dir="$BEPINEX_ROOT/bin/NET.Framework/net45"
    fi

    [ -f "$launcher_proj" ] || die "missing BepInEx launcher project: $launcher_proj"

    build_project "SaltedBepInEx" "$launcher_proj" -f "$framework" -p:SolutionDir="$BEPINEX_ROOT/"

    [ -f "$out_dir/BepInEx.NET.Framework.Launcher.exe" ] || die "missing launcher build output"

    mkdir -p "$stage/BepInEx/core" "$stage/BepInEx/config"
    cp "$out_dir/BepInEx.NET.Framework.Launcher.exe" "$stage/"
    [ -f "$out_dir/BepInEx.NET.Framework.Launcher.exe.config" ] &&
        cp "$out_dir/BepInEx.NET.Framework.Launcher.exe.config" "$stage/"

    find "$out_dir" -maxdepth 1 -type f -name '*.dll' -exec cp {} "$stage/BepInEx/core/" \;

    write_bepinex_config "$stage" "$entrypoint"

    if [ "$include_run_script" = true ]; then
        cp "$BEPINEX_ROOT/run_bepinex.sh" "$stage/run_bepinex.sh"
        chmod +x "$stage/run_bepinex.sh"
    fi
}

stage_fna_compat() {
    local stage=$1
    local compat_root="$SAS1_ROOT/SaS1FnaCompat"
    local log_file="$BUILD_DIR/logs/SaS1FnaCompat.log"

    [ -d "$compat_root" ] || die "missing SaS1FnaCompat: $compat_root"
    mkdir -p "$BUILD_DIR/logs"

    log "  build SaS1FnaCompat"
    if ! (cd "$compat_root" && ./build.sh) >"$log_file" 2>&1; then
        tail -n 40 "$log_file" >&2
        die "build failed: SaS1FnaCompat"
    fi

    [ -f "$compat_root/dist/BepInEx/plugins/FNACompat/FNACompat.dll" ] ||
        die "missing FNACompat.dll"
    [ -f "$compat_root/dist/BepInEx/patchers/SaS1FnaCompatPatcher.dll" ] ||
        die "missing SaS1FnaCompatPatcher.dll"

    mkdir -p "$stage/BepInEx/plugins/FNACompat" "$stage/BepInEx/patchers"
    cp "$compat_root/dist/BepInEx/plugins/FNACompat/FNACompat.dll" "$stage/BepInEx/plugins/FNACompat/"
    cp "$compat_root/dist/BepInEx/patchers/SaS1FnaCompatPatcher.dll" "$stage/BepInEx/patchers/"
}

stage_mod() {
    local name=$1 dir=$2 proj=$3 stage=$4
    local plugin_dir="$dir/$name/plugins"
    local assembly dest

    [ -d "$plugin_dir" ] || die "missing plugin output for $name: $plugin_dir"

    assembly="$(xml_value "$proj" AssemblyName)"
    [ -n "$assembly" ] || assembly="$name"

    [ -f "$plugin_dir/$assembly.dll" ] || die "missing $assembly.dll for $name"

    dest="$stage/BepInEx/plugins/$name"
    mkdir -p "$dest"
    cp "$plugin_dir/$assembly.dll" "$dest/"

    case "$name" in
        *Explorer)
            [ -f "$plugin_dir/Mono.CSharp.dll" ] && cp "$plugin_dir/Mono.CSharp.dll" "$dest/"
            ;;
    esac
}

write_package_info() {
    local stage=$1 archive_name=$2 entrypoint=$3 platform=${4:-}
    shift 4
    local -a names=("$@")
    local bep_version bep_commit title

    case "$platform" in
        linux) title="$archive_name Linux" ;;
        windows) title="$archive_name Windows" ;;
        *) title="$archive_name" ;;
    esac

    bep_version="$(xml_value "$BEPINEX_ROOT/Directory.Build.props" VersionPrefix)"
    bep_commit="$(git -C "$BEPINEX_ROOT" rev-parse --short HEAD 2>/dev/null || true)"

    {
        echo "$title"
        echo "Built: $(date -Iseconds)"
        echo "Entrypoint: $entrypoint"
        printf 'BepInEx: %s' "${bep_version:-unknown}"
        [ -n "$bep_commit" ] && printf ' (%s)' "$bep_commit"
        echo
        case "$entrypoint" in
            Salt.exe|Salt1.exe)
                echo "Launcher: x86 net45 (32-bit game and Steam libraries)"
                echo "FNACompat: included for the latest Windows MonoGame build"
                ;;
            *)
                echo "Launcher: x64 net45"
                ;;
        esac
        echo
        echo "Mods:"
        for name in "${names[@]}"; do
            printf '  %s\n' "$name"
        done
        echo
        echo "Tools:"
        printf '  Save editor: %s (%s)\n' "$TOOL_SAVE_TAG" "$TOOL_SAVE_BIN"
        printf '  Resalinated: %s (%s)\n' "$TOOL_RESALTER_TAG" "$TOOL_RESALTER_BIN"
        if [ -z "$platform" ] || [ "$platform" = "linux" ]; then
            echo "  Linux:   Tools/SaveEditor/linux/$TOOL_SAVE_BIN"
            echo "           Tools/Resalinated/linux/$TOOL_RESALTER_BIN"
        fi
        if [ -z "$platform" ] || [ "$platform" = "windows" ]; then
            echo "  Windows: Tools/SaveEditor/windows/$TOOL_SAVE_BIN.exe"
            echo "           Tools/Resalinated/windows/$TOOL_RESALTER_BIN.exe"
        fi
        echo
        case "$entrypoint" in
            Salt.exe)
                echo "Install: extract this archive into the game folder."
                echo "Launch (Linux): ./run_bepinex.sh"
                echo "Steam launch option (Linux): ./run_bepinex.sh %command%"
                echo ""
                echo "Linux: uses the Mono runtime embedded in the game's Salt executable."
                echo "System Mono is not required. Set BEPINEX_FORCE_MONO=1 to force it."
                ;;
            Salt1.exe)
                echo "Install:"
                echo "  1. Extract this archive into the game folder."
                echo "  2. Rename Salt.exe to Salt1.exe."
                echo "  3. Rename BepInEx.NET.Framework.Launcher.exe to Salt.exe."
                echo "  4. Launch the game through Steam, Epic or your platform."
                echo ""
                echo "The mods are already installed under BepInEx/plugins."
                echo "BepInEx is configured for Salt1.exe."
                echo ""
                echo "Alternative Install:"
                echo "  1. Keep Salt.exe"
                echo "  2. Delete BepInEx/config/BepInEx.cfg"
                echo "  3. Launch BepInEx.NET.Framework.Launcher.exe directly."
                ;;
            *)
                echo "Install:"
                echo "  1. Extract this archive into the game folder."
                echo "  2. Rename ProjectMage.exe to ProjectMage1.exe."
                echo "  3. Rename BepInEx.NET.Framework.Launcher.exe to ProjectMage.exe."
                echo "  4. Launch the game through Steam, Epic or your platform."
                echo ""
                echo "The mods are already installed under BepInEx/plugins."
                echo "BepInEx is configured for ProjectMage1.exe."
                echo ""
                echo "Alternative Install:"
                echo "Note: this alternative installation will fail unless you have the game cracked."
                echo "  1. Keep ProjectMage.exe"
                echo "  2. Delete BepInEx/config/BepInEx.cfg"
                echo "  3. Launch BepInEx.NET.Framework.Launcher.exe directly."
                ;;
        esac
    } >"$stage/README.txt"
}

zip_stage() {
    local stage=$1 output=$2
    rm -f "$output"
    (cd "$stage" && zip -qr "$output" .)
}

write_bepinex_info() {
    local stage=$1 archive_name=$2 entrypoint=$3 platform=$4
    local bep_version bep_commit title

    case "$platform" in
        linux) title="$archive_name Linux" ;;
        windows) title="$archive_name Windows" ;;
        *) title="$archive_name" ;;
    esac

    bep_version="$(xml_value "$BEPINEX_ROOT/Directory.Build.props" VersionPrefix)"
    bep_commit="$(git -C "$BEPINEX_ROOT" rev-parse --short HEAD 2>/dev/null || true)"

    {
        echo "$title"
        echo "Built: $(date -Iseconds)"
        echo "Entrypoint: $entrypoint"
        printf 'BepInEx: %s' "${bep_version:-unknown}"
        [ -n "$bep_commit" ] && printf ' (%s)' "$bep_commit"
        echo
        case "$entrypoint" in
            Salt.exe|Salt1.exe)
                echo "Launcher: x86 net45 (32-bit game and Steam libraries)"
                echo "FNACompat: included for the latest Windows MonoGame build"
                echo
                echo "Contains BepInEx, the x86 net45 launcher and SaS1FnaCompat. Place mods in BepInEx/plugins."
                ;;
            *)
                echo "Launcher: x64 net45"
                echo
                echo "Contains BepInEx only. Place mods in BepInEx/plugins."
                ;;
        esac
        echo
        case "$entrypoint" in
            Salt.exe)
                echo "Install: extract this archive into the game folder."
                echo "Launch (Linux): ./run_bepinex.sh"
                echo "Steam launch option (Linux): ./run_bepinex.sh %command%"
                echo ""
                echo "Linux: uses the Mono runtime embedded in the game's Salt executable."
                echo "System Mono is not required. Set BEPINEX_FORCE_MONO=1 to force it."
                ;;
            Salt1.exe)
                echo "Install:"
                echo "  1. Extract this archive into the game folder."
                echo "  2. Rename Salt.exe to Salt1.exe."
                echo "  3. Rename BepInEx.NET.Framework.Launcher.exe to Salt.exe."
                echo "  4. Launch the game through Steam, Epic or your platform."
                echo ""
                echo "BepInEx is configured for Salt1.exe."
                echo ""
                echo "Alternative Install:"
                echo "  1. Keep Salt.exe"
                echo "  2. Delete BepInEx/config/BepInEx.cfg"
                echo "  3. Launch BepInEx.NET.Framework.Launcher.exe directly."
                ;;
            *)
                echo "Install:"
                echo "  1. Extract this archive into the game folder."
                echo "  2. Rename ProjectMage.exe to ProjectMage1.exe."
                echo "  3. Rename BepInEx.NET.Framework.Launcher.exe to ProjectMage.exe."
                echo "  4. Launch the game through Steam, Epic or your platform."
                echo ""
                echo "BepInEx is configured for ProjectMage1.exe."
                echo ""
                echo "Alternative Install:"
                echo "Note: this alternative installation will fail unless you have the game cracked."
                echo "  1. Keep ProjectMage.exe"
                echo "  2. Delete BepInEx/config/BepInEx.cfg"
                echo "  3. Launch BepInEx.NET.Framework.Launcher.exe directly."
                ;;
        esac
    } >"$stage/README.txt"
}

write_bepinex_fna_info() {
    local stage=$1 archive_name=$2 entrypoint=$3
    local bep_version bep_commit

    bep_version="$(xml_value "$BEPINEX_ROOT/Directory.Build.props" VersionPrefix)"
    bep_commit="$(git -C "$BEPINEX_ROOT" rev-parse --short HEAD 2>/dev/null || true)"

    {
        echo "$archive_name"
        echo "Built: $(date -Iseconds)"
        echo "Entrypoint: $entrypoint"
        printf 'BepInEx: %s' "${bep_version:-unknown}"
        [ -n "$bep_commit" ] && printf ' (%s)' "$bep_commit"
        echo
        echo "Launcher: x64 net40 (FNA build)"
        echo "Contains BepInEx only. Place mods in BepInEx/plugins."
        echo "The FNA build is x64 and targets .NET Framework 4.0."
        echo
        echo "Install:"
        echo "  1. Extract this archive into the game folder."
        echo "  2. Rename Salt.exe to Salt1.exe."
        echo "  3. Rename BepInEx.NET.Framework.Launcher.exe to Salt.exe."
        echo "  4. Launch the game through Steam."
        echo ""
        echo "BepInEx is configured for Salt1.exe."
        echo
        echo "This package is for the fna-win32 beta branch. The latest Windows build uses Sanctuary BepInEx."
    } >"$stage/README.txt"
}

package_bepinex_fna() {
    local archive_name=$1
    local entrypoint=$2
    local stage="$BUILD_DIR/bepinex-fna-stage"
    local output="$DIST_DIR/$archive_name.zip"

    need_command dotnet
    need_command zip

    [ -d "$BEPINEX_ROOT" ] || die "missing BepInEx repo: $BEPINEX_ROOT"

    mkdir -p "$DIST_DIR" "$BUILD_DIR"
    rm -rf "$stage"
    mkdir -p "$stage/BepInEx/plugins"

    log "Packaging $archive_name"
    stage_bepinex "$stage" "$entrypoint" false fna
    cat >"$stage/BepInEx.NET.Framework.Launcher.exe.config" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<configuration>
  <startup>
    <supportedRuntime version="v4.0" sku=".NETFramework,Version=v4.0" />
  </startup>
</configuration>
EOF
    write_bepinex_fna_info "$stage" "$archive_name" "$entrypoint"
    zip_stage "$stage" "$output"
    log "Wrote $output"
}

package_bepinex_only() {
    local archive_name=$1
    local entrypoint=$2
    local include_run_script=$3
    local single=${4:-false}
    local stage="$BUILD_DIR/bepinex-stage"
    local linux_stage="$BUILD_DIR/bepinex-linux"
    local windows_stage="$BUILD_DIR/bepinex-windows"
    local output_base="$DIST_DIR/$archive_name"
    local linux_output="$output_base Linux.zip"
    local windows_output="$output_base Windows.zip"
    local windows_entrypoint="$entrypoint"
    local single_output="$DIST_DIR/$archive_name.zip"

    need_command dotnet
    need_command zip

    [ -d "$BEPINEX_ROOT" ] || die "missing BepInEx repo: $BEPINEX_ROOT"

    if [ "$entrypoint" = "Salt.exe" ]; then
        windows_entrypoint="Salt1.exe"
    fi

    mkdir -p "$DIST_DIR" "$BUILD_DIR"
    rm -rf "$stage" "$linux_stage" "$windows_stage"
    mkdir -p "$stage/BepInEx/plugins"

    log "Packaging $archive_name"
    stage_bepinex "$stage" "$entrypoint" "$include_run_script"
    if [ "$entrypoint" = "Salt.exe" ]; then
        stage_fna_compat "$stage"
    fi

    if [ "$single" = true ]; then
        rm -f "$single_output" "$linux_output" "$windows_output"
        write_bepinex_info "$stage" "$archive_name" "$entrypoint" ""
        zip_stage "$stage" "$single_output"
        log "Wrote $single_output"
        return 0
    fi

    rm -f "$single_output"

    cp -a "$stage" "$linux_stage"
    write_bepinex_info "$linux_stage" "$archive_name" "$entrypoint" "linux"
    zip_stage "$linux_stage" "$linux_output"

    cp -a "$stage" "$windows_stage"
    rm -f "$windows_stage/run_bepinex.sh"
    write_bepinex_config "$windows_stage" "$windows_entrypoint"
    write_bepinex_info "$windows_stage" "$archive_name" "$windows_entrypoint" "windows"
    zip_stage "$windows_stage" "$windows_output"

    log "Wrote $linux_output"
    log "Wrote $windows_output"
}

package_game() {
    local archive_name=$1
    local prefix=$2
    local root=$3
    local entrypoint=$4
    local include_run_script=$5
    local tool_edition=$6
    local output=${7:-}
    local stage="$BUILD_DIR/stage"
    local -a mod_names=()

    need_command dotnet
    need_command zip
    need_command curl
    need_command unzip

    [ -d "$root" ] || die "missing game project root: $root"
    [ -d "$BEPINEX_ROOT" ] || die "missing BepInEx repo: $BEPINEX_ROOT"

    if [ -z "$output" ]; then
        output="$(default_output "$archive_name")"
    else
        case "$output" in
            /*) ;;
            *) output="$SALTWORKS_ROOT/$output" ;;
        esac
        output="${output%.zip}"
    fi

    mkdir -p "$(dirname "$output")" "$BUILD_DIR/logs"
    rm -rf "$stage"
    mkdir -p "$stage/BepInEx/plugins"

    log "Packaging $archive_name"
    stage_bepinex "$stage" "$entrypoint" "$include_run_script"
    if [ "$prefix" = "SaS1" ]; then
        stage_fna_compat "$stage"
    fi
    stage_tools "$tool_edition" "$stage"

    local dir name proj i
    local -a mod_projs=() mod_specs=()
    for dir in "$root"/"$prefix"*/; do
        [ -d "$dir" ] || continue
        name="$(basename "$dir")"
        proj="$(find "$dir" -maxdepth 2 -name "$name.csproj" -print -quit)"
        [ -n "$proj" ] || continue

        mod_names+=("$name")
        mod_projs+=("$proj")
        mod_specs+=("$name|$proj")
    done

    [ "${#mod_names[@]}" -gt 0 ] || die "no mods found under $root with prefix $prefix"

    build_mods_parallel "${mod_specs[@]}"

    for i in "${!mod_names[@]}"; do
        stage_mod "${mod_names[$i]}" "$root/${mod_names[$i]}" "${mod_projs[$i]}" "$stage"
    done

    local linux_stage="$BUILD_DIR/stage-linux"
    local windows_stage="$BUILD_DIR/stage-windows"
    local linux_output="$output Linux.zip"
    local windows_output="$output Windows.zip"
    local windows_entrypoint="$entrypoint"

    if [ "$entrypoint" = "Salt.exe" ]; then
        windows_entrypoint="Salt1.exe"
    fi

    rm -f "$output.zip"
    rm -rf "$linux_stage" "$windows_stage"
    cp -a "$stage" "$linux_stage"
    cp -a "$stage" "$windows_stage"

    rm -rf "$linux_stage/Tools/SaveEditor/windows" "$linux_stage/Tools/Resalinated/windows"
    write_package_info "$linux_stage" "$archive_name" "$entrypoint" "linux" "${mod_names[@]}"
    write_tools_readme "$linux_stage" "linux"
    zip_stage "$linux_stage" "$linux_output"

    rm -rf "$windows_stage/Tools/SaveEditor/linux" "$windows_stage/Tools/Resalinated/linux"
    rm -f "$windows_stage/run_bepinex.sh"
    write_bepinex_config "$windows_stage" "$windows_entrypoint"
    write_package_info "$windows_stage" "$archive_name" "$windows_entrypoint" "windows" "${mod_names[@]}"
    write_tools_readme "$windows_stage" "windows"
    zip_stage "$windows_stage" "$windows_output"

    log "Wrote $linux_output"
    log "Wrote $windows_output"
    log "  BepInEx, ${#mod_names[@]} mods and bundled tools"
    printf '  %s\n' "${mod_names[@]}"
}
