# Saltworks

Packages all Salt and Sanctuary or all Salt and Sacrifice mods into one release zip together with SaltedBepInEx and the matching save editor and Resalinated tools.

Package both games:

    ./saltworks.sh [--stable]

Package one game:

    ./package-sas1.sh [--stable] [output.zip]
    ./package-sas2.sh [--stable] [output.zip]

Package BepInEx only:

    ./package-bepinex.sh

Each package script builds its mods in parallel. `saltworks.sh` also writes the BepInEx-only archives, removes `build/` on success, and keeps it for logs when a build fails.

The default outputs are platform archives:

    dist/Sanctuary Saltworks Linux.zip
    dist/Sanctuary Saltworks Windows.zip
    dist/Sacrificed Saltworks Linux.zip
    dist/Sacrificed Saltworks Windows.zip

The BepInEx-only outputs are:

    dist/Sanctuary BepInEx Linux.zip
    dist/Sanctuary BepInEx Windows.zip
    dist/BepInEx FNA Version.zip
    dist/Sacrificed BepInEx.zip

Tool downloads use the newest published GitHub release, including pre-releases. \
Pass `--stable` to use the latest stable release only.

## What gets packaged

The scripts use the folder layout next to this repo:

    Projects/
      SaltAndSanctuary/SaS1*/
      SaltAndSacrifice/SaS2*/
      SaltAndSacrifice/SaltedBepInEx/
      SaltAndSacrifice/sas-resalinated/
      Saltworks/

Every `SaS1*/SaS1*.csproj` or `SaS2*/SaS2*.csproj` project is built in Release and its main plugin DLL is copied into the zip. \
A project whose csproj sits one level down, such as `SaS2Explorer/src/SaS2Explorer.csproj`, is also found. \
`Mono.CSharp.dll` is included for the Explorer mods. \
The Resalter mods are not built, they are copied from `mods/dist` of `sas-resalinated`.

Both packages use the net45 launcher: x86 for SaS1 and x64 for SaS2. Both games target .NET Framework 4.5. The SaS1 packages also include `SaS1FnaCompat`, the FNA compatibility facade and preloader patcher for the latest Windows MonoGame build. The separate `BepInEx FNA Version.zip` is for the `fna-win32` beta branch: x64 .NET Framework 4.0 and no `SaS1FnaCompat`.

The save editor and Resalinated are downloaded from their newest published GitHub release, including pre-releases, or from the latest stable release when `--stable` is passed. \
Both are one program for both games, `salty-save-editor-<platform>-github.zip` and `resalinated-<platform>-github.zip`. Those can update themselves, the `-nexus` files can not. \
Linux and Windows binaries are extracted under `Tools/`. \
Downloads are cached in `${XDG_CACHE_HOME:-~/.cache}/saltworks/tools/` by release tag. \
Each platform archive carries only its own tools; the SaS1 Windows archive also omits `run_bepinex.sh`.

The zip layout matches a game folder:

    BepInEx.NET.Framework.Launcher.exe
    BepInEx.NET.Framework.Launcher.exe.config
    BepInEx/
      core/*.dll
      config/BepInEx.cfg
      plugins/<Mod>/<files>
      plugins/FNACompat/FNACompat.dll      (SaS1 only)
      patchers/SaS1FnaCompatPatcher.dll    (SaS1 only)
    Tools/
      SaveEditor/<platform>/
      Resalinated/<platform>/
      README.txt
    run_bepinex.sh          (SaS1 Linux only)
    README.txt

The packaged `BepInEx/config/BepInEx.cfg` is copied from `BepInExDefault.cfg` at the repo root. Only the `Assembly` line is replaced. \
The template disables the console. The line becomes `Assembly = Salt.exe` for the SaS1 Linux archive, `Assembly = Salt1.exe` for the SaS1 Windows archive, and `Assembly = ProjectMage1.exe` for both SaS2 archives.

The SaS1 Linux archive includes `run_bepinex.sh`. On native Linux it copies the Mono runtime host from the game's own native executable, so system Mono is not required. \
If that host cannot be prepared, the script falls back to system Mono and prints install hints when Mono is missing. \
The SaS1 Windows archive and both SaS2 archives omit the script.

## BepInEx-only packages

`package-bepinex.sh` writes the BepInEx-only archives. SaS1 gets separate Linux and Windows archives because the run script and entrypoint differ. SaS2 gets one archive because its Linux and Windows contents are identical. They contain the launcher, core DLLs, the config template with the platform entrypoint, an empty `BepInEx/plugins` folder and a README with the launch steps. The SaS1 latest Windows and Linux archives contain the x86 net45 launcher and `SaS1FnaCompat`; the SaS2 archives use the net45 x64 launcher. The separate `BepInEx FNA Version.zip` is the x64 net40 package for the `fna-win32` beta branch and does not include `SaS1FnaCompat`. They contain no mods or tools. `saltworks.sh` writes them after the modpacks.

## Build requirements

- `dotnet` SDK
- `zip`, `unzip`, `curl`
- The mod and BepInEx repos in the sibling folders above, and `SaS1FnaCompat` under `SaltAndSanctuary`
- Each mod's `lib/` folder already populated
- Network access to GitHub for the tool releases

Building a mod runs its normal post-build target, so a local `.gamelocation` also refreshes the installed copy in the game folder.

## Overrides

Environment variables:

- `SALTWORKS_PROJECTS_ROOT`: parent folder for both game project trees
- `SAS1_ROOT`: Salt and Sanctuary mod root
- `SAS2_ROOT`: Salt and Sacrifice mod root
- `BEPINEX_ROOT`: SaltedBepInEx checkout
- `RESALINATED_ROOT`: sas-resalinated checkout
- `DIST_DIR`: output folder
- `BUILD_DIR`: staging and log folder, removed by `saltworks.sh` on success
- `SALTWORKS_CACHE_DIR`: tool download cache, default `${XDG_CACHE_HOME:-~/.cache}/saltworks`
- `SALTWORKS_KEEP_BUILD`: set to `1` to keep `build/` after a successful run
- `BEPINEX_CONFIG_TEMPLATE`: base config file, default `BepInExDefault.cfg`

The default output path can also be replaced with the first argument. \
The platform archives are derived by adding ` Linux` and ` Windows` before `.zip`:

    ./package-sas1.sh /tmp/Sanctuary-test.zip

## Install

For SaS1 on Linux, extract the zip into the game folder and run `./run_bepinex.sh`. \
You can also set the Steam launch option to `./run_bepinex.sh %command%`. \
The script creates `BepInExLauncher` from the game's native executable and a matching `BepInExLauncher.exe`. \
It uses the Mono runtime embedded in the game. \
Set `BEPINEX_FORCE_MONO=1` to force system Mono.

For SaS1 on Windows, the rename flow is recommended because it works with Steam, Epic and normal shortcuts:

1. Extract the zip into the game folder.
2. Rename `Salt.exe` to `Salt1.exe`.
3. Rename `BepInEx.NET.Framework.Launcher.exe` to `Salt.exe`.
4. Launch the game normally.

The mods are already installed under `BepInEx/plugins`, and BepInEx is configured for `Salt1.exe`.
The bundled launcher is x86 net45, matching the 32-bit game and its Steam native libraries. The latest
Windows build loads the bundled `SaS1FnaCompat` automatically.
To use the launcher directly instead, keep `Salt.exe` and set `Assembly = Salt.exe` in `BepInEx/config/BepInEx.cfg`, then run `BepInEx.NET.Framework.Launcher.exe`.

For the `fna-win32` beta branch, use `BepInEx FNA Version.zip` instead. It uses the x64 .NET
Framework 4.0 launcher and contains no `SaS1FnaCompat`, because the FNA build already uses FNA.
Use the same rename flow:

1. Extract the zip into the game folder.
2. Rename `Salt.exe` to `Salt1.exe`.
3. Rename `BepInEx.NET.Framework.Launcher.exe` to `Salt.exe`.
4. Launch the game through Steam.

For SaS2, both Linux and Windows use the rename flow:

1. Extract the zip into the game folder.
2. Rename `ProjectMage.exe` to `ProjectMage1.exe`.
3. Rename `BepInEx.NET.Framework.Launcher.exe` to `ProjectMage.exe`.
4. Launch the game through Steam, Epic or your platform.

The mods are already installed under `BepInEx/plugins`, and BepInEx is configured for `ProjectMage1.exe`.

The bundled tools are optional. Their exact binaries are listed in `Tools/README.txt`. \
Both work with either game.

Remove old `BepInEx/plugins/<Mod>` folders if you are replacing an existing install and a mod no longer ships the same files.
