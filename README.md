# Saltworks

Packages all Salt and Sanctuary or all Salt and Sacrifice mods into one release zip together with
SaltedBepInEx and the matching save editor and Resalinated tools.

Two entry scripts share one implementation:

    ./package-sas1.sh [--stable] [output.zip]
    ./package-sas2.sh [--stable] [output.zip]

The default outputs are a combined archive plus two smaller platform archives:

    dist/Sanctuary Saltworks.zip
    dist/Sanctuary Saltworks Linux.zip
    dist/Sanctuary Saltworks Windows.zip
    dist/Sacrificed Saltworks.zip
    dist/Sacrificed Saltworks Linux.zip
    dist/Sacrificed Saltworks Windows.zip

Tool downloads use the newest published GitHub release, including pre-releases. Pass `--stable`
to use the latest stable release only.

## What gets packaged

The scripts use the folder layout next to this repo:

    Projects/
      SaltAndSanctuary/SaS1*/
      SaltAndSacrifice/SaS2*/
      SaltAndSacrifice/SaltedBepInEx/
      Saltworks/

Every `SaS1*/SaS1*.csproj` or `SaS2*/SaS2*.csproj` project is built in Release and its main plugin
DLL is copied into the zip. A project whose csproj sits one level down, such as
`SaS2Explorer/src/SaS2Explorer.csproj`, is also found. `Mono.CSharp.dll` is included for the
Explorer mods.

The save editor and Resalinated are downloaded from their newest published GitHub release,
including pre-releases, or from the latest stable release when `--stable` is passed. The
downloader prefers the matching `sas1` or `sas2` asset, then the generic `sas-*` asset, then the
other edition. Linux and Windows binaries are extracted under `Tools/`. Downloads are cached in
`build/tools/` by release tag. The combined archive carries both platforms. The Linux and Windows
archives carry only their own tools; the SaS1 Windows archive also omits `run_bepinex.sh`.

The zip layout matches a game folder:

    BepInEx.NET.Framework.Launcher.exe
    BepInEx.NET.Framework.Launcher.exe.config
    BepInEx/
      core/*.dll
      config/BepInEx.cfg
      plugins/<Mod>/<files>
    Tools/
      SaveEditor/{linux,windows}/
      Resalinated/{linux,windows}/
      README.txt
    run_bepinex.sh          (SaS1 only)
    PACKAGE.txt

`BepInEx/config/BepInEx.cfg` sets `Assembly = Salt.exe` for SaS1 and
`Assembly = ProjectMage.exe` for SaS2.

The SaS1 package includes `run_bepinex.sh`. On native Linux it copies the Mono runtime host
from the game's own `Salt` executable, so system Mono is not required. If that host cannot be
prepared, the script falls back to system Mono and prints install hints when Mono is missing.
The SaS2 package omits the script because Salt and Sacrifice runs under Windows or Wine.

## Build requirements

- `dotnet` SDK
- `zip`, `unzip`, `curl`
- The mod and BepInEx repos in the sibling folders above
- Each mod's `lib/` folder already populated
- Network access to GitHub for the tool releases

Building a mod runs its normal post-build target, so a local `.gamelocation` also refreshes the
installed copy in the game folder.

## Overrides

Environment variables:

- `SALTWORKS_PROJECTS_ROOT`: parent folder for both game project trees
- `SAS1_ROOT`: Salt and Sanctuary mod root
- `SAS2_ROOT`: Salt and Sacrifice mod root
- `BEPINEX_ROOT`: SaltedBepInEx checkout
- `DIST_DIR`: output folder
- `BUILD_DIR`: staging, tool cache and log folder

The default output path can also be replaced with the first argument. The platform archives are
derived by adding ` Linux` and ` Windows` before `.zip`:

    ./package-sas1.sh /tmp/Sanctuary-test.zip

## Install

Extract the zip into the game folder. For SaS1 on Linux, start the game with:

    ./run_bepinex.sh

The script creates `BepInExLauncher` from the game's `Salt` binary and a matching
`BepInExLauncher.exe`. It uses the Mono runtime embedded in the game. Set
`BEPINEX_FORCE_MONO=1` to force system Mono.

On Windows, run `BepInEx.NET.Framework.Launcher.exe` from the game folder, or point the Steam
launch option at it. For SaS2, use the same launcher through Steam or Wine.

The bundled tools are optional. Their exact binaries are listed in `Tools/README.txt`. The
edition only decides which game opens first; either edition can switch to the other game in the
folder picker.

Remove old `BepInEx/plugins/<Mod>` folders if you are replacing an existing install and a mod no
longer ships the same files.
